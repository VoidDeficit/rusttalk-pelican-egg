#!/bin/bash
# RustTalk server install for Pelican. Runs as root in the installer container
# with the server's files at /mnt/server. Reinstalling updates the programs and
# scripts only; data/ (database, server.key, files), tls/ and backups/ stay.
set -euo pipefail

apt-get update -qq
apt-get install -y -qq --no-install-recommends \
  curl openssl ca-certificates tar gzip coreutils grep sed perl sqlite3 >/dev/null

cd /mnt/server
mkdir -p bin data tls caddy
chmod 700 data tls

case "$(uname -m)" in
  x86_64) ARCH=amd64 ;;
  aarch64 | arm64) ARCH=arm64 ;;
  *) echo "Unsupported CPU: $(uname -m)"; exit 1 ;;
esac
LIVEKIT_VERSION="1.13.11"
CADDY_VERSION="2.11.4"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

cat > update-api.sh <<'UPDATE'
@@UPDATE_SH@@
UPDATE
chmod 755 update-api.sh

echo "== RustTalk API (${RUSTTALK_VERSION:-latest}) from ghcr.io/${RUSTTALK_API_REPO:-rusttalkcrew/rusttalk-api}"
bash ./update-api.sh /mnt/server "${RUSTTALK_VERSION:-latest}"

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
  (umask 077 && openssl req -batch -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc \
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
echo "== Done. RustTalk $(cat bin/VERSION) installed."
