#!/bin/bash
# Installs or updates bin/rusttalk-api in the server folder <dir> from the
# official image ghcr.io/rusttalkcrew/rusttalk-api. <spec> is:
#   latest   newest release
#   0.12     newest 0.12.x release
#   0.12.0   exactly this release
# Needs only curl, coreutils, tar, gzip, grep and perl, so it runs both in the
# installer and in the server container on every start.
set -euo pipefail
dir="$1"
spec="${2:-latest}"
spec="${spec#v}"
cd "$dir"
mkdir -p bin

case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  aarch64 | arm64) arch=arm64 ;;
  *) echo "Unsupported CPU: $(uname -m)" >&2; exit 1 ;;
esac

repo="rusttalkcrew/rusttalk-api"
token=$(curl -fsSL --max-time 20 "https://ghcr.io/token?scope=repository:${repo}:pull" |
  sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
[ -n "$token" ] || { echo "Could not reach ghcr.io" >&2; exit 1; }
accept="application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json"
reg() { curl -fsSL --max-time 300 -H "Authorization: Bearer ${token}" -H "Accept: ${accept}" "https://ghcr.io/v2/${repo}/$1" "${@:2}"; }

if [[ "$spec" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  version="$spec"
else
  if [ "$spec" = latest ]; then
    pattern='^[0-9]+\.[0-9]+\.[0-9]+$'
  elif [[ "$spec" =~ ^[0-9]+\.[0-9]+$ ]]; then
    pattern="^${spec//./\\.}\\.[0-9]+\$"
  else
    echo "Invalid RUSTTALK_VERSION '${spec}'. Use latest, a series like 0.12, or a version like 0.12.0." >&2
    exit 1
  fi
  version=$(reg "tags/list?n=10000" | grep -o '"[^"]*"' | tr -d '"' | grep -E "$pattern" | sort -V | tail -n1 || true)
  [ -n "$version" ] || { echo "No RustTalk release matches '${spec}'" >&2; exit 1; }
fi

installed=$(cat bin/VERSION 2>/dev/null || true)
if [ -f bin/rusttalk-api ] && [ "$installed" = "$version" ]; then
  echo "[rusttalk] RustTalk ${version} is up to date."
  exit 0
fi
# "latest" and a series never go back to an older release.
if [ -f bin/rusttalk-api ] && [ -n "$installed" ] && [ "$version" != "$spec" ] &&
  [ "$(printf '%s\n%s\n' "$installed" "$version" | sort -V | tail -n1)" = "$installed" ]; then
  echo "[rusttalk] RustTalk ${installed} is newer than ${version}; keeping it."
  exit 0
fi

echo "[rusttalk] Downloading RustTalk ${version} (${arch})..."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
manifest=$(reg "manifests/${version}-${arch}")
found=""
# The binary sits in one of the last layers; the config blob is skipped because
# it is not a tar archive.
for digest in $(echo "$manifest" | grep -o 'sha256:[0-9a-f]\{64\}' | tac); do
  reg "blobs/${digest}" -o "$tmp/blob"
  echo "${digest#sha256:}  $tmp/blob" | sha256sum -c --quiet -
  if tar -xzf "$tmp/blob" -C "$tmp" usr/local/bin/rusttalk-api 2>/dev/null; then
    found=1
    break
  fi
done
[ -n "$found" ] || { echo "rusttalk-api not found in image ${version}" >&2; exit 1; }
new="$tmp/usr/local/bin/rusttalk-api"

# The API calls LiveKit at the fixed address http://livekit:7880, which only
# exists in the Compose network. Here LiveKit runs in the same container, so
# swap the host for "127.0.1": same length, and URL parsers read it as 127.0.0.1.
if [ "$(LC_ALL=C grep -c -a 'http://livekit:7880/' "$new")" = 1 ] && command -v perl >/dev/null; then
  perl -0777 -pi -e 's|http://livekit:7880/|http://127.0.1:7880/|' "$new"
else
  echo "[rusttalk] WARNING: could not set the voice control address in ${version}; start.sh will try a DNS alias." >&2
fi
chmod 755 "$new"

# Back up the database before a new version migrates it. Keep the last three.
if [ -n "$installed" ] && [ -f data/rusttalk.sqlite3 ]; then
  if command -v sqlite3 >/dev/null; then
    mkdir -p backups && chmod 700 backups
    backup="backups/rusttalk-${installed}-$(date -u +%Y%m%dT%H%M%SZ).sqlite3"
    (umask 077 && sqlite3 data/rusttalk.sqlite3 ".backup '${backup}'")
    echo "[rusttalk] Database backed up to ${backup}"
    # shellcheck disable=SC2012 # names are ours, no odd characters
    ls -1t backups/rusttalk-*.sqlite3 | tail -n +4 | xargs -r rm -f
  else
    echo "[rusttalk] WARNING: sqlite3 missing, no database backup before the update." >&2
  fi
fi

[ -f bin/rusttalk-api ] && cp -p bin/rusttalk-api bin/rusttalk-api.previous
mv -f "$new" bin/rusttalk-api
echo "$version" > bin/VERSION
echo "[rusttalk] Installed RustTalk ${version}${installed:+ (was ${installed})}."
