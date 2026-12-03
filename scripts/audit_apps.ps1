# ==============================================================================
# win-forge - Read-Only Application Inventory & Updates
# ==============================================================================
# Lists installed desktop apps (registry Uninstall keys, machine + user) with
# size, publisher, install date, an approximate last-used date and available
# updates from winget. Unused apps are flagged so the user can decide to
# uninstall them. Changes nothing.
#
# Last used: Windows keeps no single reliable "last opened" date. This script
# reads the current user's UserAssist records (Start menu / Explorer launches)
# and, when elevated, Prefetch files. NO_USAGE_DATA means neither has a record.
#
# Built-in & shell tools: Windows build, pending Windows updates (non-driver),
# cmd, Windows PowerShell, PowerShell 7, Windows Terminal, winget, WSL and
# Git are listed with installed vs latest version and how each one updates.
#
# Usage: .\audit_apps.ps1 [-UnusedDays 90] [-NoWinget] [-Offline]
#   -Offline   no network: skips winget, Windows Update search and release checks
# ==============================================================================
param([int]$UnusedDays = 90, [switch]$NoWinget, [switch]$Offline)
if ($Offline) { $NoWinget = $true }
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Format-Size([double]$b) {
    if ($b -ge 1e9) { return ('{0:N1} GB' -f ($b / 1e9)) }
    if ($b -ge 1e6) { return ('{0:N1} MB' -f ($b / 1e6)) }
    if ($b -gt 0) { return ('{0:N0} KB' -f ($b / 1e3)) }
    return 'n/a'
}
function Get-FolderBytes($path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return 0 }
    $out = robocopy $path "NUL" /L /S /XJ /R:0 /W:0 /NFL /NDL /NJH /NC /NS /NP /BYTES 2>$null
    $line = $out | Select-String '^\s*Bytes\s*:\s*(\d+)' | Select-Object -Last 1
    if ($line) { return [double]$line.Matches[0].Groups[1].Value }
    return 0
}
function Rot13([string]$s) {
    -join ($s.ToCharArray() | ForEach-Object {
        $c = [int]$_
        if ($c -ge 65 -and $c -le 90) { [char](65 + ($c - 65 + 13) % 26) }
        elseif ($c -ge 97 -and $c -le 122) { [char](97 + ($c - 97 + 13) % 26) }
        else { $_ }
    })
}
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

Write-Output "=================================================================="
Write-Output "  WIN-FORGE APPLICATION INVENTORY & UPDATES (READ-ONLY)"
Write-Output "  format: app | publisher | size | last used | installed | flags"
Write-Output "=================================================================="

# --- Last-used evidence: exe name -> newest launch time -------------------------
$lastRun = @{}
$ua = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist'
foreach ($guid in 'CEBFF5CD-ACE2-4F4F-9178-9926F41749EA', 'F4E57C4B-2036-45F0-A9AB-443BCFE33D9F') {
    $key = Get-Item "$ua\{$guid}\Count"
    if (-not $key) { continue }
    foreach ($name in $key.GetValueNames()) {
        $data = $key.GetValue($name)
        if (-not $data -or $data.Length -lt 68) { continue }
        $ft = [BitConverter]::ToInt64($data, 60)
        if ($ft -le 0) { continue }
        $t = [DateTime]::FromFileTimeUtc($ft)
        $exe = ((Rot13 $name) -split '[\\/]')[-1].ToLowerInvariant()
        if (-not $lastRun.ContainsKey($exe) -or $lastRun[$exe] -lt $t) { $lastRun[$exe] = $t }
    }
}
if ($isAdmin) {
    Get-ChildItem "$env:SystemRoot\Prefetch" -Filter *.pf | ForEach-Object {
        $exe = ($_.Name -replace '-[0-9A-F]{8}\.pf$', '').ToLowerInvariant()
        $t = $_.LastWriteTimeUtc
        if (-not $lastRun.ContainsKey($exe) -or $lastRun[$exe] -lt $t) { $lastRun[$exe] = $t }
    }
}

