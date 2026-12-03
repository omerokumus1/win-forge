# ==============================================================================
# win-forge - Opt-in Project Dependency Audit (read-only)
# ==============================================================================
# Optional module: run only after the user agrees. It reads the user's code
# projects and asks each package manager which libraries have newer versions.
# Package managers contact their registries, so this needs the network. It
# never installs, updates or edits anything in the projects.
#
# Usage:
#   .\audit_projects.ps1 -List [-Roots <path[]>]   list projects found (no network)
#     Without -Roots: the usual project folders plus every profile folder that
#     holds a project (lib_roots.ps1).
#   .\audit_projects.ps1 <project> [<project> ...]  check the chosen projects
#
# Supported: npm / pnpm / yarn, Gradle wrapper, Python (project virtualenv),
# .NET / NuGet, Go modules, Rust (cargo-outdated), Dart/Flutter, Ruby Bundler.
# Git worktrees are skipped in -List (their main checkout is listed instead).
# ==============================================================================
[CmdletBinding(PositionalBinding = $false)]
param([switch]$List, [string[]]$Roots, [int]$TimeoutSec = 90, [int]$MaxRows = 20,
    [Parameter(Position = 0, ValueFromRemainingArguments = $true)][string[]]$Projects)
$ErrorActionPreference = 'SilentlyContinue'
$env:GIT_OPTIONAL_LOCKS = '0'
[Console]::OutputEncoding = [Text.Encoding]::UTF8

function Short($p) { if ($p -like "$env:USERPROFILE*") { return '~' + $p.Substring($env:USERPROFILE.Length) } return $p }
function Has($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

# Run a command line in a folder with a time limit; returns @{ Out; Code } (Code -1 = timed out).
function Invoke-Limited($dir, [string]$cmdLine) {
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = "$env:ComSpec"; $psi.Arguments = "/d /c $cmdLine"
    $psi.WorkingDirectory = $dir; $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $p = [Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync(); $null = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutSec * 1000)) {
        & taskkill.exe /PID $p.Id /T /F 2>$null | Out-Null
        return @{ Out = ''; Code = -1 }
    }
    return @{ Out = $outTask.Result; Code = $p.ExitCode }
}

function Get-Ecosystems($d) {
    $e = @()
    if (Test-Path -LiteralPath "$d\package.json") { $e += 'node' }
    if (Test-Path -LiteralPath "$d\gradle\wrapper\gradle-wrapper.properties") { $e += 'gradle' }
    if ((Test-Path -LiteralPath "$d\pyproject.toml") -or (Test-Path -LiteralPath "$d\requirements.txt")) { $e += 'python' }
    if (Get-ChildItem -LiteralPath $d -File -Force | Where-Object { $_.Extension -in '.csproj', '.fsproj', '.vbproj', '.sln' } | Select-Object -First 1) { $e += 'dotnet' }
    if (Test-Path -LiteralPath "$d\Gemfile") { $e += 'ruby' }
    if (Test-Path -LiteralPath "$d\go.mod") { $e += 'go' }
    if (Test-Path -LiteralPath "$d\Cargo.toml") { $e += 'rust' }
    if (Test-Path -LiteralPath "$d\pubspec.yaml") { $e += 'dart' }
    return $e
}

