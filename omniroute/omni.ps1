# OmniRoute helper (side projects only — main `claude` never goes through it).
#   omni start | stop | status | dashboard | key <provider> | token | install | claude [claude args...]
# no param() block: an advanced script would swallow claude flags like -p (ambiguous with -ProgressAction/-PipelineVariable)
$Cmd = if ($args.Count) { [string]$args[0] } else { 'status' }
$Rest = @($args | Select-Object -Skip 1)

$ErrorActionPreference = 'Stop'
$Version = '3.8.54'                          # pinned; bump deliberately after a skillspector scan
$Root = Join-Path $HOME '.omniroute'
$App = Join-Path $Root 'app'
$Data = Join-Path $Root 'data'
$Cli = Join-Path $App 'node_modules\omniroute\bin\omniroute.mjs'
$Port = 20128
$Url = "http://127.0.0.1:$Port"
$TokenFile = Join-Path $Root 'client.key'          # OmniRoute API key for Claude (local only, user-only ACL)
$FreeConfig = Join-Path $HOME '.claude-free'  # separate Claude Code profile: no Claude login/history mixing

function Test-Up { $c = New-Object Net.Sockets.TcpClient; try { $c.ConnectAsync('127.0.0.1', $Port).Wait(1000) -and $c.Connected } catch { $false } finally { $c.Close() } }
function Invoke-Omni { $env:DATA_DIR = $Data; $env:OMNIROUTE_CLI_SKIP_REPO_ENV = '1'; & node $Cli @args }

