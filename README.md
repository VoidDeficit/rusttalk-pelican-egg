# RustTalk server egg for Pelican

A [Pelican Panel](https://pelican.dev) egg that runs your own [RustTalk](https://github.com/rusttalkcrew/rusttalk-next)
server. Unofficial and not supported by the RustTalk project. The official setup is `deploy/docker-compose.yml` in the RustTalk repository.

| File | Purpose |
|---|---|
| `egg-rusttalk.json` | The egg (format `PLCN_v3`, current Pelican) |
| `egg-rusttalk-plcn_v2.json` | Same egg for older Pelican versions |
| `egg-rusttalk-experimental.json` | The same egg on the experimental RustTalk build (see below) |
| `src/install.sh`, `src/start.sh`, `src/update-api.sh` | Install, start and update scripts embedded in the egg |
| `src/build-egg.ps1` | Rebuilds both JSON files from `src/` (run it after every change) |

## What the egg does

It runs three programs in one container:

- **Caddy 2.11.4** serves HTTPS on the main port and forwards `/v1/*` to the API and `/rtc` to LiveKit.
- **LiveKit 1.13.11** handles voice and video. It needs exactly **one** port, used for both TCP and UDP. No port range is needed.
- **RustTalk API**: RustTalk publishes no server binary, so the install script takes it from an image on
  ghcr.io: `RUSTTALK_API_REPO` (default `rusttalkcrew/rusttalk-api`, the official one).

Every download is checked against SHA-256 or SHA-512 checksums. The runtime image is `ghcr.io/pelican-eggs/yolks:debian`
and the installer image is `ghcr.io/pelican-eggs/installers:debian`.

## The experimental egg

`egg-rusttalk-experimental.json` is the same server on an **experimental** RustTalk build. Nothing else differs:
LiveKit, Caddy and the scripts are the same. The RustTalk API binary comes from
`ghcr.io/voiddeficit/rusttalk-api` instead of the official image, so the database also has the new
Connections field (the links and the game a profile shows).

1. Import `egg-rusttalk-experimental.json` (Pelican `PLCN_v3` only; there is no v2 file for it).
2. Create the server exactly like the normal egg, with the same two allocations.
3. `RUSTTALK_VERSION` is `experimental`: every restart installs the newest experimental build from the
   `connections-experimental` branch. Put an exact tag like `exp-1a2b3c4` there to stay on one build
   (the console shows which one it installed).

Experimental means experimental:

- Builds can be broken, or change the database in ways the next build fixes but the previous one does not.
- **Back up `data/` before you switch to it, and before you switch back.** A newer database cannot be read
  by an older RustTalk: to return to the normal egg, restore the backup you took before.
- Only the client from the same branch can show the new Connections card. Older apps simply ignore it.
- The image is built by the `Experimental server images` workflow in
  [VoidDeficit/rusttalk-next](https://github.com/VoidDeficit/rusttalk-next) (branch `connections-experimental`),
  and published as `exp-<short sha>-<arch>` and `experimental-<arch>`.

## Import

1. In Pelican, go to **Admin → Eggs → Import** and upload `egg-rusttalk.json`.
   If an older panel says "The file format is not recognized", use `egg-rusttalk-plcn_v2.json` instead.
2. Under **Admin → Nodes → (your node) → Allocations**, add two free ports, for example `25570` (HTTPS) and `25571` (voice).
   Do not use `8080` or `7880`, because the container uses them internally.
3. Under **Admin → Servers → Create**, create a server with the "RustTalk Server" egg:
   - The primary allocation is the HTTPS port (for example 25570). Add the voice port (for example 25571) as an additional allocation.
   - 512 MB of RAM is enough to start. Size the disk to taste, since uploaded files are stored in `data/`.
4. Open both ports in your firewall or router. **Open the voice port for both TCP and UDP.**

## Variables

| Variable | Required | Value |
|---|---|---|
| `RUSTTALK_IP` | yes | Public IPv4 address of the machine (not `0.0.0.0`). |
| `RUSTTALK_MEDIA_PORT` | yes | **Exactly** the port of the additional allocation. Pelican does not pass extra allocations to the server on its own. |
| `RUSTTALK_VERSION` | yes | `latest` (default) updates on every restart. `0.12` takes only 0.12.x updates. `0.12.0` stays on that version. |
| `RUSTTALK_DOMAIN` | no | Leave it empty for IP mode with a self-signed certificate. See Limits. |
| `RUSTTALK_PUBLIC_ADDRESS` | no | Your domain when your own reverse proxy sits in front, for example `chat.example.com`. See below. |
| `LIVEKIT_API_SECRET` | no | Leave it empty and a secret is generated once and kept in `data/livekit.secret`. |
| `RUSTTALK_API_REPO` | no | `owner/name` of the ghcr.io image the API binary comes from. Default `rusttalkcrew/rusttalk-api`; the experimental egg uses `voiddeficit/rusttalk-api`. |

### Limits for server owners

Each limit is the highest value the owner can pick in the RustTalk server settings. The owner can always choose less.
Leave a limit empty to let the owner choose freely. The defaults are RustTalk's own defaults.

| Variable | Default | Meaning |
|---|---|---|
| `RUSTTALK_FILE_MAX_MIB` | 32 | Largest file people can upload, in MiB |
| `RUSTTALK_FILE_MEMBER_MIB` | 500 | Storage per member, in MiB |
| `RUSTTALK_FILE_SERVER_GIB` | 5 | Storage for all files together, in GiB |
| `RUSTTALK_FILE_TTL_DAYS` | 30 | How long files are kept, in days |
| `RUSTTALK_MESSAGE_RETAIN` | 10000 | Messages kept per channel (0 means no cap) |
| `RUSTTALK_RATE_LIMITS` | standard | Loosest rate limit: `strict`, `standard` or `relaxed` |
| `RUSTTALK_EMOJI_MAX` | 100 | Custom emoji per server |
| `RUSTTALK_STICKER_MAX` | 50 | Stickers per server |

## After the first start

- The server is ready when the console shows `API listening on port 8080`.
- The console should also show `Voice control link: OK (127.0.0.1)`. See "How it works" for what this means.
- **Files** contains `owner-invite.txt` with the owner link (`rusttalk://IP:PORT/i/…#…`). Open it in the RustTalk app
  to become the owner, and the file is removed afterwards. Every restart replaces a code nobody has used yet.
  Anyone with file access to the Pelican server can read the link, so limit what subusers can see.

## Behind your own reverse proxy

To serve RustTalk under your own domain through nginx, BunkerWeb, Traefik or similar:

1. Point the proxy at `https://<node IP>:<main port>`. The server speaks HTTPS with its self-signed certificate, so the
   proxy must not verify the upstream certificate (nginx does not by default).
2. Forward every path unchanged and allow **WebSockets**. The app uses `/v1/*` and `wss://…/rtc`.
   Use long timeouts (for example 3600s), and turn off request and response buffering.
3. Do not let the proxy replace error pages with its own (in BunkerWeb: `REVERSE_PROXY_INTERCEPT_ERRORS=no`). The app needs the API's error answers.
4. Web application firewalls (ModSecurity) and "bad behavior" bans usually get in the way: messages are encrypted and
   look random, and normal 401 and 404 answers are part of how the app works.
5. Set `RUSTTALK_PUBLIC_ADDRESS` to your domain and leave `RUSTTALK_DOMAIN` empty. After a restart, `owner-invite.txt`
   uses the domain and no certificate pin.
6. The voice port does not go through the proxy. Keep the second allocation open directly for TCP and UDP.

## Updates

With `RUSTTALK_VERSION` set to `latest` or to a series like `0.12`, every restart checks ghcr.io for a newer RustTalk
release and installs it before the server starts:

- The database is backed up to `backups/` first. The last three backups are kept.
- The previous program stays as `bin/rusttalk-api.previous`.
- `latest` and a series never go back to an older version.
- If ghcr.io cannot be reached, the installed version starts as before.

To update automatically, add a schedule under **Schedules**, for example a nightly **Restart** at 4:00.
LiveKit and Caddy only change when you reinstall with a newer egg version.

## Backups

Stop the server, then back up `data/` (database, `server.key`, encrypted files) and `tls/` (certificate).
Without `tls/` the certificate pin changes, and every app has to trust the server again. A reinstall replaces only the
programs and scripts. `data/`, `tls/` and `backups/` stay as they are.
- **Public IP changed?** Delete `tls/` and reinstall. The pin changes, so old invites stop working.

## How it works

The API calls LiveKit at the fixed address `http://livekit:7880` (`services/api/src/voice.rs`). That name only exists
inside the Docker Compose network. The install script therefore replaces exactly this one address in the API binary with
`http://127.0.1:7880`. The new address has the same length, and URL parsers read it as `127.0.0.1`. This was checked with
the `url` crate that the API uses. If the script does not find the address exactly once, for example in a future version,
it leaves the binary unchanged. `start.sh` then tries to map the name to the container itself through `HOSTALIASES`.

Without a working link, people can still join voice channels and talk. The voice member list, moderation and per-channel
member limits do not work, though. **The server also cannot remove anyone from a call in progress** when you revoke their
voice permission, time them out or delete the channel. Check the `Voice control link` line in the console.

A clean fix would be an environment variable for the LiveKit address in the API. That needs a change in RustTalk itself,
through an issue and a pull request with the maintainer.

## Limits

1. **A domain with Let's Encrypt** only works when the primary allocation is port **443**. Without port 80, Caddy can only use
   the TLS-ALPN challenge, which arrives on port 443. On most Pelican nodes the panel already uses 443, so use IP mode there.
2. **Voice uses IPv4 only** (`RUSTTALK_IP`), as in the official Compose setup.
3. **No server directory** (`rusttalk-index`). Automatic updates replace only the RustTalk API. A RustTalk release that
   needs a newer LiveKit or new settings needs a newer version of this egg.
4. **Unofficial.** New RustTalk versions may add variables or change ports. The LiveKit and Caddy versions are pinned in the
   install script, as in the official Compose file.
5. LiveKit's internal port 7880 listens on all of the container's interfaces, as in the Compose setup.
   Requests to it still need signed tokens.
6. **Not yet tested on a real Pelican install.** These parts were checked:
   - The format matches the Pelican importer.
   - The scripts pass `bash -n` and ShellCheck in CI.
   - The generated configuration files look correct.
   - The download URLs and checksums exist, and so does the binary's path in the image.
   - The binary patch changes exactly 7 bytes.
   - The binary needs only glibc 2.34.

## License

Apache-2.0, like RustTalk. See `LICENSE`. RustTalk, LiveKit and Caddy are covered by their own licenses (all Apache-2.0).