# ------------------------------------------------------------------------------
if ($List) {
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
    Write-Output "=== PROJECTS FOUND (no network used) ==="
    if ($scan.Count -gt 0) { Write-Output ("  scanned: " + $scanText) }
    Write-Output "  format: # | project | ecosystems | last commit"
    if ($scan.Count -eq 0) { Write-Output "  no project folders found"; return }

    $manifest = '^(package\.json|build\.gradle(\.kts)?|settings\.gradle(\.kts)?|pyproject\.toml|requirements\.txt|Gemfile|go\.mod|Cargo\.toml|pubspec\.yaml|.+\.(csproj|fsproj|vbproj|sln))$'
    $skip = @('node_modules', '.gradle', 'build', 'dist', '.next', '.venv', 'venv', 'target', 'bin', 'obj', '.git', 'vendor', '.expo', 'packages', 'AppData')
    $found = New-Object Collections.Generic.List[string]
    function Find-Manifests($dir, $depth) {
        if ($depth -gt 6) { return }
        $hit = $false
        foreach ($i in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            if ($i.PSIsContainer) {
                if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($skip -contains $i.Name -or $i.Name.StartsWith('.')) { continue }
                Find-Manifests $i.FullName ($depth + 1)
            } elseif (-not $hit -and $i.Name -match $manifest) { $found.Add($dir); $hit = $true }
        }
    }
    foreach ($r in $scan) { Find-Manifests $r 0 }

    $n = 0; $wt = 0; $seen = @{}
    foreach ($d in ($found | Sort-Object -Unique)) {
        # Use the git top level when there is one, so a monorepo is listed once.
        $top = (git -C $d rev-parse --show-toplevel 2>$null)
        if ($top) {
            $top = $top -replace '/', '\'
            if (Test-Path -LiteralPath "$top\.git" -PathType Leaf) { if (-not $seen[$top]) { $wt++; $seen[$top] = $true }; continue }
            if ($top -eq $env:USERPROFILE) { $top = $d }
        } else { $top = $d }
        $inside = $false
        foreach ($k in $seen.Keys) { if ($top -eq $k -or $top.StartsWith("$k\")) { $inside = $true; break } }
        if ($inside) { continue }
        $seen[$top] = $true
        $eco = @()
        foreach ($sub in @($top) + @(Get-ChildItem -LiteralPath $top -Directory -Force | Where-Object { -not $_.Name.StartsWith('.') } | ForEach-Object { $_.FullName })) {
            foreach ($x in (Get-Ecosystems $sub)) { if ($eco -notcontains $x) { $eco += $x } }
        }
        if ($eco.Count -eq 0) { continue }
        $age = 'n/a'
        $ct = (git -C $top log -1 --format=%ct 2>$null)
        if ($ct) { $age = "{0}d ago" -f [math]::Floor(([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [int64]$ct) / 86400) }
        $n++
        Write-Output ("  {0} | {1} | {2} | {3}" -f $n, (Short $top), ($eco -join ' '), $age)
    }
    Write-Output "  total: $n projects (skipped $wt git worktrees; check their main checkout instead)"
    return
}

# ------------------------------------------------------------------------------
if (-not $Projects) { Write-Output "usage: .\audit_projects.ps1 -List [-Roots <path[]>] | .\audit_projects.ps1 <project> ..."; return }

function Get-Major($v) { $m = [regex]::Match([string]$v, '\d+'); if ($m.Success) { return [int]$m.Value } return -1 }

function Node-Report($d) {
    $pm = 'npm'
    if ((Test-Path -LiteralPath "$d\pnpm-lock.yaml") -and (Has 'pnpm')) { $pm = 'pnpm' }
    if ((Test-Path -LiteralPath "$d\yarn.lock") -and -not (Test-Path -LiteralPath "$d\.yarnrc.yml") -and (Has 'yarn')) { $pm = 'yarn' }
    if (-not (Has $pm)) { Write-Output "  node: skipped ($pm not installed)"; return }
    if (-not (Test-Path -LiteralPath "$d\node_modules")) { Write-Output "  node: note: node_modules missing, 'current' shows as n/a" }
    $cmd = switch ($pm) { 'npm' { 'npm outdated --json' } 'pnpm' { 'pnpm outdated --format json' } 'yarn' { 'yarn outdated --json' } }
    $r = Invoke-Limited $d $cmd
    if ($r.Code -eq -1) { Write-Output "  node ($pm): timed out after ${TimeoutSec}s"; return }
    $rows = @()
    try {
        if ($pm -eq 'yarn') {
            $t = ($r.Out -split "`n" | Where-Object { $_ -match '"type":"table"' } | Select-Object -First 1)
            if ($t) { foreach ($b in ($t | ConvertFrom-Json).data.body) { $rows += [PSCustomObject]@{ N = $b[0]; C = $b[1]; W = $b[2]; L = $b[3] } } }
        } elseif ($r.Out.Trim()) {
            $o = $r.Out | ConvertFrom-Json
            foreach ($p in $o.PSObject.Properties) {
                $x = @($p.Value)[0]
                $cur = if ($x.current) { $x.current } else { 'n/a' }
                $rows += [PSCustomObject]@{ N = $p.Name; C = $cur; W = $x.wanted; L = $x.latest }
            }
        }
    } catch { Write-Output "  node ($pm): could not read the outdated report"; return }
    if ($rows.Count -eq 0) { Write-Output "  node ($pm): all dependencies up to date (or check failed)"; return }
    foreach ($x in $rows) {
        $k = if ($x.C -eq 'n/a') { 'UNKNOWN' } elseif ((Get-Major $x.L) -gt (Get-Major $x.C)) { 'MAJOR' } elseif ($x.W -eq $x.L) { 'IN_RANGE' } else { 'MINOR' }
        $x | Add-Member -NotePropertyName K -NotePropertyValue $k
    }
    $cnt = { param($k) @($rows | Where-Object { $_.K -eq $k }).Count }
    Write-Output ("  node ({0}): {1} outdated | MAJOR {2} | MINOR {3} | IN_RANGE {4} | UNKNOWN {5}" -f $pm, $rows.Count, (& $cnt 'MAJOR'), (& $cnt 'MINOR'), (& $cnt 'IN_RANGE'), (& $cnt 'UNKNOWN'))
    $order = @{ MAJOR = 0; MINOR = 1; IN_RANGE = 2; UNKNOWN = 3 }
    $rows | Sort-Object { $order[$_.K] }, N | Select-Object -First $MaxRows | ForEach-Object { "    {0} | {1} | {2} | {3} | {4}" -f $_.N, $_.C, $_.W, $_.L, $_.K }
    if ($rows.Count -gt $MaxRows) { Write-Output ("    ... {0} more" -f ($rows.Count - $MaxRows)) }
}

function Gradle-Report($props) {
    $cur = ([regex]::Match((Get-Content -LiteralPath $props -Raw), 'gradle-([\d.]+)-')).Groups[1].Value
    $latest = $null
    try { $latest = (Invoke-RestMethod -Uri 'https://services.gradle.org/versions/current' -TimeoutSec 8 -UseBasicParsing).version } catch { }
    if ($latest -and $cur -ne $latest) {
        Write-Output "  gradle wrapper: $cur -> $latest | 'gradlew wrapper --gradle-version $latest' (check AGP/Kotlin compatibility first)"
    } elseif ($latest) { Write-Output "  gradle wrapper: $cur (latest)" } else { Write-Output "  gradle wrapper: $cur (latest version unknown, offline?)" }
    $cat = Join-Path (Split-Path (Split-Path $props -Parent) -Parent) 'libs.versions.toml'
    if (Test-Path -LiteralPath $cat) {
        $t = Get-Content -LiteralPath $cat -Raw
        $agp = ([regex]::Match($t, '(?m)^agp\s*=\s*"([^"]+)"')).Groups[1].Value
        $kt = ([regex]::Match($t, '(?m)^kotlin\s*=\s*"([^"]+)"')).Groups[1].Value
        Write-Output "  gradle libraries: no built-in check; libs.versions.toml agp=$agp kotlin=$kt (Android Studio > Project Structure > Suggestions lists updates)"
    }
}

function Lines-Report($label, $r, $filter, $noun) {
    if ($r.Code -eq -1) { Write-Output "  ${label}: timed out after ${TimeoutSec}s"; return }
    $out = @($r.Out -split "`r?`n" | Where-Object { $_ -match $filter })
    Write-Output "  ${label}: $($out.Count) $noun"
    $out | Select-Object -First $MaxRows | ForEach-Object { "    " + $_.Trim() }
}

foreach ($P in $Projects) {
    $P = $P -replace '^~', $env:USERPROFILE
    Write-Output ""
    Write-Output "=== PROJECT $(Short $P) ==="
    if (-not (Test-Path -LiteralPath $P -PathType Container)) { Write-Output "  not found"; continue }
    $P = (Resolve-Path -LiteralPath $P).Path
    Write-Output "  format: package | current | wanted (allowed by your version range) | latest | kind"
    $dirs = @($P) + @(Get-ChildItem -LiteralPath $P -Directory -Force | Where-Object { -not $_.Name.StartsWith('.') -and $_.Name -ne 'node_modules' } | ForEach-Object { $_.FullName })
    foreach ($d in $dirs) {
        $eco = Get-Ecosystems $d
        if ($eco.Count -eq 0) { continue }
        if ($d -ne $P) { Write-Output "  -- $(Split-Path $d -Leaf)\" }
        foreach ($e in $eco) {
            switch ($e) {
                'node' { Node-Report $d }
                'gradle' { Gradle-Report "$d\gradle\wrapper\gradle-wrapper.properties" }
                'python' {
                    $py = $null
                    foreach ($v in '.venv', 'venv', 'env') { if (Test-Path -LiteralPath "$d\$v\Scripts\python.exe") { $py = "$d\$v\Scripts\python.exe"; break } }
                    if (-not $py) { Write-Output "  python: skipped (no project virtualenv .venv/venv; system Python is not checked)"; break }
                    $r = Invoke-Limited $d "`"$py`" -m pip list --outdated --format=json"
                    if ($r.Code -eq -1) { Write-Output "  python: timed out after ${TimeoutSec}s"; break }
                    try { $pk = @($r.Out | ConvertFrom-Json) } catch { Write-Output "  python: could not read pip report"; break }
                    Write-Output "  python ($($pk.Count) outdated in the project virtualenv)"
                    $pk | Select-Object -First $MaxRows | ForEach-Object {
                        $k = if ((Get-Major $_.latest_version) -gt (Get-Major $_.version)) { 'MAJOR' } else { 'MINOR' }
                        "    {0} | {1} | | {2} | {3}" -f $_.name, $_.version, $_.latest_version, $k
                    }
                }
                'dotnet' {
                    if (-not (Has 'dotnet')) { Write-Output "  dotnet: skipped (.NET SDK not installed)"; break }
                    $r = Invoke-Limited $d 'dotnet list package --outdated'
                    if ($r.Out -match 'restore|assets file') { Write-Output "  dotnet: check failed (run 'dotnet restore' first)"; break }
                    Lines-Report 'dotnet (NuGet)' $r '^\s+>\s' 'outdated packages (top-level | requested | resolved | latest)'
                }
                'ruby' {
                    if (-not (Has 'bundle')) { Write-Output "  ruby: skipped (bundler not installed)"; break }
                    Lines-Report 'ruby' (Invoke-Limited $d 'bundle outdated --parseable') '\S' 'outdated gems'
                }
                'go' {
                    if (-not (Has 'go')) { Write-Output "  go: skipped (go not installed)"; break }
                    Lines-Report 'go' (Invoke-Limited $d 'go list -u -m all') '\[' 'modules with updates'
                }
                'rust' {
                    $chk = Invoke-Limited $d 'cargo outdated --version'
                    if ($chk.Code -ne 0) { Write-Output "  rust: skipped ('cargo install cargo-outdated' enables this check)"; break }
                    $r = Invoke-Limited $d 'cargo outdated --root-deps-only'
                    ($r.Out -split "`r?`n" | Select-Object -Skip 2 | Select-Object -First $MaxRows) | ForEach-Object { "    $_" }
                }
                'dart' {
                    $t = if ((Get-Content -LiteralPath "$d\pubspec.yaml" -Raw) -match 'sdk:\s*flutter') { 'flutter' } else { 'dart' }
                    if (-not (Has $t)) { Write-Output "  dart: skipped ($t not installed)"; break }
                    $r = Invoke-Limited $d "$t pub outdated --no-dev-dependencies"
                    ($r.Out -split "`r?`n" | Select-Object -First ($MaxRows + 6)) | ForEach-Object { "    $_" }
                }
            }
        }
    }
}
Write-Output ""
Write-Output "note: nothing was installed or changed. Updating is a separate, per-project decision (see playbooks: Project dependency updates)."
