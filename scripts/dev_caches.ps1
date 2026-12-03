# ==============================================================================
# win-forge - Developer Caches, Build Outputs & Project Dependencies
# ==============================================================================
# Finds rebuildable developer data the basic cache cleanup leaves, in three groups:
#   1. Global caches: Gradle caches, wrappers, daemons and JDK downloads, the
#      Kotlin daemon folder, Android build caches, Visual Studio
#      ComponentModelCache, the NuGet HTTP cache, and the cache folders of OLD
#      Android Studio / JetBrains IDE versions in %LOCALAPPDATA% (the newest
#      version of each IDE is kept; settings in %APPDATA% are never touched).
#   2. Project build outputs: build, .build, .next, dist, .expo, .gradle, .cxx,
#      .turbo, .parcel-cache, .svelte-kit, .nuxt, .angular, __pycache__,
#      .pytest_cache, .mypy_cache, .dart_tool, .NET bin/obj.
#   3. Project dependencies: node_modules, Pods (re-download with npm/yarn/pnpm
#      install or pod install; this costs network time).
#
# Usage: .\dev_caches.ps1 [-Roots <path[]>]        list all three groups (read-only)
#        .\dev_caches.ps1 -Clean                   remove groups 1 and 2
#        .\dev_caches.ps1 -CleanDeps               remove group 3
#        .\dev_caches.ps1 -Clean -CleanDeps        remove all three
#   Project roots default to the usual project folders plus every profile
#   folder that holds a project (lib_roots.ps1), shown on the 'scanned:' line.
#
# Safety: a project folder is listed only when it is inside a git work tree,
# not tracked and git-IGNORED (tracked or not-yet-committed source named
# 'build' or 'dist' is never removed; untracked but unignored ones are shown
# UNIGNORED, report only). Projects whose path appears in a running process's
# command line are skipped (RUNNING). Gradle daemons are stopped before Gradle
# caches are removed; if they keep running, Gradle/Kotlin rows are skipped.
# Removal uses 'rd /s /q' (removes junctions and symlinks without following
# them), retried once after 1 s, and only for paths strictly under
# %USERPROFILE% or a scanned root. Each removal is appended to
# %LOCALAPPDATA%\win-forge\changes.log.
# ==============================================================================
param([switch]$Clean, [switch]$CleanDeps, [string[]]$Roots, [int]$MaxDepth = 7)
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
function Write-ChangeLog($what, $revert) {
    $dir = Join-Path $LA 'win-forge'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm', $Inv)
    Add-Content -LiteralPath (Join-Path $dir 'changes.log') -Value ("{0} | {1} | revert: {2}" -f $stamp, $what, $revert)
}

$Bytes = @{ cache = 0; build = 0; dep = 0 }; $Counts = @{ cache = 0; build = 0; dep = 0 }
$Items = New-Object Collections.Generic.List[object]
# Add-Row: print one row and remember the path for -Clean / -CleanDeps. Rows with
# Sub 'gradle' are skipped on -Clean when Gradle/Kotlin daemons cannot be stopped.
function Add-Row($group, $path, $kind, $sub = '') {
    if (-not (Test-Path -LiteralPath $path)) { return }
    $b = Get-FolderBytes $path
    if ($b -le 0) { return }
    $Bytes[$group] += $b; $Counts[$group]++
    $Items.Add([PSCustomObject]@{ Group = $group; Path = $path; Sub = $sub })
    Write-Output ("  {0} | {1} | {2}" -f (Short $path), (Format-Size $b), $kind)
}
function Test-InUse($text) {
    foreach ($p in $procs) {
        foreach ($s in @($p.CommandLine, $p.ExecutablePath)) { if ($s -and $s.IndexOf($text, $IC) -ge 0) { return $true } }
    }
    return $false
}

