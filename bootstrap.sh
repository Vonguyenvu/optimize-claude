#!/usr/bin/env bash
# Bootstrap / re-sync the Claude Code setup on Ubuntu (Linux counterpart of bootstrap.ps1). Safe to re-run.
#   git clone https://github.com/Vonguyenvu/optimize-claude ~/dotfiles && bash ~/dotfiles/bootstrap.sh [--skip-install] [--skip-omniroute]
set -euo pipefail
skip_install=; skip_omni=
for a in "$@"; do
    case $a in
        --skip-install) skip_install=1 ;;
        --skip-omniroute) skip_omni=1 ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

repo=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
claude_dir="$HOME/.claude"
stamp=$(date +%Y%m%d-%H%M%S)
step() { printf '\033[36m==> %s\033[0m\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }
export PATH="$HOME/.local/bin:$PATH"

# link $1 -> $2; an existing non-link is kept as $1.bak-<stamp>
link() {
    [ "$(readlink -f "$1" 2>/dev/null)" = "$(readlink -f "$2")" ] && [ -L "$1" ] && return 0
    if [ -L "$1" ]; then rm "$1"; elif [ -e "$1" ]; then mv "$1" "$1.bak-$stamp"; fi
    ln -s "$2" "$1"
}

# CLAUDE.md, the free profile and wezterm all point at ~/dotfiles
step '~/dotfiles -> this repo'
[ "$(readlink -f "$HOME/dotfiles")" = "$repo" ] || link "$HOME/dotfiles" "$repo"

if [ -z "$skip_install" ]; then
    step 'Tools (apt)'
    # command -> apt package; check the command, not the package: NodeSource's nodejs bundles npm and conflicts with apt's npm
    declare -A pkgs=([git]=git [gh]=gh [curl]=curl [node]=nodejs [npm]=npm [python3]=python3 [python]=python-is-python3
        [rg]=ripgrep [fdfind]=fd-find [gcc]=gcc [mpv]=mpv)
    missing=()
    for c in "${!pkgs[@]}"; do have "$c" || missing+=("${pkgs[$c]}"); done
    if [ ${#missing[@]} -gt 0 ]; then
        echo "   installing ${missing[*]}"
        sudo apt-get update -qq && sudo apt-get install -y -qq "${missing[@]}"
    fi
    mkdir -p "$HOME/.local/bin"
    # Ubuntu names fd `fdfind`
    have fd || ln -sf "$(command -v fdfind)" "$HOME/.local/bin/fd"
    have uv || curl -LsSf https://astral.sh/uv/install.sh | sh
    have yt-dlp || uv tool install yt-dlp

    step 'Claude Code'
    have claude || curl -fsSL https://claude.ai/install.sh | bash

    step 'CLI add-ons (pyright, graphify, skillspector)'
    # --prefix ~/.local: no sudo for global npm packages
    have pyright-langserver || npm install -g --prefix "$HOME/.local" pyright >/dev/null
    have graphify || uv tool install graphifyy
    have skillspector || uv tool install skillspector
    # lua-lsp plugin needs it; not in apt
    have lua-language-server || echo '   lua-language-server not found: install it from https://github.com/LuaLS/lua-language-server/releases for the lua-lsp plugin'
fi

step 'Link ~/.claude/{hooks,tools} -> dotfiles (git pull updates them live)'
mkdir -p "$claude_dir"
for d in hooks tools; do link "$claude_dir/$d" "$repo/claude/$d"; done
# NTFS/exFAT clones or git without the x bit: make the Linux entry points runnable
chmod +x "$repo"/bin/omni "$repo"/bin/claude-free "$repo"/omniroute/omni.sh "$repo"/claude/hooks/graphify-auto.sh "$repo"/claude/statusline.sh "$repo"/bootstrap.sh 2>/dev/null || true

step 'CLAUDE.md -> import from dotfiles'
md="$claude_dir/CLAUDE.md"
import='@~/dotfiles/claude/CLAUDE.md'
if ! grep -qxF "$import" "$md" 2>/dev/null; then
    # keep any machine-local notes below the import
    local_notes=
    if [ -f "$md" ]; then cp "$md" "$md.bak-$stamp"; local_notes=$(sed '/^# graphify (auto-managed/,$d' "$md"); fi
    if [ -n "$local_notes" ]; then printf '%s\n%s\n' "$import" "$local_notes"; else echo "$import"; fi > "$md"
fi

step 'Merge settings.json (keeps your other keys)'
settings="$claude_dir/settings.json"
[ -f "$settings" ] && cp "$settings" "$settings.bak-$stamp"
python3 -I - "$repo/claude/settings.base.json" "$settings" "$HOME" <<'EOF'
import json, os, sys
# settings.base.json carries the Windows hook command; swap in the bash hook
base_txt = open(sys.argv[1], encoding='utf-8').read().replace(
    'powershell -NoProfile -ExecutionPolicy Bypass -File {HOME}/.claude/hooks/graphify-auto.ps1 -Event ',
    'bash {HOME}/.claude/hooks/graphify-auto.sh --event ')
base = json.loads(base_txt.replace('{HOME}', sys.argv[3]))
p = sys.argv[2]
cur = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}
cur.setdefault('model', base['model'])
for k in ('enabledPlugins', 'extraKnownMarketplaces'):
    cur.setdefault(k, {}).update(base[k])
hooks = cur.setdefault('hooks', {})
for ev, groups in base['hooks'].items():
    keep = [g for g in hooks.get(ev, []) if not any('graphify-auto.' in h.get('command', '') for h in g.get('hooks', []))]
    hooks[ev] = keep + groups
# status line script lives in dotfiles; setdefault keeps a statusLine the user set themselves
cur.setdefault('statusLine', {'type': 'command', 'command': os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), 'statusline.sh')})
json.dump(cur, open(p, 'w', encoding='utf-8'), indent=2)
EOF

