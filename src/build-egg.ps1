# Builds ../egg-rusttalk.json and ../egg-rusttalk-plcn_v2.json from install.sh and start.sh.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding $false
$install = [IO.File]::ReadAllText((Join-Path $here 'install.sh'), $utf8) -replace "`r`n", "`n"
$start = ([IO.File]::ReadAllText((Join-Path $here 'start.sh'), $utf8) -replace "`r`n", "`n").TrimEnd("`n")
$install = $install.Replace('@@START_SH@@', $start)

function Var($name, $env, $desc, $default, $rules, $view, $edit, $sort) {
    [ordered]@{
        name = $name; description = $desc; env_variable = $env; default_value = $default
        user_viewable = $view; user_editable = $edit; rules = @($rules); sort = $sort
    }
}

$egg = [ordered]@{
    _comment = 'RustTalk server (API + LiveKit + Caddy in one container). Private egg, not official.'
    meta = [ordered]@{ version = 'PLCN_v3'; update_url = 'https://raw.githubusercontent.com/VoidDeficit/rusttalk-pelican-egg/main/egg-rusttalk.json' }
    exported_at = '2026-11-29T00:00:00+00:00'
    name = 'RustTalk Server'
    author = 'selfhost@rusttalk.invalid'
    uuid = '6b0f3c52-9a51-4d1e-8f43-2c7e5d1a9b70'
    description = 'End-to-end encrypted chat and voice server (RustTalk). Runs the RustTalk API, LiveKit for voice and Caddy for HTTPS in one container. Needs two allocations: the main one (HTTPS) and a second one for voice media (TCP+UDP).'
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
    variables = @(
        (Var 'RustTalk version' 'RUSTTALK_VERSION' 'Server version from ghcr.io/rusttalkcrew/rusttalk-api, e.g. 0.12.0. Change it and reinstall to update.' '0.12.0' @('required', 'string', 'regex:/^v?[0-9]+\.[0-9]+(\.[0-9]+)?$/') $true $true 1),
        (Var 'Public IP' 'RUSTTALK_IP' 'Public IPv4 address of this machine. Used for voice and, without a domain, for invites and the self-signed certificate.' '' @('required', 'ipv4') $true $false 2),
        (Var 'Voice media port' 'RUSTTALK_MEDIA_PORT' 'Port of your SECOND allocation. LiveKit uses it for voice over UDP and TCP. Must match the allocation exactly.' '7882' @('required', 'integer', 'between:1024,65535') $true $false 3),
        (Var 'Domain (optional)' 'RUSTTALK_DOMAIN' 'Leave empty for IP mode with a self-signed certificate (recommended here). A domain gets a Let''s Encrypt certificate, but only works if the main allocation is port 443.' '' @('nullable', 'string', 'max:253') $true $false 4),
        (Var 'LiveKit secret (optional)' 'LIVEKIT_API_SECRET' 'Shared secret between the API and LiveKit. Leave empty and one is made and kept in data/livekit.secret. Otherwise at least 32 characters (openssl rand -hex 32).' '' @('nullable', 'string', 'min:32', 'max:128') $false $false 5),
        (Var 'Max file size (bytes)' 'RUSTTALK_FILE_MAX_BYTES' 'Optional cap per file. Empty: owners choose (default 32 MiB).' '' @('nullable', 'integer', 'min:1') $true $true 6),
        (Var 'Storage per member (bytes)' 'RUSTTALK_FILE_MEMBER_BYTES' 'Optional cap per member. Empty: owners choose.' '' @('nullable', 'integer', 'min:1') $true $true 7),
        (Var 'Storage per server (bytes)' 'RUSTTALK_FILE_SERVER_BYTES' 'Optional cap for all files. Empty: owners choose.' '' @('nullable', 'integer', 'min:1') $true $true 8),
        (Var 'File lifetime (seconds)' 'RUSTTALK_FILE_TTL_SECS' 'Optional cap on how long files are kept. Empty: owners choose.' '' @('nullable', 'integer', 'min:1') $true $true 9),
        (Var 'Messages kept per channel' 'RUSTTALK_MESSAGE_RETAIN' 'Optional cap. 0 keeps everything by default. Empty: no cap.' '' @('nullable', 'integer', 'min:0') $true $true 10),
        (Var 'Rate limits' 'RUSTTALK_RATE_LIMITS' 'Optional cap: strict, standard or relaxed. Empty: no cap.' '' @('nullable', 'string', 'in:strict,standard,relaxed') $true $true 11)
    )
}

$json = $egg | ConvertTo-Json -Depth 10
[IO.File]::WriteAllText((Join-Path (Split-Path $here) 'egg-rusttalk.json'), $json, $utf8)

# Fallback for older Pelican panels that do not know PLCN_v3 yet.
$egg.meta.version = 'PLCN_v2'
$egg.meta.update_url = 'https://raw.githubusercontent.com/VoidDeficit/rusttalk-pelican-egg/main/egg-rusttalk-plcn_v2.json'
$egg.Insert(11,'startup', 'bash ./start.sh')
$egg.Remove('startup_commands')
foreach ($v in $egg.variables) { $v.rules = ($v.rules -join '|') }
$json = $egg | ConvertTo-Json -Depth 10
[IO.File]::WriteAllText((Join-Path (Split-Path $here) 'egg-rusttalk-plcn_v2.json'), $json, $utf8)
"written"
