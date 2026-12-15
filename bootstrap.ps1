# Bootstrap / re-sync the Claude Code setup on a Windows machine. Safe to re-run.
#   git clone https://github.com/Vonguyenvu/optimize-claude $HOME\dotfiles; powershell -ExecutionPolicy Bypass -File $HOME\dotfiles\bootstrap.ps1
param([switch]$SkipInstall, [switch]$SkipOmniRoute)

$ErrorActionPreference = 'Stop'
$Repo = $PSScriptRoot
$Claude = Join-Path $HOME '.claude'

function Step($m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Have($c) { [bool](Get-Command $c -ErrorAction SilentlyContinue) }
function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User') + ";$HOME\.local\bin"
}

if (-not $SkipInstall) {
    Step 'Tools (winget)'
    $pkgs = [ordered]@{
        git = 'Git.Git'; gh = 'GitHub.cli'; node = 'OpenJS.NodeJS.LTS'; python = 'Python.Python.3.12'
        uv = 'astral-sh.uv'; rg = 'BurntSushi.ripgrep.MSVC'; fd = 'sharkdp.fd'
        gcc = 'BrechtSanders.WinLibs.POSIX.UCRT'; 'lua-language-server' = 'LuaLS.lua-language-server'
        mpv = 'shinchiro.mpv'; 'yt-dlp' = 'yt-dlp.yt-dlp'
    }
    foreach ($cmd in $pkgs.Keys) {
        if (-not (Have $cmd)) {
            Write-Host "   installing $($pkgs[$cmd])"
            winget install -e --id $pkgs[$cmd] --silent --accept-package-agreements --accept-source-agreements | Out-Null
        }
    }
    Refresh-Path

    Step 'Claude Code'
    if (-not (Have claude)) { Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression; Refresh-Path }

    Step 'CLI add-ons (pyright, graphify, skillspector)'
    if (-not (Have pyright-langserver)) { npm install -g pyright | Out-Null }
    foreach ($t in @(@('graphify', 'graphifyy'), @('skillspector', 'skillspector'))) {
        if (-not (Have $t[0])) { uv tool install $t[1] | Out-Null }
    }
    Refresh-Path
}

Step 'Link ~/.claude/{hooks,tools} -> dotfiles (junctions: git pull updates them live)'
New-Item -ItemType Directory -Force $Claude | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
foreach ($d in 'hooks', 'tools') {
    $dst = Join-Path $Claude $d
    $src = Join-Path $Repo "claude\$d"
    $item = Get-Item $dst -Force -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType -eq 'Junction' -and $item.Target -contains $src) { continue }
    if ($item) { Rename-Item $dst "$d.bak-$stamp" }
    New-Item -ItemType Junction -Path $dst -Target $src | Out-Null
}

Step 'CLAUDE.md -> import from dotfiles'
$md = Join-Path $Claude 'CLAUDE.md'
$import = '@~/dotfiles/claude/CLAUDE.md'
if (-not ((Test-Path $md) -and (Select-String -Path $md -SimpleMatch $import -Quiet))) {
    if (Test-Path $md) { Copy-Item $md "$md.bak-$stamp" }
    # keep any machine-local notes below the import
    $local = if (Test-Path $md) { (Get-Content $md -Raw) -replace '(?s)^# graphify \(auto-managed.*', '' } else { '' }
    Set-Content $md "$import`n$local".TrimEnd() -Encoding utf8
}

Step 'Merge settings.json (keeps your other keys)'
$settings = Join-Path $Claude 'settings.json'
if (Test-Path $settings) { Copy-Item $settings "$settings.bak-$stamp" }
$homeFwd = $HOME -replace '\\', '/'
python -I -c @"
import json, os, sys
base = json.loads(open(sys.argv[1], encoding='utf-8').read().replace('{HOME}', sys.argv[3]))
p = sys.argv[2]
cur = json.load(open(p, encoding='utf-8')) if os.path.exists(p) else {}
cur.setdefault('model', base['model'])
for k in ('enabledPlugins', 'extraKnownMarketplaces'):
    cur.setdefault(k, {}).update(base[k])
hooks = cur.setdefault('hooks', {})
for ev, groups in base['hooks'].items():
    keep = [g for g in hooks.get(ev, []) if not any('graphify-auto.ps1' in h.get('command', '') for h in g.get('hooks', []))]
    hooks[ev] = keep + groups
json.dump(cur, open(p, 'w', encoding='utf-8'), indent=2)
"@ (Join-Path $Repo 'claude\settings.base.json') $settings $homeFwd

Step 'Claude Code plugins'
$list = claude plugin list 2>&1 | Out-String
if ($list -notmatch 'ponytail@ponytail') {
    claude plugin marketplace add https://github.com/DietrichGebert/ponytail.git | Out-Null
}
foreach ($p in 'ponytail@ponytail', 'pyright-lsp@claude-plugins-official', 'lua-lsp@claude-plugins-official') {
    if ($list -notmatch [regex]::Escape($p)) { claude plugin install $p | Out-Null }
}

Step 'WezTerm config (junction ~/.config/wezterm -> dotfiles\wezterm)'
$wez = Join-Path $HOME '.config\wezterm'
$wsrc = Join-Path $Repo 'wezterm'
$item = Get-Item $wez -Force -ErrorAction SilentlyContinue
if (-not ($item -and $item.LinkType -eq 'Junction' -and $item.Target -contains $wsrc)) {
    if ($item) { Rename-Item $wez "wezterm.bak-$stamp" }
    New-Item -ItemType Directory -Force (Split-Path $wez) | Out-Null
    New-Item -ItemType Junction -Path $wez -Target $wsrc | Out-Null
}
# ~/.wezterm.lua: chỉ chuyển hướng sang dotfiles (WezTerm đang chạy vẫn nhớ đường dẫn này)
$old = Join-Path $HOME '.wezterm.lua'
if (Test-Path $old) { Copy-Item $old "$old.bak-$stamp" }
Copy-Item (Join-Path $wsrc 'redirect.lua') $old

Step 'Projects folder'
New-Item -ItemType Directory -Force (Join-Path $HOME 'projects') | Out-Null

Step 'dotfiles\bin on user PATH (omni, claude-free)'
$bin = Join-Path $Repo 'bin'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($userPath -split ';') -notcontains $bin) {
    [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ";$bin"), 'User'); Refresh-Path
}

if (-not $SkipOmniRoute) {
    Step 'OmniRoute (side projects only; ~1 GB, local 127.0.0.1)'
    & (Join-Path $Repo 'omniroute\omni.ps1') install
}

Write-Host "`nDone. Log in once with 'claude' if this is a new machine. Put projects in ~/projects." -ForegroundColor Green
