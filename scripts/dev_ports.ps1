# ==============================================================================
# win-forge - Background Development Servers & Ports
# ==============================================================================
# Lists processes listening on TCP ports that are development servers or
# databases (node, bun, deno, python, ruby, java, php, go, dotnet, redis,
# postgres, mysql, mongo ...) with their project folder and age. Windows
# services, apps, IDE helpers and AI agent servers are listed apart; only DEV
# rows are ever stopped.
#
# Usage: .\dev_ports.ps1                      list only (read-only, default)
#        .\dev_ports.ps1 -Stop -All           stop every DEV row
#        .\dev_ports.ps1 -Stop -Id 1234,5678  stop only these DEV pids
#   The agent shows the list (port, what it is, project) and asks the user
#   first; '-Stop' alone stops nothing (exit code 2).
#
# Stopping: a DEV row run by a Windows service (SERVICE(<name>)) is stopped with
# Stop-Service (needs an elevated shell; otherwise the exact command is
# printed). Other rows get 'taskkill /PID <pid>' WITHOUT /F, a close request;
# console servers usually refuse it and are reported 'still running: stop it in
# its terminal'. Never Stop-Process, never /F. Every stop is appended to
# %LOCALAPPDATA%\win-forge\changes.log with a revert hint.
# ==============================================================================
param([switch]$Stop, [switch]$All, [int[]]$Id)
$ErrorActionPreference = 'SilentlyContinue'
if ($Stop -and -not $All -and -not $Id) {
    Write-Output "-Stop needs -All or the ids the user chose (-Id <pid>,...); nothing stopped"
    exit 2
}
$Inv = [Globalization.CultureInfo]::InvariantCulture
$U = $env:USERPROFILE; $LA = $env:LOCALAPPDATA
$IC = [StringComparison]::OrdinalIgnoreCase

function Short($p) { if ($p -and $p.StartsWith($U, $IC)) { return '~' + $p.Substring($U.Length) } return $p }
function Write-ChangeLog($what, $revert) {
    $dir = Join-Path $LA 'win-forge'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm', $Inv)
    Add-Content -LiteralPath (Join-Path $dir 'changes.log') -Value ("{0} | {1} | revert: {2}" -f $stamp, $what, $revert)
}
function Format-Age($start) {
    if (-not $start) { return 'n/a' }
    $t = (Get-Date) - $start
    if ($t.TotalDays -ge 1) { return [string]::Format($Inv, '{0}d {1:00}h', [math]::Floor($t.TotalDays), $t.Hours) }
    if ($t.TotalHours -ge 1) { return [string]::Format($Inv, '{0}h {1:00}m', [math]::Floor($t.TotalHours), $t.Minutes) }
    return [string]::Format($Inv, '{0}m', [math]::Floor($t.TotalMinutes))
}

$DevRe = '^(node|nodejs|bun|deno|python[0-9.]*|pythonw|ruby|rubyw|java|javaw|php|php-cgi|go|dotnet|redis-server|postgres|mysqld|mariadbd|mongod|memcached|nginx|caddy|httpd|erl|werl|beam\.smp|uvicorn|gunicorn|valkey-server)$'
$RunnerRe = '^(node|nodejs|npm|npx|pnpm|yarn|bun|deno)$'
$AgentRe = '^(claude|codex|opencode|opencode-cli|kilo|gemini|aider|goose|cline|amp|cursor-agent|devin|copilot|qwen|crush|droid)$'
# Agents installed with npm or pip run as node/python: recognise them by command line.
$AgentCmdRe = '[\\/](@anthropic-ai[\\/]claude-code|@openai[\\/]codex|opencode-ai|@google[\\/]gemini-cli|@kilocode|aider|goose|@github[\\/]copilot)'
$ShellRe = '^(cmd|powershell|pwsh|windowsterminal|bash|sh|wsl|conhost|openconsole|explorer)$'
$ToolPathRe = '\\WindowsApps\\(?!PythonSoftwareFoundation\.)|\\\.vscode\\extensions\\|\\\.cursor\\extensions\\|\\\.windsurf\\extensions\\|\\\.vscode-server\\'
$AppPathRe = '\\Program Files( \(x86\))?\\|\\AppData\\Local\\Programs\\'