step 'Claude Code plugins'
list=$(claude plugin list 2>&1 || true)
grep -qF 'ponytail@ponytail' <<<"$list" || claude plugin marketplace add https://github.com/DietrichGebert/ponytail.git >/dev/null || true
for p in ponytail@ponytail pyright-lsp@claude-plugins-official lua-lsp@claude-plugins-official; do
    grep -qF "$p" <<<"$list" || claude plugin install "$p" >/dev/null || echo "   could not install $p (log in with 'claude' first, then re-run)"
done

step 'WezTerm config (link ~/.config/wezterm -> dotfiles/wezterm)'
mkdir -p "$HOME/.config"
link "$HOME/.config/wezterm" "$repo/wezterm"
# ~/.wezterm.lua wins over ~/.config/wezterm: make it only redirect to dotfiles
if [ -f "$HOME/.wezterm.lua" ] && ! cmp -s "$HOME/.wezterm.lua" "$repo/wezterm/redirect.lua"; then
    cp "$HOME/.wezterm.lua" "$HOME/.wezterm.lua.bak-$stamp"
fi
cp "$repo/wezterm/redirect.lua" "$HOME/.wezterm.lua"
have wezterm || echo '   wezterm not installed: see https://wezterm.org/install/linux.html'

step 'Projects folder'
mkdir -p "$HOME/projects"

step 'dotfiles/bin and ~/.local/bin on PATH (omni, claude-free)'
line='export PATH="$HOME/dotfiles/bin:$HOME/.local/bin:$PATH"  # dotfiles'
grep -qxF "$line" "$HOME/.bashrc" 2>/dev/null || printf '\n%s\n' "$line" >> "$HOME/.bashrc"
export PATH="$repo/bin:$PATH"

if [ -z "$skip_omni" ]; then
    step 'OmniRoute (side projects only; ~1 GB, local 127.0.0.1)'
    bash "$repo/omniroute/omni.sh" install
fi

printf "\n\033[32mDone. Open a new terminal (PATH). Log in once with 'claude' if this is a new machine. Put projects in ~/projects.\033[0m\n"