# All processes once: command lines show which projects are in use (Windows has
# no cheap per-process working directory) and which daemons are alive.
$procs = @(Get-CimInstance Win32_Process | Where-Object { $_.ProcessId -ne $PID })
function Get-DaemonProcs { @(Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -match 'GradleDaemon|KotlinCompileDaemon' }) }

Write-Output ""
Write-Output "=== 1. DEVELOPER CACHES (global, rebuild on next build) ==="
Write-Output "  format: path | size | kind"
foreach ($d in 'caches', 'wrapper\dists', 'daemon', 'native', '.tmp', 'jdks') { Add-Row cache "$U\.gradle\$d" 'Gradle' 'gradle' }
Add-Row cache "$U\.kotlin\daemon" 'Kotlin daemon' 'gradle'
Add-Row cache "$U\.android\build-cache" 'Android build cache'
Add-Row cache "$U\.android\cache" 'Android cache'
$vsRunning = [bool]($procs | Where-Object { $_.Name -eq 'devenv.exe' } | Select-Object -First 1)
Get-ChildItem -LiteralPath "$LA\Microsoft\VisualStudio" -Directory -Force | ForEach-Object {
    $cm = Join-Path $_.FullName 'ComponentModelCache'
    if (-not (Test-Path -LiteralPath $cm)) { return }
    if ($vsRunning) {
        Write-Output ("  {0} | {1} | Visual Studio cache | RUNNING (skipped: close Visual Studio)" -f (Short $cm), (Format-Size (Get-FolderBytes $cm)))
    } else { Add-Row cache $cm 'Visual Studio component cache' }
}
Add-Row cache "$LA\NuGet\v3-cache" 'NuGet HTTP cache'
# Old IDE versions: %LOCALAPPDATA%\Google\AndroidStudio2024.1, %LOCALAPPDATA%\JetBrains\IntelliJIdea2024.3, ...
# hold only caches, indexes and logs (settings and plugins live in %APPDATA%).
function ConvertTo-Version($v) { try { return [version]$v } catch { return [version]'0.0' } }
foreach ($base in "$LA\Google", "$LA\JetBrains") {
    $vers = @(Get-ChildItem -LiteralPath $base -Directory -Force | Where-Object {
        -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and $_.Name -match '^[A-Za-z]+\d{4}\.\d+(\.\d+)?$' })
    foreach ($grp in ($vers | Group-Object { $_.Name -replace '\d.*$', '' })) {
        $prod = $grp.Name
        $newest = ($grp.Group | Sort-Object { ConvertTo-Version ($_.Name.Substring($prod.Length)) } | Select-Object -Last 1).Name
        foreach ($v in $grp.Group) {
            if ($v.Name -eq $newest) { continue }
            if (Test-InUse $v.FullName) {
                Write-Output ("  {0} | {1} | old {2} version cache | RUNNING (skipped)" -f (Short $v.FullName), (Format-Size (Get-FolderBytes $v.FullName)), $prod)
                continue
            }
            Add-Row cache $v.FullName ("old {0} version cache (newest kept: {1})" -f $prod, $newest)
        }
    }
}
$daemons = Get-DaemonProcs
if ($daemons.Count -gt 0) { Write-Output ("  note: {0} Gradle/Kotlin daemons running (stopped first on -Clean)" -f $daemons.Count) }

