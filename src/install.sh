#!/bin/bash
# RustTalk server install for Pelican. Runs as root in the installer container
# with the server's files at /mnt/server. Reinstalling updates the programs and
# start.sh only; data/ (database, server.key, files) and tls/ stay untouched.
set -euo pipefail

apt-get update -qq
apt-get install -y -qq --no-install-recommends curl jq openssl ca-certificates tar coreutils >/dev/null

cd /mnt/server
mkdir -p bin data tls caddy
chmod 700 data tls

case "$(uname -m)" in
  x86_64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) echo "Unsupported CPU: $(uname -m)"; exit 1 ;;
esac
VERSION="${RUSTTALK_VERSION#v}"
LIVEKIT_VERSION="1.13.11"
CADDY_VERSION="2.11.4"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "== RustTalk API ${VERSION} (${ARCH}) from ghcr.io/rusttalkcrew/rusttalk-api"
# No server binary is attached to GitHub releases, so take it out of the
# official image: fetch the manifest for this CPU, then the layer holding it.
repo="rusttalkcrew/rusttalk-api"
token=$(curl -fsSL "https://ghcr.io/token?scope=repository:${repo}:pull" | jq -r .token)
accept="application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json"
reg() { curl -fsSL -H "Authorization: Bearer ${token}" -H "Accept: ${accept}" "https://ghcr.io/v2/${repo}/$1"; }
index=$(reg "manifests/${VERSION}")
digest=$(echo "$index" | jq -r --arg a "$ARCH" '.manifests[]? | select(.platform.os=="linux" and .platform.architecture==$a) | .digest' | head -n1)
if [ -n "$digest" ]; then manifest=$(reg "manifests/${digest}"); else manifest="$index"; fi
found=""
for layer in $(echo "$manifest" | jq -r '.layers | reverse | .[].digest'); do
  reg "blobs/${layer}" -o "$tmp/layer.tgz"
  echo "${layer#sha256:}  $tmp/layer.tgz" | sha256sum -c --quiet -
  if tar -xzf "$tmp/layer.tgz" -C "$tmp" usr/local/bin/rusttalk-api 2>/dev/null; then
    install -m 755 "$tmp/usr/local/bin/rusttalk-api" bin/rusttalk-api
    found=1
    break
  fi
done
[ -n "$found" ] || { echo "rusttalk-api not found in image ${VERSION}"; exit 1; }

# The API calls LiveKit at the fixed address http://livekit:7880, which only
# exists in the Compose network. Here LiveKit runs in the same container, so
# swap the host for "127.0.1": same length, and URL parsers read it as 127.0.0.1.
if [ "$(LC_ALL=C grep -c -a 'http://livekit:7880/' bin/rusttalk-api)" = 1 ]; then
  perl -0777 -pi -e 's|http://livekit:7880/|http://127.0.1:7880/|' bin/rusttalk-api
  echo "Voice control address set to 127.0.0.1."
else
  echo "WARNING: could not set the voice control address in this version; start.sh will try a DNS alias."
fi

echo "== LiveKit ${LIVEKIT_VERSION}"
lk="livekit_${LIVEKIT_VERSION}_linux_${ARCH}.tar.gz"
curl -fsSL -o "$tmp/$lk" "https://github.com/livekit/livekit/releases/download/v${LIVEKIT_VERSION}/${lk}"
curl -fsSL -o "$tmp/lk.sums" "https://github.com/livekit/livekit/releases/download/v${LIVEKIT_VERSION}/checksums.txt"
(cd "$tmp" && grep " ${lk}\$" lk.sums | sha256sum -c --quiet -)
tar -xzf "$tmp/$lk" -C "$tmp" livekit-server
install -m 755 "$tmp/livekit-server" bin/livekit-server

echo "== Caddy ${CADDY_VERSION}"
cd_tar="caddy_${CADDY_VERSION}_linux_${ARCH}.tar.gz"
curl -fsSL -o "$tmp/$cd_tar" "https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/${cd_tar}"
curl -fsSL -o "$tmp/caddy.sums" "https://github.com/caddyserver/caddy/releases/download/v${CADDY_VERSION}/caddy_${CADDY_VERSION}_checksums.txt"
(cd "$tmp" && grep " ${cd_tar}\$" caddy.sums | sha512sum -c --quiet -)
tar -xzf "$tmp/$cd_tar" -C "$tmp" caddy
install -m 755 "$tmp/caddy" bin/caddy

# Self-signed certificate for IP-only mode, made once. Its pin goes into
# invites, so keep tls/ across reinstalls (delete it only if the IP changes).
if [ ! -f tls/cert.pem ]; then
  if [ -z "${RUSTTALK_IP:-}" ]; then echo "Set RUSTTALK_IP before installing."; exit 1; fi
  echo "== Creating self-signed certificate for ${RUSTTALK_IP}"
  (umask 077 && openssl req -quiet -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc \
    -days 36500 -subj "/CN=${RUSTTALK_IP}" -addext "subjectAltName=IP:${RUSTTALK_IP}" \
    -keyout tls/key.pem -out tls/cert.pem)
fi
openssl x509 -in tls/cert.pem -outform DER | openssl dgst -sha256 -binary |
  openssl base64 -A | tr '/+' '_-' | tr -d '=' > tls/pin
echo "TLS pin: $(cat tls/pin)"

cat > start.sh <<'START'
@@START_SH@@
START
chmod 755 start.sh
echo "$VERSION" > bin/VERSION
echo "== Done. RustTalk ${VERSION} installed."