# --- winget: installed ids and available updates (text table, column-position parse) ---
function Parse-WingetTable($lines) {
    $rows = @()
    $sep = ($lines | Select-String -Pattern '^-{10,}' | Select-Object -First 1)
    if (-not $sep) { return $rows }
    $hi = $sep.LineNumber - 2
    $header = $lines[$hi]
    $starts = @([regex]::Matches($header, '(?<=^|\s)\S') | ForEach-Object { $_.Index })
    for ($i = $sep.LineNumber; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if (-not $l.Trim()) { break }   # a second table (explicit-targeting packages) may follow
        if ($l.Length -lt $starts[$starts.Count - 1] -or $l -match '^\d+ (upgrades|package)') { continue }
        $cols = @()
        for ($c = 0; $c -lt $starts.Count; $c++) {
            $a = $starts[$c]; $b = if ($c + 1 -lt $starts.Count) { $starts[$c + 1] } else { $l.Length }
            if ($a -ge $l.Length) { $cols += ''; continue }
            $cols += $l.Substring($a, [math]::Min($b, $l.Length) - $a).Trim()
        }
        $rows += , $cols
    }
    return $rows
}
$updates = @{}; $wingetOk = $false
if (-not $NoWinget -and (Get-Command winget -ErrorAction SilentlyContinue)) {
    $up = @(winget upgrade --include-unknown --accept-source-agreements --disable-interactivity 2>$null | ForEach-Object { $_ -replace '^.*\r', '' })
    foreach ($r in @(Parse-WingetTable $up)) {
        # Columns: Name, Id, Version, Available, Source
        if ($r.Count -ge 4 -and $r[1] -and $r[3]) { $updates[$r[0]] = @{ Id = $r[1]; Cur = $r[2]; New = $r[3] }; $wingetOk = $true }
    }
    if (-not $wingetOk -and $up.Count -gt 0) { $wingetOk = $true }
}

# --- Installed apps -------------------------------------------------------------------
$keys = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
$apps = Get-ItemProperty $keys | Where-Object {
    $_.DisplayName -and -not $_.SystemComponent -and -not $_.ParentKeyName -and $_.DisplayName -notmatch '^(KB\d+|Update for|Security Update)'
} | Sort-Object DisplayName -Unique

$rows = @(); $unused = 0; $unusedBytes = 0
foreach ($a in $apps) {
    $size = 0
    if ($a.EstimatedSize) { $size = [double]$a.EstimatedSize * 1KB }
    elseif ($a.InstallLocation) { $size = Get-FolderBytes $a.InstallLocation }
    $flags = @()
    # Last used: newest launch of any exe in the install folder (or the DisplayIcon exe).
    $last = $null
    $exes = @()
    if ($a.DisplayIcon) { $exes += [IO.Path]::GetFileName(($a.DisplayIcon -split ',')[0].Trim('"')).ToLowerInvariant() }
    if ($a.InstallLocation -and (Test-Path -LiteralPath $a.InstallLocation)) {
        $exes += Get-ChildItem -LiteralPath $a.InstallLocation -Filter *.exe -Recurse -Depth 2 | Select-Object -First 30 | ForEach-Object { $_.Name.ToLowerInvariant() }
    }
    foreach ($e in ($exes | Select-Object -Unique)) { if ($lastRun.ContainsKey($e) -and ($null -eq $last -or $lastRun[$e] -gt $last)) { $last = $lastRun[$e] } }
    if ($last) {
        $days = [math]::Floor(((Get-Date).ToUniversalTime() - $last).TotalDays); $lastStr = "${days}d ago"
        if ($days -ge $UnusedDays) { $flags += "UNUSED(>${UnusedDays}d)"; $unused++; $unusedBytes += $size }
    } else { $lastStr = 'unknown'; $flags += 'NO_USAGE_DATA' }
    if ($a.Publisher -match '^Microsoft') { $flags += 'MICROSOFT' }
    $u = $updates[$a.DisplayName]
    if (-not $u) {
        # winget shortens long names with a trailing ellipsis; match those by prefix only.
        foreach ($k in $updates.Keys) {
            if ($k -and $k.EndsWith([string][char]0x2026)) {
                $pre = $k.Substring(0, $k.Length - 1)
                if ($pre.Length -ge 4 -and $a.DisplayName.StartsWith($pre, [StringComparison]::OrdinalIgnoreCase)) { $u = $updates[$k]; break }
            }
        }
    }
    if ($u) { $flags += "UPDATE(->$($u.New))" }
    $inst = if ($a.InstallDate -match '^\d{8}$') { "{0}-{1}-{2}" -f $a.InstallDate.Substring(0, 4), $a.InstallDate.Substring(4, 2), $a.InstallDate.Substring(6, 2) } else { 'n/a' }
    $f = $flags -join ' '; if (-not $f) { $f = '-' }
    $rows += [PSCustomObject]@{ Bytes = $size; Line = ("  {0} | {1} | {2} | {3} | {4} | {5}" -f $a.DisplayName, $a.Publisher, (Format-Size $size), $lastStr, $inst, $f) }
}

