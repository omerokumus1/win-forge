# ==============================================================================
# win-forge - User Cache Leftovers (cache folders in %LOCALAPPDATA% nothing else cleans)
# ==============================================================================
# Lists cache folders in %LOCALAPPDATA% of at least 50 MB that the standard
# cleanup does not remove: app caches (Cache, Code Cache, GPUCache, cache2,
# shader caches, ...) of browsers other than the Chrome/Edge default profile,
# Electron apps, games, GPU drivers and dev tools, plus pending app update
# downloads (<app>-updater, SquirrelTemp). Folders that Module 1
# (audit_disk.ps1), audit_gaps.ps1 or dev_caches.ps1 already own are skipped,
# so nothing is counted twice.
#
# Usage: .\audit_caches.ps1 [-MinMB 50]                     list only (read-only, default)
#        .\audit_caches.ps1 -Clean -Name "<name>","<name>"  remove only these folders
#                                                          (names exactly as listed;
#                                                          the agent asks per item first)
#   Bare -Clean (no -Name) refuses with exit code 2; there is no 'all'.
#   Under 'powershell -File' pass several names as one comma-separated string:
#     -Clean -Name "Spotify\Storage,cursor-updater"
#
# Never touched:
#   - Windows-managed folders: Microsoft\* (only Microsoft\Edge is scanned),
#     Packages\* (Store apps), Programs (installed apps), Temp, CrashDumps,
#     D3DSCache, and win-forge's own folder (change log)
#   - folders owned by other scripts: Chrome/Edge 'User Data\Default\Cache',
#     pip, npm-cache, lm-studio-updater (audit_disk.ps1 / Module 1);
#     NuGet, JetBrains, Google\AndroidStudio* (dev_caches.ps1); Yarn, pnpm,
#     Docker, Android, ms-playwright (audit_gaps.ps1, owning tool); pypoetry
#     (its Cache folder also holds Poetry's virtualenvs)
#   - anything matching the user's keep list, one name or path (wildcards
#     allowed) per line in %LOCALAPPDATA%\win-forge\cache_whitelist.txt:
#     KEPT(user whitelist). The script never writes that file.
#   - caches of a running app: RUNNING (report only, close the app first).
#     Detected by process name (Get-Process) against the first path parts and
#     by an executable running from the same %LOCALAPPDATA% folder; heuristic.
#
# Removal: 'rd /s /q' (the path goes through an environment variable, junctions
# are removed, never followed); if the folder is still there, 'attrib -r' makes
# read-only files writable and rd is retried; what is left then goes to the
# Recycle Bin; if that fails too, PERMISSION_NEEDED is printed. Every removal is
# appended to %LOCALAPPDATA%\win-forge\changes.log.
# ==============================================================================
param([switch]$Clean, [string[]]$Name, [int]$MinMB = 50)
$ErrorActionPreference = 'SilentlyContinue'
$Inv = [Globalization.CultureInfo]::InvariantCulture
$IC = [StringComparison]::OrdinalIgnoreCase
$U = $env:USERPROFILE
$LA = $env:LOCALAPPDATA.TrimEnd('\')
$minBytes = [double]$MinMB * 1MB
$MaxDepth = 5
$KeepFile = Join-Path $LA 'win-forge\cache_whitelist.txt'

# Names the user picked. Under 'powershell -File' a list arrives as one string: split on commas.
$Sel = @()
if ($Clean) {
    $Sel = @($Name | ForEach-Object { $_ -split ',' } | ForEach-Object { ($_.Trim().Trim('"').Trim("'") -replace '/', '\').TrimEnd('\') } | Where-Object { $_ })
    if ($Sel.Count -eq 0) {
        Write-Output "-Clean needs -Name with the folder names the user chose; nothing removed"
        exit 2
    }
}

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
function Write-ChangeLog($what, $revert) {
    $dir = Join-Path $LA 'win-forge'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm', $Inv)
    Add-Content -LiteralPath (Join-Path $dir 'changes.log') -Value ("{0} | {1} | revert: {2}" -f $stamp, $what, $revert)
}

# --- What counts as a cache folder ---------------------------------------------
# Exact folder names (case-insensitive) that hold only rebuildable cache data.
$CacheNames = @('Cache', 'Caches', 'cache2', 'Code Cache', 'GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache',
    'GraphiteDawnCache', 'GrShaderCache', 'ShaderCache', 'DXCache', 'GLCache', 'htmlcache')
# Known cache paths with other names (relative to %LOCALAPPDATA%).
$KnownRel = @('Spotify\Storage')
# Top-level folders never scanned: Windows-managed, installed apps, or owned by another script.
$SkipTop = @('Microsoft', 'Packages', 'Programs', 'Temp', 'CrashDumps', 'D3DSCache', 'win-forge',
    'pip', 'npm-cache', 'lm-studio-updater',
    'NuGet', 'JetBrains',
    'pypoetry',
    'Yarn', 'pnpm', 'Docker', 'Android', 'ms-playwright')
# Single folders owned by audit_disk.ps1 / Module 1.
$SkipRel = @('Google\Chrome\User Data\Default\Cache', 'Microsoft\Edge\User Data\Default\Cache')
$NoDescend = @('node_modules', '.git')

$Found = New-Object Collections.Generic.List[string]
function Find-CacheDirs($dir, $rel, $depth) {
    foreach ($i in (Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $n = $i.Name
        if ($rel) { $r = $rel + '\' + $n } else { $r = $n }
        if ($depth -eq 0 -and $SkipTop -contains $n) { continue }
        if ($r -like 'Google\AndroidStudio*') { continue }
        $isCache = ($CacheNames -contains $n) -or ($KnownRel -contains $r) -or
                   ($depth -eq 0 -and ($n -match '-updater$' -or $n -eq 'SquirrelTemp'))
        if ($isCache) {
            if (-not ($SkipRel -contains $r)) { $Found.Add($r) }
            continue
        }
        if ($depth -lt $MaxDepth -and -not ($NoDescend -contains $n)) { Find-CacheDirs $i.FullName $r ($depth + 1) }
    }
}
Find-CacheDirs $LA '' 0
# Microsoft is skipped as a whole; only Edge's caches (other than Default\Cache) are scanned.
if (Test-Path -LiteralPath "$LA\Microsoft\Edge") { Find-CacheDirs "$LA\Microsoft\Edge" 'Microsoft\Edge' 2 }

# --- Keep list (user-maintained, optional) -------------------------------------
$Keep = @()
if (Test-Path -LiteralPath $KeepFile) {
    $Keep = @(Get-Content -LiteralPath $KeepFile | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') } | ForEach-Object {
        $w = $_ -replace '/', '\'
        $w = $w -replace '^%LOCALAPPDATA%', $LA
        $w = $w -replace '^~', $U
        if (-not [IO.Path]::IsPathRooted($w)) { $w = Join-Path $LA $w }
        $w.TrimEnd('\')
    })
}
function Test-Kept($path) {
    foreach ($w in $Keep) {
        if ($path -like $w -or $path -like ($w + '\*')) { return $true }
        if ($w.StartsWith($path + '\', $IC)) { return $true }
    }
    return $false
}

# --- Running apps ---------------------------------------------------------------
function Get-Key($s) { return ($s -replace '[^A-Za-z0-9]', '').ToLowerInvariant() }
$procs = @(Get-Process | Where-Object { $_.Id -ne $PID })
$procKeys = @($procs | ForEach-Object { Get-Key $_.Name } | Where-Object { $_.Length -ge 3 } | Select-Object -Unique)
$procPaths = @($procs | ForEach-Object { $_.Path } | Where-Object { $_ })
# Folders whose process name differs from the folder name.
$Alias = @{ 'edge' = @('msedge', 'msedgewebview2') }
function Test-Running($rel) {
    $segs = @($rel -split '\\')
    $top = Join-Path $LA $segs[0]
    # Microsoft\Edge: compare with Edge's own folder, not all of Microsoft.
    if ($segs[0] -eq 'Microsoft' -and $segs.Count -gt 1) { $top = Join-Path $top $segs[1] }
    foreach ($pp in $procPaths) { if ($pp.StartsWith($top + '\', $IC)) { return $true } }
    # Compare process names with the owner part of the path (first two parts, not the cache folder itself).
    $n = [math]::Min(2, $segs.Count - 1)
    if ($n -lt 1) { $n = 1 }
    for ($i = 0; $i -lt $n; $i++) {
        $k = Get-Key ($segs[$i] -replace '-updater$', '')
        if ($k.Length -lt 3) { continue }
        if ($Alias.ContainsKey($k)) { foreach ($a in $Alias[$k]) { if ($procKeys -contains $a) { return $true } } }
        foreach ($pk in $procKeys) {
            if ($k -eq $pk) { return $true }
            if ($pk.Length -ge 4 -and $k.StartsWith($pk)) { return $true }
        }
    }
    return $false
}

# What rebuilding costs, for the question the agent asks.
function Get-Cost($rel) {
    if ($rel -like 'Spotify\*') { return 'streamed songs and covers re-download' }
    if ($rel -match '-updater$' -or $rel -eq 'SquirrelTemp') { return 'downloaded app update; fetched again on next update' }
    if ($rel -match '(?i)^(NVIDIA|AMD|Intel)\\' -or $rel -match '(?i)(Shader|DXCache|GLCache|Dawn)') { return 'shaders recompile; first launch of games/apps is slower' }
    if ($rel -match '(?i)^(Mozilla|BraveSoftware|Vivaldi|Opera|Chromium|Google\\Chrome|Microsoft\\Edge)\\') { return 'pages and images re-download as you browse' }
    if ($rel -match '(?i)^Steam\\') { return 'Steam store pages re-download' }
    if ($rel -match '(?i)^uv\\') { return "Python packages re-download ('uv cache clean' is the owning command)" }
    if ($rel -match '(?i)^Cypress\\') { return "Cypress binary re-downloads ('npx cypress install')" }
    if ($rel -match '(?i)^(electron|electron-builder|node-gyp)\\') { return 'Electron/Node build binaries re-download on next build' }
    if ($rel -match '(?i)^Unity\\') { return 'Unity re-imports assets' }
    return 'rebuilt by the app when needed'
}

Write-Output ""
Write-Output "=== USER CACHE LEFTOVERS (%LOCALAPPDATA%, not cleaned by Module 1, audit_gaps.ps1 or dev_caches.ps1) ==="
Write-Output ("  format: name | size | flag | cost of rebuilding (folders under {0} MB not listed)" -f $MinMB)
$Removable = New-Object Collections.Generic.List[string]
$total = 0
foreach ($r in ($Found | Sort-Object -Unique)) {
    $p = Join-Path $LA $r
    $b = Get-FolderBytes $p
    if ($b -lt $minBytes) { continue }
    $flag = 'REMOVABLE'
    if (Test-Kept $p) { $flag = 'KEPT(user whitelist)' }
    elseif (Test-Running $r) { $flag = 'RUNNING' }
    Write-Output ("  {0} | {1} | {2} | {3}" -f $r, (Format-Size $b), $flag, (Get-Cost $r))
    if ($flag -eq 'REMOVABLE') { $Removable.Add($r); $total += $b }
}
if ($Removable.Count -eq 0) { Write-Output ("  no removable leftovers of {0} MB or more" -f $MinMB) }
Write-Output ("  total removable: {0} folders, {1}" -f $Removable.Count, (Format-Size $total))
Write-Output "  not scanned: Microsoft\* (except Edge), Packages, Programs, Temp, CrashDumps, D3DSCache, pypoetry (holds virtualenvs); folders owned by audit_disk.ps1, audit_gaps.ps1, dev_caches.ps1"

if (-not $Clean) { exit 0 }

Write-Output ""
Write-Output "=== REMOVING CACHE LEFTOVERS ==="
foreach ($n in $Sel) {
    if ($n -eq 'all' -or $n -eq '*') { Write-Output "  skipped ${n}: name each folder; there is no 'all'"; continue }
    if ($n -match '(^|\\)\.\.?(\\|$)' -or $n -match '^[A-Za-z]:' -or $n.StartsWith('\') -or $n -match '[*?]') { Write-Output "  skipped ${n}: not allowed"; continue }
    if ($n -eq 'Packages' -or $n -like 'Packages\*' -or $n -eq 'Microsoft\Windows' -or $n -like 'Microsoft\Windows\*') { Write-Output "  skipped ${n}: Windows-managed, never touched"; continue }
    $match = $null
    foreach ($r in $Removable) { if ($r -eq $n) { $match = $r; break } }
    if (-not $match) { Write-Output "  skipped ${n}: not a REMOVABLE row (kept, running, owned by another script, or not found)"; continue }
    $p = Join-Path $LA $match
    if (-not $p.StartsWith($LA + '\', $IC)) { Write-Output "  skipped ${n}: outside %LOCALAPPDATA%"; continue }
    $item = Get-Item -LiteralPath $p -Force
    if (-not $item -or -not $item.PSIsContainer) { Write-Output "  skipped ${n}: not found"; continue }
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { Write-Output "  skipped ${n}: a junction or link, not a folder"; continue }

    $before = Get-FolderBytes $p
    # The path goes through an environment variable so cmd always sees it quoted
    # (PowerShell 5.1 would pass 'R&D' or 'a=b' unquoted and cmd would split it).
    $env:WF_RD = $p
    & cmd.exe /d /c rd /s /q '"%WF_RD%"' 2>$null | Out-Null
    if (Test-Path -LiteralPath $p) {
        # Read-only files stop rd: make them writable and retry.
        & cmd.exe /d /c attrib -r '"%WF_RD%\*"' /s /d 2>$null | Out-Null
        & cmd.exe /d /c attrib -r '"%WF_RD%"' 2>$null | Out-Null
        & cmd.exe /d /c rd /s /q '"%WF_RD%"' 2>$null | Out-Null
    }
    Remove-Item Env:\WF_RD
    $recycled = 0
    if (Test-Path -LiteralPath $p) {
        # What is left goes to the Recycle Bin (the user can restore it from there).
        $left = Get-FolderBytes $p
        try {
            Add-Type -AssemblyName Microsoft.VisualBasic
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($p,
                [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
                [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
                [Microsoft.VisualBasic.FileIO.UICancelOption]::DoNothing)
        } catch { }
        if (-not (Test-Path -LiteralPath $p)) { $recycled = $left }
    }
    $short = '%LOCALAPPDATA%\' + $match
    if (-not (Test-Path -LiteralPath $p)) {
        $deleted = $before - $recycled
        if ($recycled -gt 0) {
            Write-Output ("  moved {0} to the Recycle Bin ({1}; {2} of it deleted directly, the rest is freed when the Recycle Bin is emptied)" -f $n, (Format-Size $before), (Format-Size $deleted))
            Write-ChangeLog ("{0} moved to Recycle Bin ({1}; {2} deleted directly)" -f $short, (Format-Size $recycled), (Format-Size $deleted)) 'restore from the Recycle Bin; the deleted part regrows'
        } else {
            Write-Output ("  removed {0} ({1})" -f $n, (Format-Size $before))
            Write-ChangeLog ("removed {0} ({1})" -f $short, (Format-Size $before)) 'none, the cache regrows'
        }
    } else {
        $after = Get-FolderBytes $p
        $gone = [math]::Max(0, $before - $after)
        if ($gone -gt 0) {
            Write-Output ("  partly removed {0}: {1} freed, {2} left" -f $n, (Format-Size $gone), (Format-Size $after))
            Write-ChangeLog ("partly removed {0} ({1})" -f $short, (Format-Size $gone)) 'none, the cache regrows'
        }
        Write-Output ("  PERMISSION_NEEDED: {0} could not be removed (files in use or access denied). Close the app that owns it and re-run, or delete the folder in File Explorer." -f $n)
    }
}
Write-Output ("  log: %LOCALAPPDATA%\win-forge\changes.log")
