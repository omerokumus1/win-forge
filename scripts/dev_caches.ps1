# ==============================================================================
# win-forge - Developer Caches & Build Outputs
# ==============================================================================
# Finds rebuildable developer data the basic cache cleanup leaves: Gradle
# caches, wrappers, daemons and JDK downloads, the Kotlin daemon folder,
# Android build caches, Visual Studio ComponentModelCache, the NuGet HTTP
# cache, and build output folders inside the user's git projects (build,
# .build, .next, dist, .expo, .gradle, .cxx, .turbo, __pycache__, .dart_tool,
# .NET bin/obj, ...). Dependencies (node_modules, Pods, .venv) are NOT touched.
#
# Usage: .\dev_caches.ps1 [-Roots <path[]>]          list with sizes (read-only, default)
#        .\dev_caches.ps1 -Clean [-Roots <path[]>]   remove every listed item (after approval)
#   Project roots default to the same folders as audit_worktrees.ps1.
#
# Safety: a project folder is listed only when it is inside a git work tree,
# not tracked and git-IGNORED (tracked or not-yet-committed source named
# 'build' or 'dist' is never removed; untracked but unignored ones are shown
# UNIGNORED, report only). Projects whose path appears in a running process's
# command line are skipped (RUNNING). Gradle daemons are stopped before Gradle
# caches are removed; if they keep running, Gradle/Kotlin rows are skipped.
# Removal uses 'rd /s /q' (removes junctions and symlinks without following
# them) and only for paths strictly under %USERPROFILE% or a scanned root.
# Each removal is appended to %LOCALAPPDATA%\win-forge\changes.log.
# ==============================================================================
param([switch]$Clean, [string[]]$Roots, [int]$MaxDepth = 7)
$ErrorActionPreference = 'SilentlyContinue'
$env:GIT_OPTIONAL_LOCKS = '0'
$Inv = [Globalization.CultureInfo]::InvariantCulture
$U = $env:USERPROFILE; $LA = $env:LOCALAPPDATA
$IC = [StringComparison]::OrdinalIgnoreCase

function Get-FolderBytes($path) {
    if (-not (Test-Path -LiteralPath $path)) { return 0 }
    $out = robocopy $path "NUL" /L /S /XJ /R:0 /W:0 /NFL /NDL /NJH /NC /NS /NP /BYTES 2>$null
    $line = $out | Select-String '^\s*Bytes\s*:\s*(\d+)' | Select-Object -Last 1
    if ($line) { return [double]$line.Matches[0].Groups[1].Value }
    return 0
}
function Format-Size([double]$b) {
    if ($b -ge 1e9) { return [string]::Format($Inv, '{0:N1} GB', $b / 1e9) }
    if ($b -ge 1e6) { return [string]::Format($Inv, '{0:N1} MB', $b / 1e6) }
    return [string]::Format($Inv, '{0:N0} KB', $b / 1e3)
}
function Short($p) { if ($p.StartsWith($U, $IC)) { return '~' + $p.Substring($U.Length) } return $p }
function Write-ChangeLog($what) {
    $dir = Join-Path $LA 'win-forge'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm', $Inv)
    Add-Content -LiteralPath (Join-Path $dir 'changes.log') -Value ("{0} | {1} | revert: none (rebuilds on next build)" -f $stamp, $what)
}

$script:Total = 0; $script:Count = 0
$Items = New-Object Collections.Generic.List[object]
# Add: print one row and remember the path for -Clean. Group 'gradle' rows are
# skipped on -Clean when Gradle/Kotlin daemons cannot be stopped.
function Add-Row($path, $kind, $group = '') {
    if (-not (Test-Path -LiteralPath $path)) { return }
    $b = Get-FolderBytes $path
    if ($b -le 0) { return }
    $script:Total += $b; $script:Count++
    $Items.Add([PSCustomObject]@{ Path = $path; Group = $group })
    Write-Output ("  {0} | {1} | {2}" -f (Short $path), (Format-Size $b), $kind)
}

# All processes once: command lines show which projects are in use (Windows has
# no cheap per-process working directory) and which daemons are alive.
$procs = @(Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID })
function Get-DaemonProcs { @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'GradleDaemon|KotlinCompileDaemon' }) }

