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
# Usage: .\audit_apps.ps1 [-UnusedDays 90] [-NoWinget]
# ==============================================================================
param([int]$UnusedDays = 90, [switch]$NoWinget)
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
Write-Output ("last-used source: UserAssist (current user){0}; NO_USAGE_DATA is unknown, not unused" -f $(if ($isAdmin) { ' + Prefetch' } else { '; run elevated to add Prefetch' }))

Write-Output ""
Write-Output "=== STORE APPS (current user, non-framework) ==="
Get-AppxPackage | Where-Object { -not $_.IsFramework -and $_.SignatureKind -eq 'Store' -and $_.Name -notmatch '^Microsoft\.(VCLibs|NET|UI\.Xaml|WindowsAppRuntime)' } |
    Sort-Object Name | ForEach-Object { "  {0} | {1} | remove: Settings > Apps > Installed apps (or 'Get-AppxPackage {0} | Remove-AppxPackage')" -f $_.Name, $_.Version }

Write-Output ""
Write-Output "=== APP UPDATES ==="
Write-Output "  format: app | installed | available | how to update"
if ($NoWinget) { Write-Output "  skipped (-NoWinget)" }
elseif (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-Output "  winget not available: install 'App Installer' from Microsoft Store, or update apps from each app's menu" }
elseif ($updates.Count -eq 0) { Write-Output "  none found by winget" }
else { foreach ($k in ($updates.Keys | Sort-Object)) { $u = $updates[$k]; Write-Output ("  {0} | {1} | {2} | winget upgrade --id {3} -e" -f $k, $u.Cur, $u.New, $u.Id) } }
Write-Output "  Microsoft Store apps: Microsoft Store > Library > Get updates"
Write-Output "  Windows and driver updates: see audit_drivers.ps1 / Settings > Windows Update"