if ($Roots) {
    $scan = @($Roots | ForEach-Object { $_ -replace '^~', $U } | Where-Object { Test-Path -LiteralPath $_ -PathType Container } |
        ForEach-Object { (Resolve-Path -LiteralPath $_).Path.TrimEnd('\') } | Select-Object -Unique)
    $scanText = ($scan | ForEach-Object { Short $_ }) -join ' '
} else {
    # The usual project folders plus every profile folder that holds a project.
    . (Join-Path $PSScriptRoot 'lib_roots.ps1')
    $forgeRoots = @(Get-ForgeRoots)
    $scan = @($forgeRoots | ForEach-Object { $_.Path })
    $scanText = Format-ForgeRoots $forgeRoots 'Short'
}
$hasGit = [bool](Get-Command git -ErrorAction SilentlyContinue)

$targets = @('build', '.build', '.next', 'dist', '.expo', '.gradle', '.cxx', '.turbo', '.parcel-cache', '.svelte-kit', '.nuxt',
    '.angular', '__pycache__', '.pytest_cache', '.mypy_cache', '.dart_tool', 'bin', 'obj', 'node_modules', 'Pods')
$prune = @('.git', '.venv', 'venv', 'AppData', '$Recycle.Bin')
function Test-DotNetParent($dir) {
    [bool](Get-ChildItem -LiteralPath $dir -File -Force | Where-Object { $_.Extension -in '.csproj', '.fsproj', '.vbproj' } | Select-Object -First 1)
}
function Find-ProjectDirs($dir, $depth) {
    if ($depth -gt $MaxDepth) { return }
    foreach ($i in (Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($prune -contains $i.Name) { continue }
        if ($targets -contains $i.Name) {
            if (($i.Name -eq 'bin' -or $i.Name -eq 'obj') -and -not (Test-DotNetParent $dir)) { Find-ProjectDirs $i.FullName ($depth + 1); continue }
            $i.FullName
            continue
        }
        Find-ProjectDirs $i.FullName ($depth + 1)
    }
}

# Classify each folder: OK rows are offered, UNIGNORED / RUNNING rows are report only.
$rows = New-Object Collections.Generic.List[object]
$skipped = 0; $unignored = 0; $runCache = @{}
if ($scan.Count -gt 0 -and $hasGit) {
    $found = @(foreach ($r in $scan) { Find-ProjectDirs $r 0 }) | Sort-Object -Unique
    foreach ($d in $found) {
        $parent = Split-Path $d -Parent; $name = Split-Path $d -Leaf
        $grp = if ($name -eq 'node_modules' -or $name -eq 'Pods') { 'dep' } else { 'build' }
        $top = (git -C $parent rev-parse --show-toplevel 2>$null | Select-Object -First 1)
        if (-not $top) { continue }
        $top = ($top -replace '/', '\').TrimEnd('\')
        $tracked = (git -C $parent ls-files -- $name 2>$null | Select-Object -First 1)
        if ($tracked) { continue }
        git -C $parent check-ignore -q -- $name 2>$null
        if ($LASTEXITCODE -ne 0) { $unignored++; $rows.Add([PSCustomObject]@{ Group = $grp; Path = $d; State = 'UNIGNORED' }); continue }
        if (-not $runCache.ContainsKey($top)) { $runCache[$top] = Test-InUse $top }
        if ($runCache[$top]) { $skipped++; $rows.Add([PSCustomObject]@{ Group = $grp; Path = $d; State = 'RUNNING' }); continue }
        $rows.Add([PSCustomObject]@{ Group = $grp; Path = $d; State = 'OK' })
    }
}
function Write-ProjectGroup($group, $kind) {
    if ($scan.Count -eq 0) { Write-Output "  no project folders found"; return }
    if (-not $hasGit) { Write-Output "  unavailable (git not installed; project folders are only listed inside git projects)"; return }
    $any = $false
    foreach ($r in $rows) {
        if ($r.Group -ne $group) { continue }
        $any = $true
        $k = if ($group -eq 'dep') { if ((Split-Path $r.Path -Leaf) -eq 'Pods') { 'dependencies (pod install)' } else { 'dependencies (npm/yarn/pnpm install)' } } else { $kind }
        switch ($r.State) {
            'OK' { Add-Row $group $r.Path $k }
            'UNIGNORED' { Write-Output ("  {0} | {1} | not git-ignored | UNIGNORED (report only)" -f (Short $r.Path), (Format-Size (Get-FolderBytes $r.Path))) }
            'RUNNING' { Write-Output ("  {0} | {1} | {2} | RUNNING (skipped)" -f (Short $r.Path), (Format-Size (Get-FolderBytes $r.Path)), $k) }
        }
    }
    if (-not $any) { Write-Output "  none" }
}

Write-Output ""
Write-Output "=== 2. PROJECT BUILD OUTPUTS (git-ignored, rebuild on next build) ==="
if ($scan.Count -gt 0 -and $hasGit) { Write-Output ("  scanned: " + $scanText) }
Write-ProjectGroup 'build' 'build output'
Write-Output ""
Write-Output "=== 3. PROJECT DEPENDENCIES (git-ignored, re-download: npm/yarn/pnpm install, pod install) ==="
Write-ProjectGroup 'dep' 'dependencies'

Write-Output ""
Write-Output ("  total caches: {0} items, {1}" -f $Counts.cache, (Format-Size $Bytes.cache))
Write-Output ("  total build outputs: {0} folders, {1}" -f $Counts.build, (Format-Size $Bytes.build))
Write-Output ("  total dependencies: {0} folders, {1}" -f $Counts.dep, (Format-Size $Bytes.dep))
if ($skipped -gt 0) { Write-Output "  skipped: $skipped folders of projects a running process uses (its command line names the project)" }
if ($unignored -gt 0) { Write-Output "  report only: $unignored folders not git-ignored (may be uncommitted source; the user decides)" }
Write-Output "  not touched: .venv/venv, .nuget\packages, IDE settings (%APPDATA%), emulators, SDKs"

$allowed = @($U.TrimEnd('\')) + $scan
function Remove-Listed($groups, $revert, $skipGradle) {
    $freed = 0
    foreach ($it in $Items) {
        if ($groups -notcontains $it.Group) { continue }
        if ($skipGradle -and $it.Sub -eq 'gradle') { continue }
        $p = $it.Path
        $inside = $false
        foreach ($a in $allowed) { if ($a -and $p.StartsWith($a + '\', $IC)) { $inside = $true; break } }
        if (-not $inside) { Write-Output "  skipped (outside the user profile and scanned roots): $p"; continue }
        $before = Get-FolderBytes $p
        # The path goes through an environment variable so cmd always sees it quoted
        # (PowerShell 5.1 would pass 'R&D' or 'a=b' unquoted and cmd would split it).
        $env:WF_RD = $p
        & cmd.exe /d /c rd /s /q '"%WF_RD%"' 2>$null | Out-Null
        # A watcher or indexer can add a file while the tree is removed: retry once.
        if (Test-Path -LiteralPath $p) { Start-Sleep -Seconds 1; & cmd.exe /d /c rd /s /q '"%WF_RD%"' 2>$null | Out-Null }
        Remove-Item Env:\WF_RD
        if (-not (Test-Path -LiteralPath $p)) {
            $freed += $before
            Write-ChangeLog ("removed {0} ({1})" -f (Short $p), (Format-Size $before)) $revert
        } else {
            $after = Get-FolderBytes $p
            $gone = [math]::Max(0, $before - $after); $freed += $gone
            Write-Output ("  partly removed (files in use): {0}, {1} left" -f (Short $p), (Format-Size $after))
            if ($gone -gt 0) { Write-ChangeLog ("partly removed {0} ({1})" -f (Short $p), (Format-Size $gone)) $revert }
        }
    }
    Write-Output ("  freed: " + (Format-Size $freed))
}

if ($Clean -and ($Counts.cache + $Counts.build) -gt 0) {
    Write-Output ""
    Write-Output "=== REMOVING CACHES & BUILD OUTPUTS ==="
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
    Remove-Listed @('cache', 'build') 'none (rebuilds on next build)' $skipGradle
}
if ($CleanDeps -and $Counts.dep -gt 0) {
    Write-Output ""
    Write-Output "=== REMOVING PROJECT DEPENDENCIES ==="
    Remove-Listed @('dep') 'run npm/yarn/pnpm install or pod install in the project' $false
}
if ($Clean -or $CleanDeps) { Write-Output ("  log: " + (Short (Join-Path $LA 'win-forge\changes.log'))) }
