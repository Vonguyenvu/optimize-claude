#!/usr/bin/env bash
# Linux port of graphify-auto.ps1 (same behaviour; keep the two in sync).
#   --event start : SessionStart hook -> build if missing, else incremental update
#   --event stop  : Stop hook         -> incremental update if an index exists (debounced 3 min)
#   --worker DIR  : internal, does the actual work in a detached background process
event=start; worker=; dir=
while [ $# -gt 0 ]; do
    case $1 in
        --event) event=$2; shift ;;
        --worker) worker=1; dir=$2; shift ;;
    esac
    shift
done

tools="$HOME/.claude/tools"
state="${TMPDIR:-/tmp}/claude-index-auto-$(id -u)"
mkdir -p "$state"
key() { printf '%s' "$1" | md5sum | cut -c1-32; }
recent() { [ -n "$(find "$1" -maxdepth 0 -mmin "-$2" 2>/dev/null)" ]; }  # file modified less than $2 minutes ago

git_exclude() {
    local excl="$1/.git/info/exclude"
    [ -d "$1/.git" ] || return 0
    grep -qxF "$2" "$excl" 2>/dev/null && return 0
    mkdir -p "$(dirname "$excl")"
    printf '\n%s\n' "$2" >> "$excl"
}

if [ -n "$worker" ]; then
    k=$(key "$dir")
    lock="$state/$k.lock"
    recent "$lock" 15 && exit 0
    echo $$ > "$lock"
    trap 'rm -f "$lock"' EXIT
    log="$state/$k.log"
    echo "[$(date +%FT%T)] $event $dir" > "$log"

    det=$(python3 -I "$tools/sqlmap.py" --detect "$dir")
    echo "detect: $det" >> "$log"
    case $det in *sql=1*) has_sql=1 ;; *) has_sql= ;; esac
    case $det in *code=1*) has_code=1 ;; *) has_code= ;; esac

    if [ -n "$has_sql" ]; then
        python3 -I "$tools/sqlmap.py" "$dir" >> "$log" 2>&1
        git_exclude "$dir" '.sqlmap/'
    fi

    if [ -n "$has_code" ] && command -v graphify >/dev/null; then
        ign="$dir/.graphifyignore"
        if [ -n "$has_sql" ] && [ ! -e "$ign" ]; then
            # graphify AST fails on every .sql file and retries them forever -> skip them
            echo '*.sql' > "$ign"
            git_exclude "$dir" '.graphifyignore'
        fi
        if [ -f "$dir/graphify-out/graph.json" ]; then
            graphify update "$dir" >> "$log" 2>&1
        elif [ "$event" = start ]; then
            graphify extract "$dir" --code-only >> "$log" 2>&1
            graphify cluster-only "$dir" --no-label >> "$log" 2>&1
        fi
        git_exclude "$dir" 'graphify-out/'
    fi

    # GDScript (Godot): graphify has no parser for it -> gdmap symbol index
    if [ -f "$tools/gdmap.py" ] && [ -n "$(find "$dir" -maxdepth 4 -type f -name '*.gd' -print -quit 2>/dev/null)" ]; then
        python3 -I "$tools/gdmap.py" "$dir" >> "$log" 2>&1
        git_exclude "$dir" '.gdmap/'
    fi
    exit 0
fi

# --- hook entry: decide quickly, then hand off to a background worker ---
cwd=$(python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("cwd") or "")' 2>/dev/null)
[ -n "$cwd" ] || cwd=$PWD
cwd=${cwd%/}
[ -n "$cwd" ] || exit 0  # filesystem root

# never index home, system dirs or download/app-data folders
case $cwd in
    "$HOME" | "$HOME/Desktop" | "$HOME/Documents" | /media | /mnt) exit 0 ;;
    "$HOME/Downloads"* | "$HOME/.cache"* | "$HOME/.config"* | "$HOME/.local"* | /usr* | /etc* | /opt* | /var* | /proc* | /sys* | /tmp | /bin* | /boot*) exit 0 ;;
esac
# a mounted drive's root (/media/<user>/<volume>) is like a Windows drive root
case $cwd in /media/*/*) [ "$(dirname "$(dirname "$cwd")")" = /media ] && exit 0 ;; esac

has_index=
[ -f "$cwd/graphify-out/graph.json" ] || [ -f "$cwd/.sqlmap/SQLMAP.md" ] || [ -f "$cwd/.gdmap/GDMAP.md" ] && has_index=1
if [ "$event" = stop ]; then
    [ -n "$has_index" ] || exit 0
    recent "$state/$(key "$cwd").log" 3 && exit 0
elif [ -z "$has_index" ]; then
    # only index real projects (build markers, or .sql files near the top)
    is_project=
    for m in .git project.godot package.json pyproject.toml requirements.txt setup.py go.mod Cargo.toml pom.xml build.gradle build.gradle.kts composer.json Gemfile CMakeLists.txt Makefile deno.json pubspec.yaml; do
        [ -e "$cwd/$m" ] && { is_project=1; break; }
    done
    [ -z "$is_project" ] && [ -n "$(find "$cwd" -maxdepth 1 -type f \( -name '*.sln' -o -name '*.csproj' \) -print -quit 2>/dev/null)" ] && is_project=1
    [ -z "$is_project" ] && [ -n "$(find "$cwd" -maxdepth 3 -type f -name '*.sql' -print -quit 2>/dev/null)" ] && is_project=1
    [ -n "$is_project" ] || exit 0
fi

setsid nohup bash "$0" --worker "$cwd" --event "$event" </dev/null >/dev/null 2>&1 &
exit 0
