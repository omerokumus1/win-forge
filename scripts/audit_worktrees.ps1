# ==============================================================================
# win-forge - Read-Only Git Worktree Audit
# ==============================================================================
# Finds linked git worktrees (made by people or by AI agents such as Claude
# Code, Codex or Cursor) and flags finished ones: branch merged, upstream
# deleted, or no commits for a long time. Uncommitted work is always flagged.
# Changes nothing (GIT_OPTIONAL_LOCKS=0, read-only git commands only).
#
# Usage: .\audit_worktrees.ps1 [-Roots <path[]>] [-StaleDays 30]
#   Without -Roots it scans the AI agent worktree folders, the usual project
#   folders and every profile folder that holds a project (lib_roots.ps1).
# ==============================================================================
param([string[]]$Roots, [int]$StaleDays = 30, [int]$MaxDepth = 6)
$ErrorActionPreference = 'SilentlyContinue'
$env:GIT_OPTIONAL_LOCKS = '0'

function Get-FolderBytes($path) {
    if (-not (Test-Path -LiteralPath $path)) { return 0 }
    $out = robocopy $path "NUL" /L /S /XJ /R:0 /W:0 /NFL /NDL /NJH /NC /NS /NP /BYTES 2>$null
    $line = $out | Select-String '^\s*Bytes\s*:\s*(\d+)' | Select-Object -Last 1
    if ($line) { return [double]$line.Matches[0].Groups[1].Value }
    return 0
}
function Format-Size([double]$b) {
    if ($b -ge 1e9) { return ('{0:N1} GB' -f ($b / 1e9)) }
    if ($b -ge 1e6) { return ('{0:N1} MB' -f ($b / 1e6)) }
    return ('{0:N0} KB' -f ($b / 1e3))
}
function Short($p) { if ($p -like "$env:USERPROFILE*") { return '~' + $p.Substring($env:USERPROFILE.Length) } return $p }

Write-Output ""
Write-Output "=== GIT WORKTREES (linked worktrees, read-only) ==="
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Write-Output "  unavailable (git not installed)"; return }

if ($Roots) {
    $scan = @($Roots | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -Unique)
    $scanText = ($scan | ForEach-Object { Short $_ }) -join ' '
} else {
    # The usual project folders plus every profile folder that holds a project.
    . (Join-Path $PSScriptRoot 'lib_roots.ps1')
    $forgeRoots = @(Get-ForgeRoots)
    $scan = @($forgeRoots | ForEach-Object { $_.Path })
    $scanText = Format-ForgeRoots $forgeRoots 'Short'
}
if ($scan.Count -eq 0) { Write-Output "  no project folders found"; return }
Write-Output ("  scanned: " + $scanText)

$skip = @('.git', 'node_modules', 'Pods', '.gradle', 'build', 'dist', '.next', 'bin', 'obj', '.venv', 'venv', 'target', 'AppData')
function Find-GitFiles($dir, $depth) {
    if ($depth -gt $MaxDepth) { return }
    Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.PSIsContainer) {
            if ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }
            if ($skip -contains $_.Name) { return }
            Find-GitFiles $_.FullName ($depth + 1)
        } elseif ($_.Name -eq '.git') { $_.FullName }
    }
}

Write-Output "  format: worktree | main repo | branch | last commit | size | flags"
$count = 0; $cand = 0; $candBytes = 0; $total = 0; $repos = @{}
$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
foreach ($root in $scan) {
    foreach ($gitFile in (Find-GitFiles $root 0 | Select-Object -Unique)) {
        $content = Get-Content -LiteralPath $gitFile -TotalCount 1
        # Linked worktrees point into <repo>/.git/worktrees/; submodules into .git/modules/.
        if ($content -notmatch '^gitdir: .*[\\/]worktrees[\\/]') { continue }
        $w = Split-Path $gitFile -Parent
        $common = (git -C $w rev-parse --path-format=absolute --git-common-dir 2>$null)
        if (-not $common) { continue }
        $main = Split-Path $common -Parent
        $repos[$common] = $true

        $flags = @()
        $branch = (git -C $w symbolic-ref --short -q HEAD 2>$null)
        if (-not $branch) { $branch = '(detached)'; $flags += 'DETACHED' }
        $age = 'n/a'
        $ct = (git -C $w log -1 --format=%ct 2>$null)
        if ($ct) {
            $days = [math]::Floor(($now - [int64]$ct) / 86400); $age = "${days}d ago"
            if ($days -ge $StaleDays) { $flags += "STALE(>${StaleDays}d)" }
        }
        $base = (git -C $w symbolic-ref --short -q refs/remotes/origin/HEAD 2>$null)
        if (-not $base) {
            foreach ($b in 'main', 'master', 'develop', 'dev') {
                git -C $w show-ref --verify -q "refs/heads/$b" 2>$null
                if ($LASTEXITCODE -eq 0) { $base = $b; break }
            }
        }
        if ($base -and $branch -ne ($base -replace '^origin/', '')) {
            git -C $w merge-base --is-ancestor HEAD $base 2>$null
            if ($LASTEXITCODE -eq 0) { $flags += "MERGED(into $base)" }
        }
        if ($branch -ne '(detached)') {
            $track = (git -C $w for-each-ref --format='%(upstream:track)' "refs/heads/$branch" 2>$null)
            if ($track -eq '[gone]') { $flags += 'UPSTREAM_GONE' }
        }
        $local = (git -C $w rev-list --count HEAD --not --remotes 2>$null)
        if ($local -and [int]$local -gt 0) { $flags += "UNPUSHED($local)" }
        $dirty = (git -C $w status --porcelain --untracked-files=normal 2>$null | Select-Object -First 1)
        if ($dirty) { $flags += 'DIRTY' }
        $wl = (git -C $w worktree list --porcelain 2>$null) -join "`n"
        $wNorm = $w -replace '\\', '/'
        if ($wl -match ("(?ms)^worktree " + [regex]::Escape($wNorm) + "\r?\n(?:[^\n]+\n)*?locked")) { $flags += 'LOCKED' }

        $bytes = Get-FolderBytes $w
        $count++; $total += $bytes
        $f = $flags -join ' '
        if ($f -notmatch 'DIRTY|LOCKED' -and $f -match 'MERGED|UPSTREAM_GONE|STALE') { $cand++; $candBytes += $bytes }
        if (-not $f) { $f = 'active' }
        Write-Output ("  {0} | {1} | {2} | {3} | {4} | {5}" -f (Short $w), (Short $main), $branch, $age, (Format-Size $bytes), $f)
    }
}
if ($count -eq 0) { Write-Output "  no linked worktrees found"; return }
$prunable = 0
foreach ($c in $repos.Keys) { $prunable += @(git --git-dir="$c" worktree list --porcelain 2>$null | Where-Object { $_ -like 'prunable*' }).Count }
Write-Output ("  total: {0} worktrees, {1}" -f $count, (Format-Size $total))
Write-Output ("  removal candidates (MERGED / UPSTREAM_GONE / STALE, clean): {0}, {1}" -f $cand, (Format-Size $candBytes))
Write-Output "  prunable records (folder already deleted): $prunable"
Write-Output "  note: DIRTY worktrees hold uncommitted work and are never offered for removal"