# Short, plain description of what a dev process is, from its own and its parent's command line.
function Get-Description($name, $text) {
    $c = ' ' + ($text -replace '\\', '/') + ' '
    if ($c -match 'next-server|next[/ ]dist[/ ]bin[/ ]next|[/ ]next(\.cmd)? dev') { return 'Next.js dev server' }
    if ($c -match '[/ ]vite[/ .]') { return 'Vite dev server' }
    if ($c -match 'react-native.*start|metro') { return 'React Native Metro bundler' }
    if ($c -match 'expo.*start|[/ ]expo ') { return 'Expo dev server' }
    if ($c -match 'nest start|@nestjs') { return 'NestJS API (watch mode)' }
    if ($c -match '[ /"]dist/main(\.js)?[ "]') { return 'Node API (built app)' }
    if ($c -match 'webpack') { return 'Webpack dev server' }
    if ($c -match 'storybook') { return 'Storybook' }
    if ($c -match 'http\.server') { return 'Python static file server' }
    if ($c -match 'manage\.py.*runserver') { return 'Django dev server' }
    if ($c -match 'uvicorn|gunicorn|flask|waitress') { return 'Python web server' }
    if ($c -match 'rails|puma') { return 'Rails server' }
    if ($c -match 'redis-server|valkey-server') { return 'Redis (cache / queue database)' }
    if ($c -match 'postgres') { return 'PostgreSQL database' }
    if ($c -match 'mysqld|mariadbd') { return 'MySQL / MariaDB database' }
    if ($c -match 'mongod') { return 'MongoDB database' }
    if ($c -match 'memcached') { return 'Memcached' }
    if ($c -match 'GradleDaemon|gradle') { return 'Gradle daemon' }
    switch -regex ($name) {
        '^(node|nodejs|bun|deno)$' { return 'Node.js server' }
        '^python' { return 'Python server' }
        '^ruby' { return 'Ruby server' }
        '^java' { return 'Java server' }
        '^php' { return 'PHP server' }
        '^dotnet$' { return '.NET server' }
    }
    return "$name server"
}

function BaseName($p) { if (-not $p.Name) { return '' } return ($p.Name -replace '\.exe$', '').ToLowerInvariant() }

Write-Output ""
Write-Output "=== DEVELOPMENT SERVERS & PORTS (listening TCP) ==="

$procById = @{}
foreach ($p in (Get-CimInstance Win32_Process)) { $procById[[int]$p.ProcessId] = $p }
if ($procById.Count -eq 0) { Write-Output "  unavailable (Win32_Process could not be read)"; return }

# pid -> ports. Get-NetTCPConnection (Windows 8+), else netstat.
$ports = @{}
$conns = @(Get-NetTCPConnection -State Listen)
if ($conns.Count -gt 0) {
    foreach ($c in $conns) {
        $k = [int]$c.OwningProcess
        if (-not $ports.ContainsKey($k)) { $ports[$k] = New-Object Collections.Generic.List[int] }
        if (-not $ports[$k].Contains([int]$c.LocalPort)) { $ports[$k].Add([int]$c.LocalPort) }
    }
} else {
    foreach ($l in (@(netstat -ano -p TCP 2>$null) + @(netstat -ano -p TCPv6 2>$null))) {
        if ($l -match '^\s*TCP\s+\S+:(\d+)\s+\S+\s+LISTENING\s+(\d+)\s*$') {
            $k = [int]$Matches[2]; $port = [int]$Matches[1]
            if (-not $ports.ContainsKey($k)) { $ports[$k] = New-Object Collections.Generic.List[int] }
            if (-not $ports[$k].Contains($port)) { $ports[$k].Add($port) }
        }
    }
}

# Parent lookup guarded against pid reuse (a parent cannot be younger than its child).
function Get-ParentProc($p) {
    if (-not $p) { return $null }
    $pp = $procById[[int]$p.ParentProcessId]
    if (-not $pp -or $pp.ProcessId -eq $p.ProcessId) { return $null }
    if ($pp.CreationDate -and $p.CreationDate -and $pp.CreationDate -gt $p.CreationDate) { return $null }
    return $pp
}

