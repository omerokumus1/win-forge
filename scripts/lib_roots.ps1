# ==============================================================================
# win-forge - shared project-root discovery (dot-sourced, not run)
# ==============================================================================
# Get-ForgeRoots   returns one object per project root (Path, Extra):
#                  1. the usual project folders (the fixed list the project
#                     scans used before, incl. AI agent worktree folders and
#                     C:\dev, D:\Projects, ...), when they exist
#                  2. every top-level folder of %USERPROFILE% that holds a
#                     project (a .git or a project manifest) within 5 levels of
#                     the profile, so a project in e.g. ~\<name>\workspace is
#                     not missed. These are Extra = $true when no fixed root
#                     covers them (shown as EXTRA_ROOT).
#                  AppData, hidden folders, OneDrive* (cloud placeholders),
#                  Pictures, Music, Videos, node_modules, Pods and reparse
#                  points are skipped. Roots inside another root are dropped.
#                  Read-only.
# Format-ForgeRoots  'scanned:' line text, extra roots marked [EXTRA_ROOT].
#
# Usage (from a script in this folder): . (Join-Path $PSScriptRoot 'lib_roots.ps1')
# ==============================================================================

function Get-ForgeFixedRoots {
    $u = $env:USERPROFILE
    @("$u\.claude\worktrees", "$u\.codex\worktrees", "$u\.cursor\worktrees",
        "$u\source", "$u\Documents", "$u\Projects", "$u\Code",
        "$u\dev", "$u\GitHub", "$u\Repos", "$u\AndroidStudioProjects",
        "C:\dev", "C:\src", "C:\Projects", "D:\dev", "D:\Projects")
}

$script:ForgeMarkerNames = @('.git', 'package.json', 'build.gradle', 'build.gradle.kts', 'Podfile', 'Package.swift',
    'pyproject.toml', 'Cargo.toml', 'go.mod', 'pubspec.yaml', 'Gemfile', 'composer.json')
$script:ForgePrune = @('node_modules', 'Pods')

# True when $dir or a folder below it (up to $left more levels) holds a project marker.
# Stops at the first hit, so a project folder costs one directory listing.
function Test-ForgeProjectBelow($dir, [int]$left) {
    $subs = New-Object Collections.Generic.List[object]
    foreach ($i in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
        if ($script:ForgeMarkerNames -contains $i.Name) { return $true }
        if ($i.PSIsContainer) {
            if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($i.Name.StartsWith('.') -or $script:ForgePrune -contains $i.Name) { continue }
            $subs.Add($i)
        } elseif ($i.Extension -eq '.sln' -or $i.Extension -eq '.csproj') { return $true }
    }
    if ($left -le 0) { return $false }
    foreach ($s in $subs) { if (Test-ForgeProjectBelow $s.FullName ($left - 1)) { return $true } }
    return $false
}

function Get-ForgeRoots {
    $u = $env:USERPROFILE.TrimEnd('\')
    $ic = [StringComparison]::OrdinalIgnoreCase
    $fixed = @(Get-ForgeFixedRoots | Where-Object { Test-Path -LiteralPath $_ -PathType Container } | ForEach-Object { $_.TrimEnd('\') })
    $skipTop = @('AppData', 'Pictures', 'Music', 'Videos', 'Saved Games', 'Searches', 'Contacts', 'Favorites', 'Links', '3D Objects')
    $found = New-Object Collections.Generic.List[string]
    foreach ($t in (Get-ChildItem -LiteralPath $u -Directory -Force -ErrorAction SilentlyContinue)) {
        if ($t.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if ($t.Name.StartsWith('.') -or $skipTop -contains $t.Name -or $t.Name -like 'OneDrive*') { continue }
        if ($script:ForgePrune -contains $t.Name) { continue }
        # A marker at most 5 levels below the profile: the top folder plus 4 more levels.
        if (Test-ForgeProjectBelow $t.FullName 3) { $found.Add($t.FullName) }
    }
    $all = New-Object Collections.Generic.List[object]
    foreach ($p in $fixed) { $all.Add([PSCustomObject]@{ Path = $p; Extra = $false }) }
    foreach ($p in $found) {
        $covered = $false
        foreach ($f in $fixed) { if ($p.Equals($f, $ic) -or $p.StartsWith($f + '\', $ic)) { $covered = $true; break } }
        if (-not $covered) { $all.Add([PSCustomObject]@{ Path = $p; Extra = $true }) }
    }
    # Drop a root that lies inside another root (avoids scanning twice).
    foreach ($r in $all) {
        $nested = $false
        foreach ($o in $all) {
            if ($o -ne $r -and $r.Path.StartsWith($o.Path + '\', $ic)) { $nested = $true; break }
        }
        if (-not $nested) { $r }
    }
}

function Format-ForgeRoots($roots, $shortFn) {
    ($roots | ForEach-Object {
        $s = if ($shortFn) { & $shortFn $_.Path } else { $_.Path }
        if ($_.Extra) { "$s [EXTRA_ROOT]" } else { $s }
    }) -join ' '
}
