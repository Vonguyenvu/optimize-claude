# Auto-manage local code indexes for Claude Code (zero LLM tokens).
#   graphify  : AST code graph -> graphify-out/   (projects with real code: py/js/ts/go/...)
#   sqlmap    : table<->script map -> .sqlmap/SQLMAP.md (projects with .sql files; graphify can't parse SQL)
#   -Event start : SessionStart hook -> build if missing, else incremental update
#   -Event stop  : Stop hook         -> incremental update if an index exists (debounced 3 min)
#   -Worker      : internal, does the actual work in a hidden background process
param([string]$Event = 'start', [switch]$Worker, [string]$Dir)

$ErrorActionPreference = 'SilentlyContinue'
$sqlmap = Join-Path $env:USERPROFILE '.claude\tools\sqlmap.py'
$state = Join-Path $env:TEMP 'claude-index-auto'
New-Item -ItemType Directory -Force $state | Out-Null
function Get-Key($p) { [BitConverter]::ToString([Security.Cryptography.MD5]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($p.ToLower()))).Replace('-', '') }

function Add-GitExclude($root, $pattern) {
    $excl = Join-Path $root '.git\info\exclude'
    if ((Test-Path (Join-Path $root '.git')) -and -not (Select-String -Path $excl -SimpleMatch $pattern -Quiet)) {
        New-Item -ItemType Directory -Force (Split-Path $excl) | Out-Null
        Add-Content $excl "`n$pattern"
    }
}

if ($Worker) {
    $key = Get-Key $Dir
    $lock = Join-Path $state "$key.lock"
    if ((Test-Path $lock) -and ((Get-Date) - (Get-Item $lock).LastWriteTime).TotalMinutes -lt 15) { exit 0 }
    Set-Content $lock $PID
    $log = Join-Path $state "$key.log"
    "[$(Get-Date -f s)] $Event $Dir" | Out-File $log -Encoding utf8
    try {
        $det = (& python -I $sqlmap --detect $Dir) -join ' '
        $hasSql = $det -match 'sql=1'
        $hasCode = $det -match 'code=1'
        "detect: $det" | Out-File $log -Append -Encoding utf8

        if ($hasSql) {
            & python -I $sqlmap $Dir *>> $log
            Add-GitExclude $Dir '.sqlmap/'
        }

        $out = Join-Path $Dir 'graphify-out'
        if ($hasCode -and (Get-Command graphify)) {
            $ign = Join-Path $Dir '.graphifyignore'
            if ($hasSql -and -not (Test-Path $ign)) {
                # graphify AST fails on every .sql file and retries them forever -> skip them
                Set-Content $ign "*.sql`n" -Encoding utf8
                Add-GitExclude $Dir '.graphifyignore'
            }
            if (Test-Path (Join-Path $out 'graph.json')) {
                & graphify update $Dir *>> $log
            } elseif ($Event -eq 'start') {
                & graphify extract $Dir --code-only *>> $log
                & graphify cluster-only $Dir --no-label *>> $log
            }
            Add-GitExclude $Dir 'graphify-out/'
        }

        # GDScript (Godot): graphify has no parser for it -> gdmap symbol index
        $gdmap = Join-Path $env:USERPROFILE '.claude\tools\gdmap.py'
        if ((Test-Path $gdmap) -and (Get-ChildItem -Path $Dir -Recurse -Depth 3 -File -Filter *.gd -Name | Select-Object -First 1)) {
            & python -I $gdmap $Dir *>> $log
            Add-GitExclude $Dir '.gdmap/'
        }
    } finally { Remove-Item $lock -Force }
    exit 0
}

# --- hook entry: decide quickly, then hand off to a background worker ---
try { $cwd = ([Console]::In.ReadToEnd() | ConvertFrom-Json).cwd } catch { $cwd = $null }
if (-not $cwd) { $cwd = (Get-Location).Path }
$cwd = $cwd.TrimEnd('\')

# never index home, drive roots or system/app/download folders
$blocked = @($env:USERPROFILE, $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:APPDATA, $env:LOCALAPPDATA, "$env:USERPROFILE\Desktop", "$env:USERPROFILE\Downloads", "$env:USERPROFILE\Documents")
if ($cwd -match '^[A-Za-z]:$' -or $blocked -contains $cwd) { exit 0 }
foreach ($b in @($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:APPDATA, $env:LOCALAPPDATA, "$env:USERPROFILE\Downloads")) {
    if ($b -and $cwd.StartsWith($b, [StringComparison]::OrdinalIgnoreCase)) { exit 0 }
}

$hasIndex = (Test-Path (Join-Path $cwd 'graphify-out\graph.json')) -or (Test-Path (Join-Path $cwd '.sqlmap\SQLMAP.md')) -or (Test-Path (Join-Path $cwd '.gdmap\GDMAP.md'))
if ($Event -eq 'stop') {
    if (-not $hasIndex) { exit 0 }
    $key = Get-Key $cwd
    $stamp = Join-Path $state "$key.log"
    if ((Test-Path $stamp) -and ((Get-Date) - (Get-Item $stamp).LastWriteTime).TotalMinutes -lt 3) { exit 0 }
} elseif (-not $hasIndex) {
    # only index real projects (build markers, or .sql files near the top)
    $markers = '.git','project.godot','package.json','pyproject.toml','requirements.txt','setup.py','go.mod','Cargo.toml','pom.xml','build.gradle','build.gradle.kts','composer.json','Gemfile','CMakeLists.txt','Makefile','deno.json','pubspec.yaml'
    $isProject = ($markers | Where-Object { Test-Path (Join-Path $cwd $_) }) -or
        (Get-ChildItem -Path "$cwd\*" -File -Include *.sln,*.csproj -Name | Select-Object -First 1) -or
        (Get-ChildItem -Path $cwd -Recurse -Depth 2 -File -Filter *.sql -Name | Select-Object -First 1)
    if (-not $isProject) { exit 0 }
}

Start-Process powershell -WindowStyle Hidden -ArgumentList @(
    '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`"",'-Worker','-Event',$Event,'-Dir',"`"$cwd`""
) | Out-Null
exit 0