Write-Output ""
Write-Output "=== DESKTOP APPS (largest first) ==="
$rows | Sort-Object Bytes -Descending | ForEach-Object { $_.Line }
Write-Output ""
Write-Output "total: $($rows.Count) apps"
Write-Output ("not used for {0}+ days: {1} apps, {2}" -f $UnusedDays, $unused, (Format-Size $unusedBytes))
Write-Output ("last-used source: UserAssist (current user){0}; NO_USAGE_DATA is unknown, not unused" -f $(if ($isAdmin) { ' + Prefetch' } else { '' }))
if (-not $isAdmin) { Write-Output "ELEVATION_NEEDED: Prefetch last-used dates | C:\Windows\Prefetch needs admin; without it more apps show NO_USAGE_DATA" }

Write-Output ""
Write-Output "=== STORE APPS (current user, non-framework) ==="
Get-AppxPackage | Where-Object { -not $_.IsFramework -and $_.SignatureKind -eq 'Store' -and $_.Name -notmatch '^Microsoft\.(VCLibs|NET|UI\.Xaml|WindowsAppRuntime)' } |
    Sort-Object Name | ForEach-Object { "  {0} | {1} | remove: Settings > Apps > Installed apps (or 'Get-AppxPackage {0} | Remove-AppxPackage')" -f $_.Name, $_.Version }