# Never stop the agent running this script or anything above it.
$selfChain = @{}
$q = $procById[[int]$PID]; $n = 0
while ($q -and $n -lt 64) { $selfChain[[int]$q.ProcessId] = $true; $q = Get-ParentProc $q; $n++ }
$selfChain[[int]$PID] = $true

# Windows services by pid.
$svcByPid = @{}
foreach ($s in (Get-CimInstance Win32_Service | Where-Object { $_.ProcessId -gt 0 })) {
    $k = [int]$s.ProcessId
    if ($svcByPid.ContainsKey($k)) { $svcByPid[$k] = $svcByPid[$k] + ',' + $s.Name } else { $svcByPid[$k] = $s.Name }
}

# Project folder from the command line: the first absolute path argument (a
# folder, or the folder of a script file), cut at \node_modules\; else the exe folder.
function Get-ProjectDir($p) {
    $cl = [string]$p.CommandLine
    $toks = @([regex]::Matches($cl, '"([^"]*)"|(\S+)') | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
    for ($i = 1; $i -lt $toks.Count; $i++) {
        $t = $toks[$i]
        if ($t -notmatch '^[A-Za-z]:\\') { continue }
        $dir = $null
        if (Test-Path -LiteralPath $t -PathType Container) { $dir = $t }
        elseif (Test-Path -LiteralPath $t -PathType Leaf) { $dir = Split-Path $t -Parent }
        if (-not $dir) { continue }
        $nm = $dir.IndexOf('\node_modules\', $IC)
        if ($nm -lt 0 -and $dir.EndsWith('\node_modules', $IC)) { $nm = $dir.Length - 13 }
        if ($nm -gt 0) { $dir = $dir.Substring(0, $nm) }
        return $dir.TrimEnd('\')
    }
    if ($p.ExecutablePath) { return (Split-Path $p.ExecutablePath -Parent) }
    return 'n/a'
}

$devRows = New-Object Collections.Generic.List[object]
$tools = New-Object Collections.Generic.List[string]
Write-Output "  format: pid | port(s) | what it is | project folder | running for | flags"
foreach ($k in ($ports.Keys | Sort-Object)) {
    $p = $procById[[int]$k]
    $portList = ($ports[$k] | Sort-Object) -join ','
    $name = if ($p) { BaseName $p } elseif ($k -eq 4) { 'system' } else { "pid$k" }
    $full = if ($p) { [string]$p.ExecutablePath + ' ' + [string]$p.CommandLine } else { '' }
    $kind = 'TOOL'
    $isGoRun = $p -and $p.ExecutablePath -match '\\go-build\d*\\'
    if ($p -and ($name -match $DevRe -or $isGoRun) -and $full -notmatch $ToolPathRe) { $kind = 'DEV' }
    if ($kind -eq 'DEV' -and $selfChain.ContainsKey([int]$k)) { $kind = 'TOOL' }
    # A service process, or a runtime a service started (pg_ctl -> postgres), is a SERVICE row.
    $svc = ''
    if ($kind -eq 'DEV') {
        $pp = Get-ParentProc $p
        if ($svcByPid.ContainsKey([int]$k)) { $svc = ($svcByPid[[int]$k] -split ',')[0] }
        # Shared Windows hosts (svchost: Task Scheduler, ...) never count as the owning
        # service; ExecutablePath is empty for SYSTEM processes without elevation, so
        # check the name and that the parent hosts exactly one service.
        elseif ($pp -and $pp.Name -ne 'svchost.exe' -and $svcByPid.ContainsKey([int]$pp.ProcessId) -and
            ([string]$svcByPid[[int]$pp.ProcessId]) -notmatch ',') { $svc = ($svcByPid[[int]$pp.ProcessId] -split ',')[0] }
        # An agent, or an app (IDE, desktop app) that started a runtime directly, owns it.
        # Shells, dev runtimes and package runners (nodemon, uvicorn --reload) do not count.
        if ($pp -and -not $svc) {
            $pn = BaseName $pp
            if ($pn -match $AgentRe -or [string]$pp.CommandLine -match $AgentCmdRe) { $kind = 'TOOL' }
            elseif ([string]$pp.ExecutablePath -match $AppPathRe -and $pn -notmatch $ShellRe -and $pn -notmatch $DevRe -and $pn -notmatch $RunnerRe) { $kind = 'TOOL' }
        }
    }
    if ($kind -ne 'DEV') { $tools.Add("${name}:$portList"); continue }
    $flags = ''
    if ($svc) { $flags = "SERVICE($svc)" }
    $proj = Get-ProjectDir $p
    $fromArgs = -not ($p.ExecutablePath -and $proj -eq (Split-Path $p.ExecutablePath -Parent))
    $devRows.Add([PSCustomObject]@{ ProcId = [int]$k; Name = $name; Proj = $proj; FromArgs = $fromArgs; Service = $svc })
    $ppText = ''; $ppd = Get-ParentProc $p; if ($ppd) { $ppText = [string]$ppd.CommandLine }
    $what = Get-Description $name ($full + ' ' + $ppText)
    $line = ("  {0} | {1} | {2} | {3} | {4} | DEV {5}" -f $k, $portList, $what, (Short $proj), (Format-Age $p.CreationDate), $flags).TrimEnd()
    Write-Output $line
}
if ($devRows.Count -eq 0) { Write-Output "  no development servers listening" }
$toolText = if ($tools.Count -gt 0) { $tools -join ', ' } else { 'none' }
Write-Output "  services, apps, IDE helpers and agent servers (never stopped): $toolText"
Write-Output ("  total: {0} development servers" -f $devRows.Count)

if (-not $Stop) { return }
Write-Output ""
Write-Output "=== STOPPING DEVELOPMENT SERVERS ==="
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($Id) {
    foreach ($want in $Id) {
        if (-not ($devRows | Where-Object { $_.ProcId -eq $want })) { Write-Output "  skipped pid ${want}: not a DEV row (never stopped)" }
    }
}
foreach ($row in $devRows) {
    $target = $row.ProcId
    if ($Id -and ($Id -notcontains $target)) { continue }
    if ($row.Service) {
        if (-not $isAdmin) {
            Write-Output ("  service {0} (pid {1}) needs an elevated terminal (Win + X > Terminal (Admin)): Stop-Service -Name '{0}'" -f $row.Service, $target)
            continue
        }
        Stop-Service -Name $row.Service
        if ((Get-Service -Name $row.Service).Status -eq 'Stopped') {
            Write-Output ("  stopped service {0} (pid {1}); its startup type is unchanged" -f $row.Service, $target)
            Write-ChangeLog ("Stop-Service {0}" -f $row.Service) ("Start-Service -Name '{0}'" -f $row.Service)
        } else { Write-Output ("  FAILED to stop service {0}" -f $row.Service) }
        continue
    }
    if ($selfChain.ContainsKey($target)) { Write-Output "  skipped pid ${target}: part of the agent running this script"; continue }
    # Also close the runner (npm / pnpm / yarn / node) that started it, when its
    # command line names the same project. One cmd.exe wrapper may sit between.
    $stopIds = @($target)
    $pp = Get-ParentProc $procById[$target]
    if ($pp -and (BaseName $pp) -eq 'cmd') { $pp = Get-ParentProc $pp }
    if ($pp -and (BaseName $pp) -match $RunnerRe -and -not $selfChain.ContainsKey([int]$pp.ProcessId) -and
        $row.FromArgs -and $row.Proj -ne 'n/a' -and ([string]$pp.CommandLine).IndexOf($row.Proj, $IC) -ge 0) { $stopIds += [int]$pp.ProcessId }
    $tkArgs = @(); foreach ($x in $stopIds) { $tkArgs += '/PID'; $tkArgs += [string]$x }
    & taskkill.exe @tkArgs 2>$null | Out-Null
    $gone = $false
    for ($i = 0; $i -lt 10; $i++) {
        if (-not (Get-Process -Id $target -ErrorAction SilentlyContinue)) { $gone = $true; break }
        Start-Sleep -Seconds 1
    }
    if ($gone) {
        Write-Output ("  stopped {0} (pid {1}) in {2}" -f $row.Name, $target, (Short $row.Proj))
        Write-ChangeLog ("stopped dev server {0} pid {1} in {2}" -f $row.Name, $target, (Short $row.Proj)) "start it again from its project (e.g. npm run dev)"
    } else {
        Write-Output ("  still running: {0} (pid {1}) in {2}: stop it in its terminal (Ctrl+C)" -f $row.Name, $target, (Short $row.Proj))
    }
}
