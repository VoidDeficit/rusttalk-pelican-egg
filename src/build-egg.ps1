# Builds the egg JSON files from install.sh, update-api.sh and start.sh:
#   ../egg-rusttalk.json                 current Pelican (PLCN_v3)
#   ../egg-rusttalk-plcn_v2.json         older Pelican versions
#   ../egg-rusttalk-experimental.json    the experimental build (PLCN_v3)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding $false
$install = [IO.File]::ReadAllText((Join-Path $here 'install.sh'), $utf8) -replace "`r`n", "`n"
$start = ([IO.File]::ReadAllText((Join-Path $here 'start.sh'), $utf8) -replace "`r`n", "`n").TrimEnd("`n")
$update = ([IO.File]::ReadAllText((Join-Path $here 'update-api.sh'), $utf8) -replace "`r`n", "`n").TrimEnd("`n")
$install = $install.Replace('@@START_SH@@', $start).Replace('@@UPDATE_SH@@', $update)

function Var($name, $env, $desc, $default, $rules, $view, $edit, $sort) {
    [ordered]@{
        name = $name; description = $desc; env_variable = $env; default_value = $default
        user_viewable = $view; user_editable = $edit; rules = @($rules); sort = $sort
    }
}

# The variables every RustTalk egg has. $repo is the image the API binary comes
# from and $versionDefault the version it starts on.
function EggVariables($repo, $versionDefault, $versionHelp) {
    @(
        (Var 'RustTalk version' 'RUSTTALK_VERSION' $versionHelp $versionDefault @('required', 'string', 'max:40', 'regex:/^[A-Za-z0-9.-]+$/') $true $true 1),
        (Var 'Public IP' 'RUSTTALK_IP' 'Public IPv4 address of this machine. Used for voice and, without a domain, for invites and the self-signed certificate.' '' @('required', 'ipv4') $true $false 2),
        (Var 'Voice media port' 'RUSTTALK_MEDIA_PORT' 'Port of your SECOND allocation. LiveKit uses it for voice over UDP and TCP. Must match the allocation exactly.' '7882' @('required', 'integer', 'between:1024,65535') $true $false 3),
        (Var 'Domain (optional)' 'RUSTTALK_DOMAIN' 'Leave empty for IP mode with a self-signed certificate (recommended here). A domain gets a Let''s Encrypt certificate, but only works if the main allocation is port 443.' '' @('nullable', 'string', 'max:253') $true $false 4),
        (Var 'Public address behind a reverse proxy (optional)' 'RUSTTALK_PUBLIC_ADDRESS' 'Only if your own reverse proxy (nginx, BunkerWeb, Traefik...) serves this server with a real certificate, e.g. chat.example.com. Invites then use this address and no certificate pin. Point the proxy at https://<node>:<main port> and allow WebSockets. Leave RUSTTALK_DOMAIN empty.' '' @('nullable', 'string', 'max:253', 'regex:/^(https:\/\/)?[A-Za-z0-9.-]+(:[0-9]+)?\/?$/') $true $false 4),
        (Var 'LiveKit secret (optional)' 'LIVEKIT_API_SECRET' 'Shared secret between the API and LiveKit. Leave empty and one is made and kept in data/livekit.secret. Otherwise at least 32 characters (openssl rand -hex 32).' '' @('nullable', 'string', 'min:32', 'max:128') $false $false 5),
        (Var 'RustTalk image' 'RUSTTALK_API_REPO' 'ghcr.io image the RustTalk API binary comes from, as owner/name. Only change it if you build your own.' $repo @('required', 'string', 'max:100', 'regex:/^[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+$/') $true $false 6),
        (Var 'Max file size (MiB)' 'RUSTTALK_FILE_MAX_MIB' 'Largest file people can upload. Owners can choose less in Server settings. Empty: owners choose freely. Default 32.' '32' @('nullable', 'integer', 'min:1') $true $true 7),
        (Var 'Storage per member (MiB)' 'RUSTTALK_FILE_MEMBER_MIB' 'Most storage one member can use. Owners can choose less. Empty: owners choose freely. Default 500.' '500' @('nullable', 'integer', 'min:1') $true $true 8),
        (Var 'Storage per server (GiB)' 'RUSTTALK_FILE_SERVER_GIB' 'Most storage all files together can use. Owners can choose less. Empty: owners choose freely. Default 5.' '5' @('nullable', 'integer', 'min:1') $true $true 9),
        (Var 'File lifetime (days)' 'RUSTTALK_FILE_TTL_DAYS' 'Longest time files are kept. Owners can choose less. Empty: owners choose freely. Default 30.' '30' @('nullable', 'integer', 'min:1') $true $true 10),
        (Var 'Messages kept per channel' 'RUSTTALK_MESSAGE_RETAIN' 'Most messages each channel keeps. Owners can choose less. 0 or empty: owners may keep everything. Default 10000.' '10000' @('nullable', 'integer', 'min:0') $true $true 11),
        (Var 'Rate limits' 'RUSTTALK_RATE_LIMITS' 'Loosest rate limit owners can pick: strict, standard or relaxed. Empty: owners choose freely. Default standard.' 'standard' @('nullable', 'string', 'in:strict,standard,relaxed') $true $true 12),
        (Var 'Custom emoji per server' 'RUSTTALK_EMOJI_MAX' 'Most custom emoji a server can have. Default 100.' '100' @('nullable', 'integer', 'min:1') $true $true 13),
        (Var 'Stickers per server' 'RUSTTALK_STICKER_MAX' 'Most stickers a server can have. Empty: owners choose freely. Default 50.' '50' @('nullable', 'integer', 'min:1') $true $true 14)
    )
}