function New-Secret([int]$n = 32, [switch]$Hex) {
    $b = New-Object byte[] $n; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
    if ($Hex) { return -join ($b | ForEach-Object { $_.ToString('x2') }) }
    [Convert]::ToBase64String($b).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

function Install-Omni {
    New-Item -ItemType Directory -Force $App, $Data | Out-Null
    if (-not (Test-Path (Join-Path $App 'package.json'))) { '{"name":"omniroute-host","private":true}' | Set-Content (Join-Path $App 'package.json') }
    if (-not (Test-Path $Cli) -or ((Get-Content (Join-Path $App 'node_modules\omniroute\package.json') -Raw | ConvertFrom-Json).version -ne $Version)) {
        Push-Location $App; try { npm install "omniroute@$Version" --save-exact --no-fund --no-audit } finally { Pop-Location }
    }
    # Behind a corporate proxy Playwright's Chromium goes direct and Cloudflare Playground fails (502); pass HTTPS_PROXY to it.
    # shortcut: patches the bundled chunk (re-applied on every install), drop it if OmniRoute adds a proxy option for cfp.
    $flags = '"--no-default-browser-check"]'
    Get-ChildItem (Join-Path $App 'node_modules\omniroute\dist\.build\next\server\chunks') -Filter 'open-sse_executors_cloudflare-playground_ts_*.js' | ForEach-Object {
        $js = Get-Content $_.FullName -Raw
        if ($js.Contains($flags) -and -not $js.Contains('HTTPS_PROXY')) {
            [IO.File]::WriteAllText($_.FullName, $js.Replace($flags, '"--no-default-browser-check",...(process.env.HTTPS_PROXY?["--proxy-server="+process.env.HTTPS_PROXY]:[])]'))
        }
    }
    $envFile = Join-Path $Data '.env'
    if (-not (Test-Path $envFile)) {
        # secrets live only on this machine (never in git)
        @(
            "PORT=$Port", 'HOSTNAME=127.0.0.1', 'HOST=127.0.0.1',
            "JWT_SECRET=$(New-Secret 48)", "API_KEY_SECRET=$(New-Secret -Hex)", "STORAGE_ENCRYPTION_KEY=$(New-Secret -Hex)", 'STORAGE_ENCRYPTION_KEY_VERSION=v1',
            "INITIAL_PASSWORD=$(New-Secret 12)", 'REQUIRE_API_KEY=false', 'AUTH_COOKIE_SECURE=false'
        ) | Set-Content $envFile -Encoding ascii
        icacls $envFile /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null
        Write-Host "Dashboard password: $((Select-String -Path $envFile -Pattern '^INITIAL_PASSWORD=(.*)').Matches[0].Groups[1].Value)  (stored in $envFile)"
    }
    # Claude profile for side projects: index hooks as the main profile, short free-rules instead of the main
    # CLAUDE.md (which has the delegation rules -> a free model would delegate to itself)
    New-Item -ItemType Directory -Force $FreeConfig | Out-Null
    foreach ($d in 'hooks', 'tools') {
        $dst = Join-Path $FreeConfig $d
        if (-not (Test-Path $dst)) { New-Item -ItemType Junction -Path $dst -Target (Join-Path $HOME ".claude\$d") | Out-Null }
    }
    $md = Join-Path $FreeConfig 'CLAUDE.md'
    '@~/dotfiles/claude/free-rules.md' | Set-Content $md -Encoding utf8
    $main = Join-Path $HOME '.claude\settings.json'
    $free = Join-Path $FreeConfig 'settings.json'
    if (Test-Path $main) {
        # re-sync UI/plugin keys from ~/.claude on every run; other keys already in the free profile are kept
        $s = Get-Content $main -Raw | ConvertFrom-Json
        $o = if (Test-Path $free) { Get-Content $free -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
        foreach ($k in 'hooks', 'enabledPlugins', 'extraKnownMarketplaces', 'theme') {
            if ($null -ne $s.$k) { $o | Add-Member -NotePropertyName $k -NotePropertyValue $s.$k -Force }
        }
        $o | ConvertTo-Json -Depth 20 | Set-Content $free -Encoding utf8
    }
}

# Our Free Model (github.com/Ebony-Vinyl/dsh-our-free-model, standalone mode, ~/our-free-model): OpenCode/Kilo free lanes
# behind an OpenAI-compatible gateway on 127.0.0.1:18900, registered in OmniRoute as provider node prefix `ofm`.
# User-requested 2026-11-30 knowing the free lane imitates the OpenCode client (may be blocked any time). Needs Bun.
$Ofm = Join-Path $HOME 'our-free-model'
function Start-Ofm {
    if (-not (Test-Path (Join-Path $Ofm 'packages\standalone\cli.mjs'))) { return }
    $c = New-Object Net.Sockets.TcpClient
    try { if ($c.ConnectAsync('127.0.0.1', 18900).Wait(500) -and $c.Connected) { return } } catch {} finally { $c.Close() }
    # port down = no live gateway; after a reboot the lock's PID can be reused by another process and blocks startup
    $lock = Join-Path $HOME '.our-free-model\service.lock'
    if (Test-Path $lock) { Remove-Item $lock -Force }
    Start-Process node -ArgumentList "packages/standalone/cli.mjs --port 18900 --no-lan" -WorkingDirectory $Ofm -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $Root 'ofm.log') -RedirectStandardError (Join-Path $Root 'ofm.err.log') | Out-Null
}

function Start-Omni {
    Start-Ofm
    if (Test-Up) { return }
    if (-not (Test-Path $Cli)) { Install-Omni }
    $env:DATA_DIR = $Data; $env:OMNIROUTE_CLI_SKIP_REPO_ENV = '1'; $env:OMNIROUTE_SERVER_HOST = '127.0.0.1'
    Start-Process node -ArgumentList "`"$Cli`" serve --no-open --no-tray --port $Port" -WindowStyle Hidden `
        -RedirectStandardOutput (Join-Path $Root 'server.log') -RedirectStandardError (Join-Path $Root 'server.err.log') | Out-Null
    foreach ($i in 1..60) { if (Test-Up) { return }; Start-Sleep -Milliseconds 500 }
    throw "OmniRoute did not start; see $Root\server.err.log"
}

# Keyless free providers + combos + client key. Idempotent. Re-tested 2026-11-30:
#   free-code: DuckDuckGo models that do real tool calls (needed by claude-free); rate-limits fast.
#   free-chat: Cloudflare Playground (strong models, text only - no tool calls); needs Chromium for OmniRoute's playwright-core.
function Initialize-Free {
    Start-Omni
    $env:DATA_DIR = $Data; $env:OMNIROUTE_CLI_SKIP_REPO_ENV = '1'
    & node (Join-Path $App 'node_modules\playwright-core\cli.js') install chromium | Out-Null
    $have = (Invoke-Omni -q --no-color providers list) -join "`n"
    foreach ($p in 'duckduckgo-web', 'cloudflare-playground') {
        if ($have -notmatch [regex]::Escape($p)) { Invoke-Omni -q providers add $p --no-credential --yes | Out-Null }
    }
    $combos = (Invoke-Omni -q --no-color combo list) -join "`n"
    $want = [ordered]@{
        # OpenRouter Nemotron Ultra first (`omni key openrouter`; takes 12k+ token requests, ~50 free requests/day), then Groq
        # (`omni key groq`; 8k tokens/min per model), DuckDuckGo as keyless fallback. Tested 2026-11-30.
        # ofm/* only exist after the Our Free Model node is set up (see README); first in line when present.
        # Benchmark 2026-12-03 (scout + summary task): ofm deepseek-v4.1/mimo-v2.6/deepseek-v4/nemotron-3.5 correct in 7-30s;
        # Groq dropped from free-code 2026-12-05: Claude Code prompt (~69k) is far above its 8k tokens/min, so it always failed.
        # groq gpt-oss wrong/slow, ddgw >180s (kept last only as keyless resort); ofm kimi-k3/glm-5.3/nemotron-3-ultra/longcat gave 429.
        'free-code' = @('priority', ($(if (Test-Path $Ofm) { 'ofm/deepseek-v4.1-flash-free,ofm/mimo-v2.6-flash-free,ofm/deepseek-v4-flash-free,ofm/nemotron-3.5-super-vl-free,ofm/big-pickle,' } else { '' }) + 'openrouter/nvidia/nemotron-3-ultra-550b-a55b:free,openrouter/nvidia/nemotron-3.5-super-vl:free,ddgw/mistral-small-2603'))
        'free-chat' = @('priority', ($(if (Test-Path $Ofm) { 'ofm/deepseek-v4.1-flash-free,ofm/mimo-v2.6-flash-free,' } else { '' }) + 'cfp/openai/gpt-oss-120b,cfp/deepseek-ai/deepseek-v4-pro-0813,cfp/zai-org/glm-5.2,cfp/moonshotai/kimi-k2.7-code'))
    }
    # combo list doesn't show models and there is no update: a stamp of the wanted lists triggers delete+recreate on change
    $stamp = Join-Path $HOME '.omniroute\combos.stamp'
    $sig = ($want.Keys | ForEach-Object { "$_=$($want[$_] -join ':')" }) -join "`n"
    $stale = -not (Test-Path $stamp) -or ((Get-Content $stamp -Raw).Trim() -ne $sig)
    foreach ($c in $want.Keys) {
        if ($stale -and $combos -match "\b$c\b") { Invoke-Omni -q combo delete $c --yes | Out-Null; $combos = $combos -replace "\b$c\b", '' }
        if ($combos -notmatch "\b$c\b") { Invoke-Omni -q combo create $c --strategy $want[$c][0] --models $want[$c][1] | Out-Null }
    }
    Set-Content $stamp $sig -Encoding utf8
    if (-not (Test-Path $TokenFile)) {
        # body via @file: Windows PowerShell 5.1 strips the quotes from inline JSON passed to native exes
        $body = Join-Path $Root 'apikey-body.json'
        '{"name":"claude-free"}' | Set-Content $body -Encoding ascii
        $raw = (Invoke-Omni -q --output json api api-keys post-api-keys --body "@$body") -join "`n"
        Remove-Item $body
        ($raw.Substring($raw.IndexOf('{')) | ConvertFrom-Json).key | Set-Content $TokenFile -Encoding ascii -NoNewline
        icacls $TokenFile /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null
    }
    'free providers, combos (free-code, free-chat) and client key ready'
}

switch ($Cmd) {
    'install' { Install-Omni; Initialize-Free }
    'setup-free' { Initialize-Free }
    'start' { Start-Omni; "OmniRoute up at $Url" }
    'stop' {
        Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*omniroute*serve*' } |
            ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
        'stopped'
    }
    'status' { if (Test-Up) { "up: $Url  (dashboard: omni dashboard)" } else { 'down (omni start)' } }
    'dashboard' { Start-Omni; Start-Process "$Url/dashboard" }
    'key' {
        # omni key gemini   -> paste the provider API key when prompted (not echoed, not in history)
        Start-Omni
        $sec = Read-Host "API key for $($Rest[0])" -AsSecureString
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
        $plain | Invoke-Omni keys add $Rest[0] --stdin
    }
    'token' {
        # paste an OmniRoute API key created in the dashboard (Endpoint/API Keys)
        $sec = Read-Host 'OmniRoute API key' -AsSecureString
        $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
        Set-Content $TokenFile $plain.Trim() -Encoding ascii -NoNewline
        icacls $TokenFile /inheritance:r /grant:r "$($env:USERNAME):(R,W)" | Out-Null
        'saved'
    }
    'claude' {
        Start-Omni
        $env:CLAUDE_CONFIG_DIR = $FreeConfig
        $env:ANTHROPIC_BASE_URL = $Url
        $env:ANTHROPIC_AUTH_TOKEN = if (Test-Path $TokenFile) { (Get-Content $TokenFile -Raw).Trim() } else { 'omniroute-no-auth' }
        $env:CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY = '1'
        Remove-Item Env:ANTHROPIC_API_KEY -ErrorAction SilentlyContinue
        # default combo free-code (tool-calling models; see README). Window: unknown gateway ids otherwise assume 1M.
        $env:ANTHROPIC_MODEL = if ($env:OMNI_MODEL) { $env:OMNI_MODEL } else { 'free-code' }
        if (-not $env:CLAUDE_CODE_MAX_CONTEXT_TOKENS) { $env:CLAUDE_CODE_MAX_CONTEXT_TOKENS = '128000' }
        # background calls (titles, summaries) use the same free-code combo (Groq removed)
        # a model outside availableModels falls back to the opus/sonnet alias, which must not be a Claude id OmniRoute can't route
        foreach ($v in 'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_SONNET_MODEL') { if (-not (Test-Path "Env:$v")) { Set-Item "Env:$v" 'free-code' } }
        if (-not $env:ANTHROPIC_DEFAULT_HAIKU_MODEL) { $env:ANTHROPIC_DEFAULT_HAIKU_MODEL = 'free-code' }
        # Lean prompt without --bare: --bare sets CLAUDE_CODE_SIMPLE=1, which keeps only Bash/Edit/Read (no Write/Glob/Grep).
        # Skip user settings (plugins, hooks), MCP and slash commands; house rules come from ~/.claude-free/CLAUDE.md.
        # OMNI_FULL=1 = full prompt for delegated -p runs.
        # Lean only for delegated `-p` runs; interactive sessions get the normal UI (/model, slash commands, plugins).
        $print = $Rest | Where-Object { $_ -in '-p', '--print' }
        if ($print -and -not $env:OMNI_FULL) { $Rest = @('--setting-sources', 'project,local', '--strict-mcp-config', '--disable-slash-commands', '--tools', 'Read,Edit,Write,Bash,Glob,Grep') + $Rest }
        # /model shows only models that passed a real claude-free coding test (2026-12-05).
        # Dropped: dva/cxa/mmcode/unc/mistral (errors), groq (8k limit), Kilo pool (429 fast), models that timed out or answered wrong.
        # full-screen renderer (main claude gets it via account flags; the free profile has none): /exit then restores the terminal
        if (-not $print -and -not $env:CLAUDE_CODE_NO_FLICKER) { $env:CLAUDE_CODE_NO_FLICKER = '1' }
        & claude --settings (Join-Path $PSScriptRoot 'claude-free-settings.json') @Rest
    }
    default { Invoke-Omni $Cmd @Rest }
}