Write-Output ""
Write-Output "=== DEVELOPER CACHES (global, rebuild on next build) ==="
Write-Output "  format: path | size | kind"
foreach ($d in 'caches', 'wrapper\dists', 'daemon', 'native', '.tmp', 'jdks') { Add-Row "$U\.gradle\$d" 'Gradle' 'gradle' }
Add-Row "$U\.kotlin\daemon" 'Kotlin daemon' 'gradle'
Add-Row "$U\.android\build-cache" 'Android build cache'
Add-Row "$U\.android\cache" 'Android cache'
$vsRunning = [bool]($procs | Where-Object { $_.Name -eq 'devenv.exe' } | Select-Object -First 1)
Get-ChildItem -LiteralPath "$LA\Microsoft\VisualStudio" -Directory -Force | ForEach-Object {
    $cm = Join-Path $_.FullName 'ComponentModelCache'
    if (-not (Test-Path -LiteralPath $cm)) { return }
    if ($vsRunning) {
        Write-Output ("  {0} | {1} | Visual Studio cache | RUNNING (skipped: close Visual Studio)" -f (Short $cm), (Format-Size (Get-FolderBytes $cm)))
    } else { Add-Row $cm 'Visual Studio component cache' }
}
Add-Row "$LA\NuGet\v3-cache" 'NuGet HTTP cache'
$globalCount = $script:Count
$daemons = Get-DaemonProcs
if ($daemons.Count -gt 0) { Write-Output ("  note: {0} Gradle/Kotlin daemons running (stopped first on -Clean)" -f $daemons.Count) }

