#!/usr/bin/env bash
# Linux port of omni.ps1 (side projects only — main `claude` never goes through it). Keep the two in sync.
#   omni start | stop | status | dashboard | key <provider> | token | install | setup-free | claude [claude args...]
set -euo pipefail
cmd=${1:-status}
[ $# -gt 0 ] && shift

here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
version=3.8.54                              # pinned; bump deliberately after a skillspector scan
root="$HOME/.omniroute"
app="$root/app"
data="$root/data"
cli="$app/node_modules/omniroute/bin/omniroute.mjs"
port=20128
url="http://127.0.0.1:$port"
token_file="$root/client.key"               # OmniRoute API key for Claude (local only, mode 600)
free_config="$HOME/.claude-free"            # separate Claude Code profile: no Claude login/history mixing
ofm="$HOME/our-free-model"

port_up() { timeout 1 bash -c "exec 3<>/dev/tcp/127.0.0.1/$1" 2>/dev/null; }
omni() { DATA_DIR=$data OMNIROUTE_CLI_SKIP_REPO_ENV=1 node "$cli" "$@"; }
secret() { python3 -I -c "import secrets,sys; print(secrets.token_hex(32) if sys.argv[1]=='hex' else secrets.token_urlsafe(int(sys.argv[1])))" "$1"; }

install_omni() {
    mkdir -p "$app" "$data"
    [ -f "$app/package.json" ] || echo '{"name":"omniroute-host","private":true}' > "$app/package.json"
    local have=
    [ -f "$cli" ] && have=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$app/node_modules/omniroute/package.json")
    [ "$have" = "$version" ] || (cd "$app" && npm install "omniroute@$version" --save-exact --no-fund --no-audit)
    # Behind a corporate proxy Playwright's Chromium goes direct and Cloudflare Playground fails (502); pass HTTPS_PROXY to it.
    # shortcut: patches the bundled chunk (re-applied on every install), drop it if OmniRoute adds a proxy option for cfp.
    python3 -I - "$app/node_modules/omniroute/dist/.build/next/server/chunks" <<'EOF'
import glob, os, sys
flags = '"--no-default-browser-check"]'
for f in glob.glob(os.path.join(sys.argv[1], 'open-sse_executors_cloudflare-playground_ts_*.js')):
    js = open(f, encoding='utf-8').read()
    if flags in js and 'HTTPS_PROXY' not in js:
        open(f, 'w', encoding='utf-8').write(js.replace(flags, '"--no-default-browser-check",...(process.env.HTTPS_PROXY?["--proxy-server="+process.env.HTTPS_PROXY]:[])]'))
EOF
    local env_file="$data/.env"
    if [ ! -f "$env_file" ]; then
        # secrets live only on this machine (never in git)
        (umask 077; cat > "$env_file" <<EOF
PORT=$port
HOSTNAME=127.0.0.1
HOST=127.0.0.1
JWT_SECRET=$(secret 48)
API_KEY_SECRET=$(secret hex)
STORAGE_ENCRYPTION_KEY=$(secret hex)
STORAGE_ENCRYPTION_KEY_VERSION=v1
INITIAL_PASSWORD=$(secret 12)
REQUIRE_API_KEY=false
AUTH_COOKIE_SECURE=false
EOF
        )
        echo "Dashboard password: $(sed -n 's/^INITIAL_PASSWORD=//p' "$env_file")  (stored in $env_file)"
    fi
    # Claude profile for side projects: index hooks as the main profile, short free-rules instead of the main
    # CLAUDE.md (which has the delegation rules -> a free model would delegate to itself)
    mkdir -p "$free_config"
    for d in hooks tools; do
        [ -e "$free_config/$d" ] || ln -s "$HOME/.claude/$d" "$free_config/$d"
    done
    echo '@~/dotfiles/claude/free-rules.md' > "$free_config/CLAUDE.md"
    # re-sync UI/plugin keys from ~/.claude on every run; other keys already in the free profile are kept
    [ -f "$HOME/.claude/settings.json" ] && python3 -I - "$HOME/.claude/settings.json" "$free_config/settings.json" <<'EOF'
import json, os, sys
s = json.load(open(sys.argv[1], encoding='utf-8'))
o = json.load(open(sys.argv[2], encoding='utf-8')) if os.path.exists(sys.argv[2]) else {}
for k in ('hooks', 'enabledPlugins', 'extraKnownMarketplaces', 'theme', 'statusLine'):
    if s.get(k) is not None:
        o[k] = s[k]
json.dump(o, open(sys.argv[2], 'w', encoding='utf-8'), indent=2)
EOF
    return 0
}

# Our Free Model (see omni.ps1 / README): gateway on 127.0.0.1:18900, registered in OmniRoute with prefix `ofm`. Needs Bun.
start_ofm() {
    [ -f "$ofm/packages/standalone/cli.mjs" ] || return 0
    port_up 18900 && return 0
    # port down = no live gateway; after a reboot the lock's PID can be reused by another process and blocks startup
    rm -f "$HOME/.our-free-model/service.lock"
    (cd "$ofm" && setsid nohup node packages/standalone/cli.mjs --port 18900 --no-lan </dev/null >"$root/ofm.log" 2>"$root/ofm.err.log" &)
}

start_omni() {
    start_ofm
    port_up $port && return 0
    [ -f "$cli" ] || install_omni
    OMNIROUTE_SERVER_HOST=127.0.0.1 DATA_DIR=$data OMNIROUTE_CLI_SKIP_REPO_ENV=1 setsid nohup node "$cli" serve --no-open --no-tray --port $port \
        </dev/null >"$root/server.log" 2>"$root/server.err.log" &
    for _ in $(seq 60); do port_up $port && return 0; sleep 0.5; done
    echo "OmniRoute did not start; see $root/server.err.log" >&2
    exit 1
}

# Keyless free providers + combos + client key. Idempotent. Model lists: same as omni.ps1 (see its benchmark notes).
initialize_free() {
    start_omni
    # Chromium for Cloudflare Playground; if it fails to launch: sudo npx playwright install-deps chromium
    DATA_DIR=$data OMNIROUTE_CLI_SKIP_REPO_ENV=1 node "$app/node_modules/playwright-core/cli.js" install chromium >/dev/null
    local have combos
    have=$(omni -q --no-color providers list)
    for p in duckduckgo-web cloudflare-playground; do
        grep -qF "$p" <<<"$have" || omni -q providers add "$p" --no-credential --yes >/dev/null
    done
    local ofm_code= ofm_chat=
    [ -d "$ofm" ] && ofm_code='ofm/deepseek-v4.1-flash-free,ofm/mimo-v2.6-flash-free,ofm/deepseek-v4-flash-free,ofm/nemotron-3.5-super-vl-free,ofm/big-pickle,'
    [ -d "$ofm" ] && ofm_chat='ofm/deepseek-v4.1-flash-free,ofm/mimo-v2.6-flash-free,'
    local -A want=(
        [free-code]="${ofm_code}openrouter/z-ai/glm-5.3:free,openrouter/recursive/flint-v1.1:free,openrouter/nvidia/nemotron-3-ultra-550b-a55b:free,openrouter/nvidia/nemotron-3.5-super-vl:free,gemini/gemini-3-flash-preview,gemini/gemini-3.1-flash-lite"
        [free-chat]="${ofm_chat}cfp/openai/gpt-oss-120b,cfp/deepseek-ai/deepseek-v4-pro-0813,cfp/zai-org/glm-5.2,cfp/moonshotai/kimi-k2.7-code"
    )
    # combo list doesn't show models and there is no update: a stamp of the wanted lists triggers delete+recreate on change
    local stamp="$root/combos.stamp" sig="free-code=priority:${want[free-code]}
free-chat=priority:${want[free-chat]}" stale=
    [ "$(cat "$stamp" 2>/dev/null)" = "$sig" ] || stale=1
    combos=$(omni -q --no-color combo list)
    for c in free-code free-chat; do
        if [ -n "$stale" ] && grep -qw -- "$c" <<<"$combos"; then
            omni -q combo delete "$c" --yes >/dev/null
            combos=$(sed "s/\b$c\b//g" <<<"$combos")
        fi
        grep -qw -- "$c" <<<"$combos" || omni -q combo create "$c" --strategy priority --models "${want[$c]}" >/dev/null
    done
    printf '%s' "$sig" > "$stamp"
    if [ ! -f "$token_file" ]; then
        local body="$root/apikey-body.json" raw
        echo '{"name":"claude-free"}' > "$body"
        raw=$(omni -q --output json api api-keys post-api-keys --body "@$body")
        rm -f "$body"
        (umask 077; python3 -I -c 'import json,sys; s=sys.stdin.read(); sys.stdout.write(json.loads(s[s.index("{"):])["key"])' <<<"$raw" > "$token_file")
    fi
    echo 'free providers, combos (free-code, free-chat) and client key ready'
}

case $cmd in
    install) install_omni; initialize_free ;;
    setup-free) initialize_free ;;
    start) start_omni; echo "OmniRoute up at $url" ;;
    stop) pkill -f 'omniroute.*serve' || true; echo stopped ;;
    status) if port_up $port; then echo "up: $url  (dashboard: omni dashboard)"; else echo 'down (omni start)'; fi ;;
    dashboard) start_omni; xdg-open "$url/dashboard" >/dev/null 2>&1 & ;;
    key)
        # omni key gemini   -> paste the provider API key when prompted (not echoed, not in history)
        start_omni
        read -rsp "API key for $1: " k; echo
        printf '%s' "$k" | omni keys add "$1" --stdin
        ;;
    token)
        # paste an OmniRoute API key created in the dashboard (Endpoint/API Keys)
        read -rsp 'OmniRoute API key: ' k; echo
        (umask 077; printf '%s' "$(echo "$k" | xargs)" > "$token_file")
        echo saved
        ;;
    claude)
        start_omni
        export CLAUDE_CONFIG_DIR=$free_config
        export ANTHROPIC_BASE_URL=$url
        if [ -f "$token_file" ]; then ANTHROPIC_AUTH_TOKEN=$(cat "$token_file"); else ANTHROPIC_AUTH_TOKEN=omniroute-no-auth; fi
        export ANTHROPIC_AUTH_TOKEN
        export CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY=1
        unset ANTHROPIC_API_KEY
        # default combo free-code; a model outside availableModels falls back to the opus/sonnet/haiku alias,
        # which must not be a Claude id OmniRoute can't route
        export ANTHROPIC_MODEL=${OMNI_MODEL:-free-code}
        export CLAUDE_CODE_MAX_CONTEXT_TOKENS=${CLAUDE_CODE_MAX_CONTEXT_TOKENS:-128000}
        export ANTHROPIC_DEFAULT_OPUS_MODEL=${ANTHROPIC_DEFAULT_OPUS_MODEL:-${OMNI_MODEL:-free-code}}
        export ANTHROPIC_DEFAULT_SONNET_MODEL=${ANTHROPIC_DEFAULT_SONNET_MODEL:-${OMNI_MODEL:-free-code}}
        export ANTHROPIC_DEFAULT_HAIKU_MODEL=${ANTHROPIC_DEFAULT_HAIKU_MODEL:-${OMNI_MODEL:-free-code}}
        # Lean prompt only for delegated `-p` runs (not --bare: it drops Write/Glob/Grep); OMNI_FULL=1 = full prompt.
        print=
        for a in "$@"; do case $a in -p | --print) print=1 ;; esac; done
        lean=()
        if [ -n "$print" ]; then
            [ -n "${OMNI_FULL:-}" ] || lean=(--setting-sources project,local --strict-mcp-config --disable-slash-commands --tools Read,Edit,Write,Bash,Glob,Grep)
        else
            # interactive: full-screen renderer, so /exit restores the terminal
            export CLAUDE_CODE_NO_FLICKER=${CLAUDE_CODE_NO_FLICKER:-1}
        fi
        exec claude --settings "$here/claude-free-settings.json" "${lean[@]}" "$@"
        ;;
    *) omni "$cmd" "$@" ;;
esac