Write-Output ""
Write-Output "=== BUILT-IN & SHELL TOOLS ==="
Write-Output "  format: tool | installed | latest | how to update | flags"
function Get-VerText($s) { $m = [regex]::Match([string]$s, '\d+(\.\d+){1,3}'); if ($m.Success) { return $m.Value } return $null }
function Test-Newer($cur, $new) {
    try { return ([version](Get-VerText $new)) -gt ([version](Get-VerText $cur)) } catch { return $false }
}
function Get-LatestRelease($repo) {
    if ($Offline) { return $null }
    try { return (Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases/latest" -TimeoutSec 8 -UseBasicParsing -Headers @{ 'User-Agent' = 'win-forge' }).tag_name } catch { return $null }
}
function Tool-Row($name, $cur, $latest, $how, $builtIn) {
    $f = @()
    if ($builtIn) { $f += 'BUILT_IN' }
    if (-not $cur) { $cur = 'not installed' }
    elseif ($latest -and (Test-Newer $cur $latest)) { $f += 'UPDATE' }
    elseif ($latest) { $f += 'UP_TO_DATE' }
    if ($latest) { $show = Get-VerText $latest; if (-not $show) { $show = $latest } }
    elseif ($builtIn) { $show = 'with Windows' } else { $show = 'n/a' }
    $fs = $f -join ' '; if (-not $fs) { $fs = '-' }
    Write-Output ("  {0} | {1} | {2} | {3} | {4}" -f $name, $cur, $show, $how, $fs)
}

# Windows itself (cmd, Windows PowerShell 5.1, OpenSSH, Notepad... update only through Windows Update)
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$osName = (Get-CimInstance Win32_OperatingSystem).Caption
$build = "{0}.{1}" -f $cv.CurrentBuild, $cv.UBR
Write-Output ("  {0} {1} | build {2} | see pending updates below | Settings > Windows Update | BUILT_IN" -f $osName, $cv.DisplayVersion, $build)
Tool-Row 'Command Prompt (cmd)' $build $null 'updates with Windows (Windows Update)' $true
$wps = (Get-Item "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe").VersionInfo.ProductVersion
Write-Output ("  Windows PowerShell | {0} | final (5.1 gets fixes via Windows Update only) | for new features install PowerShell 7 | BUILT_IN" -f $wps)

$pwsh = Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1
$pwshVer = if ($pwsh) { (Get-Item $pwsh.Source).VersionInfo.ProductVersion } else { $null }
Tool-Row 'PowerShell 7 (pwsh)' $pwshVer (Get-LatestRelease 'PowerShell/PowerShell') 'winget upgrade --id Microsoft.PowerShell -e (or winget install for first install)' $false

$wt = Get-AppxPackage Microsoft.WindowsTerminal | Select-Object -First 1
$wtVer = if ($wt) { [string]$wt.Version } else { $null }
$wtHow = if ([int]$cv.CurrentBuild -ge 22000) { 'Microsoft Store > Library > Get updates (built into Windows 11)' } else { 'Microsoft Store > Library, or winget install --id Microsoft.WindowsTerminal -e' }
Tool-Row 'Windows Terminal' $wtVer (Get-LatestRelease 'microsoft/terminal') $wtHow ([int]$cv.CurrentBuild -ge 22000)

$ai = Get-AppxPackage Microsoft.DesktopAppInstaller | Select-Object -First 1
$wgVer = if (Get-Command winget -ErrorAction SilentlyContinue) { (winget --version 2>$null) } else { $null }
Tool-Row 'winget (App Installer)' $wgVer (Get-LatestRelease 'microsoft/winget-cli') 'Microsoft Store > Library > App Installer > Update' ([bool]$ai)

if (Get-Command wsl -ErrorAction SilentlyContinue) {
    $wslOut = ((wsl.exe --version 2>$null) -join "`n") -replace "`0", ''
    $wslVer = Get-VerText (($wslOut -split "`n") | Select-Object -First 1)
    if ($wslVer) { Tool-Row 'WSL' $wslVer (Get-LatestRelease 'microsoft/WSL') 'wsl --update' $false }
    else { Write-Output "  WSL | inbox (old) version | n/a | wsl --update moves it to the Store version | BUILT_IN" }
}

$gitCmd = Get-Command git -ErrorAction SilentlyContinue
if ($gitCmd) {
    $gitVer = ((git --version 2>$null) -replace '^git version ', '')
    Tool-Row 'Git for Windows' $gitVer (Get-LatestRelease 'git-for-windows/git') 'git update-git-for-windows, or winget upgrade --id Git.Git -e' $false
}

Write-Output ""
Write-Output "=== PENDING WINDOWS UPDATES (non-driver; drivers are in audit_drivers.ps1) ==="
if ($Offline) { Write-Output "  skipped (-Offline)" }
else {
    try {
        $searcher = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
        $res = $searcher.Search("IsInstalled=0 and Type='Software' and IsHidden=0")
        Write-Output "  pending: $($res.Updates.Count)"
        foreach ($u in $res.Updates) {
            $kind = if ($u.MsrcSeverity) { "security: $($u.MsrcSeverity)" } elseif ($u.AutoSelectOnWebSites) { 'important' } else { 'optional' }
            Write-Output ("  {0} | {1}" -f $u.Title, $kind)
        }
        if ($res.Updates.Count -gt 0) { Write-Output "  install: Settings > Windows Update > Download & install (may need a restart)" }
    } catch { Write-Output "  Windows Update search failed: $($_.Exception.Message)" }
}

Write-Output ""
Write-Output "=== APP UPDATES ==="
Write-Output "  format: app | installed | available | how to update"
if ($NoWinget) { Write-Output "  skipped (-NoWinget)" }
elseif (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-Output "  winget not available: install 'App Installer' from Microsoft Store, or update apps from each app's menu" }
elseif ($updates.Count -eq 0) { Write-Output "  none found by winget" }
else { foreach ($k in ($updates.Keys | Sort-Object)) { $u = $updates[$k]; Write-Output ("  {0} | {1} | {2} | winget upgrade --id {3} -e" -f $k, $u.Cur, $u.New, $u.Id) } }
Write-Output "  Microsoft Store apps: Microsoft Store > Library > Get updates"
Write-Output "  Windows updates: PENDING WINDOWS UPDATES above; drivers: audit_drivers.ps1"