Write-Output ""
Write-Output "=== PROJECT BUILD OUTPUTS (git-ignored, inside git projects) ==="
if (-not $Roots) {
    $Roots = @("$U\.claude\worktrees", "$U\.codex\worktrees", "$U\.cursor\worktrees",
        "$U\source", "$U\Documents", "$U\Projects", "$U\Code",
        "$U\dev", "$U\GitHub", "$U\Repos", "$U\AndroidStudioProjects",
        "C:\dev", "C:\src", "C:\Projects", "D:\dev", "D:\Projects")
}
$scan = @($Roots | ForEach-Object { $_ -replace '^~', $U } | Where-Object { Test-Path -LiteralPath $_ -PathType Container } |
    ForEach-Object { (Resolve-Path -LiteralPath $_).Path.TrimEnd('\') } | Select-Object -Unique)
$hasGit = [bool](Get-Command git -ErrorAction SilentlyContinue)
if ($scan.Count -eq 0) { Write-Output "  no project folders found" }
elseif (-not $hasGit) { Write-Output "  unavailable (git not installed; build folders are only listed inside git projects)" }
else { Write-Output ("  scanned: " + (($scan | ForEach-Object { Short $_ }) -join ' ')) }

$targets = @('build', '.build', '.next', 'dist', '.expo', '.gradle', '.cxx', '.turbo', '.parcel-cache', '.svelte-kit', '.nuxt',
    '.angular', '__pycache__', '.pytest_cache', '.mypy_cache', '.dart_tool', 'bin', 'obj')
$prune = @('node_modules', 'Pods', '.git', '.venv', 'venv', 'AppData', '$Recycle.Bin')
function Test-DotNetParent($dir) {
    [bool](Get-ChildItem -LiteralPath $dir -File -Force | Where-Object { $_.Extension -in '.csproj', '.fsproj', '.vbproj' } | Select-Object -First 1)
}
function Find-BuildDirs($dir, $depth) {
    if ($depth -gt $MaxDepth) { return }
    foreach ($i in (Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($prune -contains $i.Name) { continue }
        if ($targets -contains $i.Name) {
            if (($i.Name -eq 'bin' -or $i.Name -eq 'obj') -and -not (Test-DotNetParent $dir)) { Find-BuildDirs $i.FullName ($depth + 1); continue }
            $i.FullName
            continue
        }
        Find-BuildDirs $i.FullName ($depth + 1)
    }
}

$skipped = 0; $unignored = 0; $runCache = @{}
if ($scan.Count -gt 0 -and $hasGit) {
    $found = @(foreach ($r in $scan) { Find-BuildDirs $r 0 }) | Sort-Object -Unique
    foreach ($d in $found) {
        $parent = Split-Path $d -Parent; $name = Split-Path $d -Leaf
        $top = (git -C $parent rev-parse --show-toplevel 2>$null | Select-Object -First 1)
        if (-not $top) { continue }
        $top = ($top -replace '/', '\').TrimEnd('\')
        $tracked = (git -C $parent ls-files -- $name 2>$null | Select-Object -First 1)
        if ($tracked) { continue }
        git -C $parent check-ignore -q -- $name 2>$null
        if ($LASTEXITCODE -ne 0) {
            $unignored++
            Write-Output ("  {0} | {1} | not git-ignored | UNIGNORED (report only)" -f (Short $d), (Format-Size (Get-FolderBytes $d)))
            continue
        }
        if (-not $runCache.ContainsKey($top)) {
            $hit = $false
            foreach ($p in $procs) {
                foreach ($s in @($p.CommandLine, $p.ExecutablePath)) {
                    if ($s -and $s.IndexOf($top, $IC) -ge 0) { $hit = $true; break }
                }
                if ($hit) { break }
            }
            $runCache[$top] = $hit
        }
        if ($runCache[$top]) {
            $skipped++
            Write-Output ("  {0} | {1} | build output | RUNNING (skipped)" -f (Short $d), (Format-Size (Get-FolderBytes $d)))
            continue
        }
        Add-Row $d 'build output'
    }
}

Write-Output ""
Write-Output ("  total: {0} items, {1} ({2} global caches, {3} project build folders)" -f $script:Count, (Format-Size $script:Total), $globalCount, ($script:Count - $globalCount))
if ($skipped -gt 0) { Write-Output "  skipped: $skipped build folders of projects a running process uses (its command line names the project)" }
if ($unignored -gt 0) { Write-Output "  report only: $unignored folders not git-ignored (may be uncommitted source; the user decides)" }
Write-Output "  not touched: node_modules, Pods, .venv (dependencies), .nuget\packages, emulators, SDKs"

if (-not $Clean) { return }
if ($script:Count -eq 0) { return }
Write-Output ""
Write-Output "=== REMOVING ==="
# Stop Gradle daemons first so their caches are not locked (Windows refuses to
# delete files a running process holds open).
$skipGradle = $false
$daemons = Get-DaemonProcs
if ($daemons.Count -gt 0) {
    if (Get-Command gradle -ErrorAction SilentlyContinue) {
        & gradle --stop 2>$null | Out-Null
        Start-Sleep -Seconds 3
        $daemons = Get-DaemonProcs
    }
    if ($daemons.Count -gt 0) {
        $skipGradle = $true
        Write-Output ("  Gradle/Kotlin daemons still running (pids {0}): run 'gradlew --stop' in a project or close Android Studio, then re-run; Gradle and Kotlin caches skipped" -f (($daemons | ForEach-Object { $_.ProcessId }) -join ', '))
    } else { Write-Output "  stopped Gradle daemons (gradle --stop)" }
}
$allowed = @($U.TrimEnd('\')) + $scan
$freed = 0
foreach ($it in $Items) {
    $p = $it.Path
    if ($skipGradle -and $it.Group -eq 'gradle') { continue }
    $inside = $false
    foreach ($a in $allowed) { if ($a -and $p.StartsWith($a + '\', $IC)) { $inside = $true; break } }
    if (-not $inside) { Write-Output "  skipped (outside the user profile and scanned roots): $p"; continue }
    $before = Get-FolderBytes $p
    # The path goes through an environment variable so cmd always sees it quoted
    # (PowerShell 5.1 would pass 'R&D' or 'a=b' unquoted and cmd would split it).
    $env:WF_RD = $p
    & cmd.exe /d /c rd /s /q '"%WF_RD%"' 2>$null | Out-Null
    Remove-Item Env:\WF_RD
    if (-not (Test-Path -LiteralPath $p)) {
        $freed += $before
        Write-ChangeLog ("removed {0} ({1})" -f (Short $p), (Format-Size $before))
    } else {
        $after = Get-FolderBytes $p
        $gone = [math]::Max(0, $before - $after); $freed += $gone
        Write-Output ("  partly removed (files in use): {0}, {1} left" -f (Short $p), (Format-Size $after))
        if ($gone -gt 0) { Write-ChangeLog ("partly removed {0} ({1})" -f (Short $p), (Format-Size $gone)) }
    }
}
Write-Output ("  freed: " + (Format-Size $freed))
Write-Output ("  log: " + (Short (Join-Path $LA 'win-forge\changes.log')))
