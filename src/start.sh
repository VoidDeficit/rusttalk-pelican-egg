#!/bin/bash
# Runs Caddy (HTTPS on the main port), LiveKit (voice) and the RustTalk API in
# one Pelican container. Written by the egg's install script; reinstall to reset.
set -euo pipefail
cd /home/container

PORT="${SERVER_PORT:?no main allocation}"
MEDIA="${RUSTTALK_MEDIA_PORT:?set RUSTTALK_MEDIA_PORT to your second allocation}"
IP="${RUSTTALK_IP:?set RUSTTALK_IP to the public IPv4 address}"
DOMAIN="${RUSTTALK_DOMAIN:-}"
for p in 8080 7880; do
  if [ "$PORT" = "$p" ] || [ "$MEDIA" = "$p" ]; then
    echo "Port $p is used inside the container. Pick other allocations."; exit 1
  fi
done
[ "$PORT" != "$MEDIA" ] || { echo "Main and media port must differ."; exit 1; }

mkdir -p data && chmod 700 data
# The API and LiveKit share this secret. Without a variable, make one once.
if [ -z "${LIVEKIT_API_SECRET:-}" ]; then
  if [ ! -s data/livekit.secret ]; then
    (umask 077 && od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > data/livekit.secret)
  fi
  LIVEKIT_API_SECRET=$(cat data/livekit.secret)
fi
export LIVEKIT_API_KEY=rusttalk LIVEKIT_API_SECRET
export LIVEKIT_KEYS="rusttalk: ${LIVEKIT_API_SECRET}"
export RUSTTALK_DATA_DIR=/home/container/data

# Panel limits use friendly units; the API wants bytes and seconds. Empty
# leaves the limit unset, so owners choose freely.
to_api() { # <panel variable> <API variable> <factor>
  local value="${!1:-}"
  if [ -n "$value" ]; then
    [[ "$value" =~ ^[0-9]+$ ]] || { echo "$1 must be a whole number"; exit 1; }
    export "$2=$((value * $3))"
  fi
}
to_api RUSTTALK_FILE_MAX_MIB RUSTTALK_FILE_MAX_BYTES 1048576
to_api RUSTTALK_FILE_MEMBER_MIB RUSTTALK_FILE_MEMBER_BYTES 1048576
to_api RUSTTALK_FILE_SERVER_GIB RUSTTALK_FILE_SERVER_BYTES 1073741824
to_api RUSTTALK_FILE_TTL_DAYS RUSTTALK_FILE_TTL_SECS 86400

# Look for a newer release on every start (RUSTTALK_VERSION latest or a series
# like 0.12). Without network the installed version keeps running.
if ! bash ./update-api.sh /home/container "${RUSTTALK_VERSION:-latest}"; then
  [ -f bin/rusttalk-api ] || { echo "[rusttalk] No RustTalk API installed. Check the network and reinstall."; exit 1; }
  echo "[rusttalk] Update check failed; starting RustTalk $(cat bin/VERSION 2>/dev/null || echo '?')."
fi

# The install script points the API's LiveKit address at 127.0.0.1. If that was
# not possible, map the name "livekit" to this container's own name, which
# Docker's network DNS knows (experimental).
echo "livekit ${P_SERVER_UUID:-$HOSTNAME}" > .hostaliases
export HOSTALIASES=/home/container/.hostaliases
if LC_ALL=C grep -q -a 'http://127.0.1:7880/' bin/rusttalk-api; then
  echo "[rusttalk] Voice control link: OK (127.0.0.1)"
elif getent ahostsv4 livekit >/dev/null 2>&1; then
  echo "[rusttalk] Voice control link: OK (livekit -> $(getent ahostsv4 livekit | awk 'NR==1{print $1}'))"
else
  echo "[rusttalk] WARNING: the name 'livekit' does not resolve. Joining voice works,"
  echo "[rusttalk] but the voice member list, moderation and channel limits will not."
fi

cat > livekit.yaml <<EOF
port: 7880
rtc:
  tcp_port: ${MEDIA}
  udp_port: ${MEDIA}
  use_external_ip: false
  use_ice_lite: true
logging:
  json: true
  level: warn
webhook:
  api_key: rusttalk
  urls: ["http://127.0.0.1:8080/internal/livekit"]
  filter_params:
    include_events: ["participant_joined", "participant_left", "room_finished"]
EOF

if [ -n "$DOMAIN" ]; then
  SITE="${DOMAIN}:${PORT}"
  # Let's Encrypt here can only use the TLS-ALPN challenge (no port 80), and
  # it connects to port 443, so the main allocation has to be 443.
  TLS="tls {
		issuer acme {
			disable_http_challenge
			alt_tlsalpn_port ${PORT}
		}
	}"
  HOST="$DOMAIN"
else
  SITE=":${PORT}"
  TLS="tls /home/container/tls/cert.pem /home/container/tls/key.pem"
  HOST="$IP"
fi
cat > Caddyfile <<EOF
{
	admin off
	persist_config off
	auto_https disable_redirects
	storage file_system /home/container/caddy
	servers {
		protocols h1 h2
	}
	log {
		output stdout
		format filter {
			wrap json
			request>uri delete
			request>headers delete
		}
	}
}

${SITE} {
	${TLS}
	route {
		request_header -X-Forwarded-For
		reverse_proxy /v1/* 127.0.0.1:8080
		reverse_proxy /rtc* 127.0.0.1:7880
		respond 404
	}
}
EOF

# Owner invite: kept out of the console. Each start replaces an unclaimed code.
code=$(bin/rusttalk-api owner-invite 2>/dev/null || true)
id=$(bin/rusttalk-api server-id 2>/dev/null)
[ "$PORT" = 443 ] && addr="$HOST" || addr="${HOST}:${PORT}"
# Behind your own reverse proxy, people connect to its address and its real
# certificate, so the link carries that address and no pin.
PUBLIC="${RUSTTALK_PUBLIC_ADDRESS:-}"
PUBLIC="${PUBLIC#https://}"
PUBLIC="${PUBLIC%/}"
PUBLIC="${PUBLIC%:443}"
if [ -n "$PUBLIC" ]; then
  [[ "$PUBLIC" =~ ^[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || { echo "RUSTTALK_PUBLIC_ADDRESS must look like chat.example.com or chat.example.com:8443"; exit 1; }
  addr="$PUBLIC"
  link="rusttalk://${addr}/i/${code}#${id}"
elif [ -n "$DOMAIN" ]; then
  link="rusttalk://${addr}/i/${code}#${id}"
else
  link="rusttalk://${addr}/i/${code}#${id}.$(cat tls/pin)"
fi
if [ -n "$code" ]; then
  (umask 077 && echo "$link" > owner-invite.txt)
  echo "[rusttalk] Server not claimed yet. The owner link is in the file owner-invite.txt."
else
  rm -f owner-invite.txt
fi
echo "[rusttalk] Address for the app: ${addr}"

pids=()
cleanup() { kill "${pids[@]}" 2>/dev/null || true; wait 2>/dev/null || true; }
trap cleanup EXIT
trap 'exit 130' INT TERM

bin/livekit-server --config livekit.yaml --node-ip "$IP" &
pids+=($!)
bin/caddy run --config Caddyfile --adapter caddyfile &
pids+=($!)
bin/rusttalk-api
