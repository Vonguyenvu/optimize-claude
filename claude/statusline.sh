#!/usr/bin/env bash
# Status line: model · [model thật khi dùng OmniRoute] · thư mục · nhánh git. Claude Code gửi JSON qua stdin.
in=$(cat)
model=$(jq -r '.model.display_name // .model.id // "?"' <<<"$in")
id=$(jq -r '.model.id // empty' <<<"$in")
dir=$(jq -r '.workspace.current_dir // .cwd // empty' <<<"$in")
[ -n "$id" ] && [ "$id" != "$model" ] && model="$model ($id)"
br=$(git -C "${dir:-.}" symbolic-ref --short HEAD 2>/dev/null)

# Qua OmniRoute (claude-free) model chọn chỉ là tên combo; lấy model thật của request gần nhất từ log.
# shortcut: không phân biệt phiên, lấy request mới nhất toàn máy; sai nếu chạy nhiều phiên cùng lúc.
real=
if [[ "${ANTHROPIC_BASE_URL:-}" == *127.0.0.1:20128* ]]; then
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline-omni"
    [ -f "$cache" ] && real=$(cat "$cache")
    if [ -z "$(find "$cache" -mmin -0.17 2>/dev/null)" ]; then   # cũ hơn ~10s: làm mới ở nền, không chặn
        mkdir -p "$(dirname "$cache")"
        (OMNIROUTE_API_KEY="$(cat "$HOME/.omniroute/client.key" 2>/dev/null)" omni -q usage logs --limit 60 --output json 2>/dev/null \
            | python3 -I -c '
import sys,json
s=sys.stdin.read()
try: d=json.loads(s[s.index("[\n"):])
except Exception: sys.exit()
r=[e for e in d if e.get("model") not in ("connection-test",None)]
if not r: sys.exit()
e=max(r,key=lambda e:e["timestamp"])
p=e["provider"]; p="ofm" if p.startswith("openai-compatible") else p
print(("%s/%s" % (p,e["model"])) + ("" if e.get("status")==200 else " [%s]" % e.get("status")))' > "$cache.tmp" 2>/dev/null
            [ -s "$cache.tmp" ] && mv "$cache.tmp" "$cache" || rm -f "$cache.tmp") >/dev/null 2>&1 &
    fi
fi

c=$'\033[36m'; g=$'\033[32m'; d=$'\033[2m'; y=$'\033[33m'; r=$'\033[0m'
out="${c}${model}${r}"
[ -n "$real" ] && out+=" ${g}→ ${real}${r}"
out+="  ${d}${dir##*/}${r}"
[ -n "$br" ] && out+="  ${y}⎇ ${br}${r}"
printf '%s' "$out"