function Egg($comment, $updateUrl, $name, $uuid, $description, $repo, $versionDefault, $versionHelp) {
    [ordered]@{
        _comment = $comment
        meta = [ordered]@{ version = 'PLCN_v3'; update_url = $updateUrl }
        exported_at = '2026-11-29T00:00:00+00:00'
        name = $name
        author = 'selfhost@rusttalk.invalid'
        uuid = $uuid
        description = $description
        tags = @('voice', 'chat', 'rusttalk')
        features = @()
        docker_images = [ordered]@{ 'Debian' = 'ghcr.io/pelican-eggs/yolks:debian' }
        file_denylist = @()
        startup_commands = [ordered]@{ 'Default' = 'bash ./start.sh' }
        config = [ordered]@{
            files = '{}'
            startup = '{"done": "API listening on port 8080"}'
            logs = '{}'
            stop = '^C'
        }
        scripts = [ordered]@{
            installation = [ordered]@{
                script = $install
                container = 'ghcr.io/pelican-eggs/installers:debian'
                entrypoint = 'bash'
            }
        }
        variables = EggVariables $repo $versionDefault $versionHelp
    }
}

function WriteEgg($egg, $file) {
    $json = $egg | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText((Join-Path (Split-Path $here) $file), $json, $utf8)
    Write-Output "written $file"
}

$help = 'latest = update to the newest release on every restart. 0.12 = only updates within 0.12.x. 0.12.0 = stay on exactly this version. The database is backed up to backups/ before each update.'
$stable = Egg 'RustTalk server (API + LiveKit + Caddy in one container). Private egg, not official.' `
    'https://raw.githubusercontent.com/VoidDeficit/rusttalk-pelican-egg/main/egg-rusttalk.json' `
    'RustTalk Server' '6b0f3c52-9a51-4d1e-8f43-2c7e5d1a9b70' `
    'End-to-end encrypted chat and voice server (RustTalk). Runs the RustTalk API, LiveKit for voice and Caddy for HTTPS in one container. Needs two allocations: the main one (HTTPS) and a second one for voice media (TCP+UDP).' `
    'rusttalkcrew/rusttalk-api' 'latest' $help
WriteEgg $stable 'egg-rusttalk.json'

# Fallback for older Pelican panels that do not know PLCN_v3 yet.
$v2 = Egg 'RustTalk server (API + LiveKit + Caddy in one container). Private egg, not official.' `
    'https://raw.githubusercontent.com/VoidDeficit/rusttalk-pelican-egg/main/egg-rusttalk-plcn_v2.json' `
    'RustTalk Server' '6b0f3c52-9a51-4d1e-8f43-2c7e5d1a9b70' `
    'End-to-end encrypted chat and voice server (RustTalk). Runs the RustTalk API, LiveKit for voice and Caddy for HTTPS in one container. Needs two allocations: the main one (HTTPS) and a second one for voice media (TCP+UDP).' `
    'rusttalkcrew/rusttalk-api' 'latest' $help
$v2.meta.version = 'PLCN_v2'
$v2.Insert(11, 'startup', 'bash ./start.sh')
$v2.Remove('startup_commands')
foreach ($v in $v2.variables) { $v.rules = ($v.rules -join '|') }
WriteEgg $v2 'egg-rusttalk-plcn_v2.json'

$experimental = Egg 'RustTalk server on experimental builds. Private egg, not official.' `
    'https://raw.githubusercontent.com/VoidDeficit/rusttalk-pelican-egg/main/egg-rusttalk-experimental.json' `
    'RustTalk Server (experimental)' '3f6a1c8e-0d94-4b57-b2a1-9e7c5d3f8a46' `
    'Experimental RustTalk server that also stores the new Connections cards (the links and the game on a profile). Same API, LiveKit and Caddy in one container, built from the RustTalk branch voiddeficit/rusttalk-next on connections-experimental. Expect breakage between builds; not for a server you rely on.' `
    'voiddeficit/rusttalk-api' 'experimental' `
    'experimental = the newest experimental build on every restart. exp-1a2b3c4 = stay on exactly that build. The database is backed up to backups/ before each update.'
WriteEgg $experimental 'egg-rusttalk-experimental.json'
