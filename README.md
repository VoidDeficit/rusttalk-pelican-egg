# RustTalk server egg for Pelican

A [Pelican Panel](https://pelican.dev) egg that runs your own [RustTalk](https://github.com/rusttalkcrew/rusttalk-next)
server. Unofficial and not supported by the RustTalk project. The official setup is `deploy/docker-compose.yml` in the RustTalk repository.

| File | Purpose |
|---|---|
| `egg-rusttalk.json` | The egg (format `PLCN_v3`, current Pelican) |
| `egg-rusttalk-plcn_v2.json` | Same egg for older Pelican versions |
| `src/install.sh`, `src/start.sh` | Install and start scripts embedded in the egg |
| `src/build-egg.ps1` | Rebuilds both JSON files from `src/` (run it after every change) |

## What the egg does

It runs three programs in one container:

- **Caddy 2.11.4** serves HTTPS on the main port and forwards `/v1/*` to the API and `/rtc` to LiveKit.
- **LiveKit 1.13.11** handles voice and video. It needs exactly **one** port, used for both TCP and UDP. No port range is needed.
- **RustTalk API**: RustTalk publishes no server binary, so the install script takes it from the official image
  `ghcr.io/rusttalkcrew/rusttalk-api:<version>`.

Every download is checked against SHA-256 or SHA-512 checksums. The runtime image is `ghcr.io/pelican-eggs/yolks:debian`
and the installer image is `ghcr.io/pelican-eggs/installers:debian`.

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
| `RUSTTALK_VERSION` | yes | Defaults to `0.12.0`. To update, change it and click **Reinstall**. |
| `RUSTTALK_DOMAIN` | no | Leave it empty for IP mode with a self-signed certificate. See Limits. |
| `LIVEKIT_API_SECRET` | no | Leave it empty and a secret is generated once and kept in `data/livekit.secret`. |
| File, message and rate limits | no | Empty means the server owner chooses in the server settings. |

## After the first start

- The server is ready when the console shows `API listening on port 8080`.
- The console should also show `Voice control link: OK (127.0.0.1)`. See "How it works" for what this means.
- **Files** contains `owner-invite.txt` with the owner link (`rusttalk://IP:PORT/i/…#…`). Open it in the RustTalk app
  to become the owner, and the file is removed afterwards. Every restart replaces a code nobody has used yet.
  Anyone with file access to the Pelican server can read the link, so limit what subusers can see.

## Backups and updates

- **Backup:** stop the server, then back up `data/` (database, `server.key`, encrypted files) and `tls/` (certificate).
  Without `tls/` the certificate pin changes, and every app has to trust the server again.
- **Update:** change `RUSTTALK_VERSION`, then click **Reinstall**. A reinstall replaces only the programs and `start.sh`.
  `data/` and `tls/` stay as they are.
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
3. **No server directory** (`rusttalk-index`) **and no automatic updates.** Update by reinstalling.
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
