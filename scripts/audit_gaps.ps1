# ==============================================================================
# win-forge - Read-Only Gap Audit (space the standard cleanup does not touch)
# ==============================================================================
# audit_disk.ps1 covers Temp, CrashDumps, browser caches, Windows Update and
# the Recycle Bin. This script finds the rest, for three kinds of users, and
# names the safe way to remove each item: the owning tool's own command or
# the owning app.
#
#   DEVELOPER        emulators, SDK images, Gradle, toolchain versions, WSL/Docker disks
#   AI AGENTS & IDE  agent app data, editor workspace state, extensions, test browsers, models
#   OFFICE           Outlook, Teams, Slack, Zoom, WhatsApp, Telegram
#   PERSONAL         Downloads, media folders, iPhone backups, OneDrive, files over 1 GB
#   COVERAGE         large folders no rule explains, so nothing is silently skipped
#
# Changes nothing. Never prints file names from personal folders.
# Usage: .\audit_gaps.ps1 [-MinMB 100]
# ==============================================================================
param([int]$MinMB = 100)
$ErrorActionPreference = 'SilentlyContinue'
$minBytes = $MinMB * 1MB
$U = $env:USERPROFILE; $RA = $env:APPDATA; $LA = $env:LOCALAPPDATA

function Get-FolderBytes($path) {
    if (-not (Test-Path -LiteralPath $path)) { return 0 }
    if (-not (Get-Item -LiteralPath $path -Force).PSIsContainer) { return [double](Get-Item -LiteralPath $path -Force).Length }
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
function Short($p) { if ($p -like "$U*") { return '~' + $p.Substring($U.Length) } return $p }

$script:sectionBytes = 0
function Section($name) {
    $script:sectionBytes = 0
    Write-Output ""; Write-Output "=== $name ==="
    Write-Output "  format: item | location | size | how to remove | flags"
}
function SectionTotal { Write-Output ("  section total: " + (Format-Size $script:sectionBytes)) }
# Item: print one row if the path exists and is big enough.
function Item($label, $path, $action, $flags = '-') {
    if (-not (Test-Path -LiteralPath $path)) { return }
    $b = Get-FolderBytes $path
    if ($b -lt $minBytes) { return }
    $script:sectionBytes += $b
    Write-Output ("  {0} | {1} | {2} | {3} | {4}" -f $label, (Short $path), (Format-Size $b), $action, $flags)
}
# Versions: one row per subfolder (toolchain versions, model folders).
function Versions($dir, $label, $action) {
    if (-not (Test-Path -LiteralPath $dir)) { return }
    Get-ChildItem -LiteralPath $dir -Directory -Force | ForEach-Object { Item "$label $($_.Name)" $_.FullName "$action $($_.Name)" }
}

Write-Output "=================================================================="
Write-Output "  WIN-FORGE GAP AUDIT: SPACE THE STANDARD CLEANUP DOES NOT TOUCH (READ-ONLY)"
Write-Output "  items under $MinMB MB are not listed"
Write-Output "=================================================================="

# --- Profile ----------------------------------------------------------------------
$dev = (Test-Path "$LA\Android\Sdk") -or (Test-Path "$U\.gradle") -or (Get-Command node -ErrorAction SilentlyContinue) -or
       (Get-Command git -ErrorAction SilentlyContinue) -or (Get-Command docker -ErrorAction SilentlyContinue) -or (Get-Command wsl -ErrorAction SilentlyContinue)
$office = (Test-Path "$LA\Microsoft\Outlook") -or (Test-Path "$LA\Packages\MSTeams_8wekyb3d8bbwe") -or (Test-Path "$RA\Slack") -or
          (Test-Path "$RA\Zoom") -or (Test-Path "${env:ProgramFiles}\Microsoft Office")
Write-Output ""
Write-Output "=== PROFILE ==="
Write-Output ("  personal: yes | office: {0} | developer: {1}" -f $(if ($office) { 'yes' } else { 'no' }), $(if ($dev) { 'yes' } else { 'no' }))

# --- DEVELOPER ----------------------------------------------------------------------
if ($dev) {
    Section "DEVELOPER"
    $sdk = "$LA\Android\Sdk"
    $usedImages = @()
    if (Test-Path "$U\.android\avd") {
        Get-ChildItem "$U\.android\avd" -Directory -Filter *.avd | ForEach-Object {
            $cfg = Get-Content (Join-Path $_.FullName 'config.ini') | Where-Object { $_ -like 'image.sysdir.1=*' }
            if ($cfg) { $usedImages += (($cfg -replace '^image.sysdir.1=', '') -replace '\\', '/').TrimEnd('/') }
            $age = [math]::Floor(((Get-Date) - $_.LastWriteTime).TotalDays)
            $n = $_.BaseName
            Item "Android emulator $n" $_.FullName "Android Studio > Device Manager > Delete (or 'avdmanager delete avd -n $n')" "LAST_CHANGED(${age}d)"
        }
    }
    if (Test-Path "$sdk\system-images") {
        Get-ChildItem "$sdk\system-images" -Directory | ForEach-Object { Get-ChildItem $_.FullName -Directory } | ForEach-Object { Get-ChildItem $_.FullName -Directory } | ForEach-Object {
            $rel = ($_.FullName.Substring($sdk.Length + 1)) -replace '\\', '/'
            $pkg = $rel -replace '/', ';'
            $used = 'UNUSED_BY_AVD'; foreach ($i in $usedImages) { if ($i -eq $rel) { $used = 'USED_BY_AVD' } }
            Item "Android system image $(($rel -split '/')[1..2] -join '/')" $_.FullName "Android Studio > SDK Manager, or 'sdkmanager --uninstall `"$pkg`"'" $used
        }
    }
    Item "Android NDK" "$sdk\ndk" "Android Studio > SDK Manager > SDK Tools > NDK (old versions)"
    Item "Android SDK platforms" "$sdk\platforms" "Android Studio > SDK Manager (keep the ones your projects target)"
    if (Test-Path "$U\.gradle\caches") {
        $vers = Get-ChildItem "$U\.gradle\caches" -Directory | Where-Object { $_.Name -match '^\d+\.\d+' }
        $newest = ($vers | Sort-Object { $v = $_.Name -replace '[^\d.]', ''; if ($v -notmatch '\.') { $v += '.0' }; try { [version]$v } catch { [version]'0.0' } } | Select-Object -Last 1).Name
        foreach ($v in $vers) {
            $f = if ($v.Name -eq $newest) { '-' } else { 'OLD_VERSION' }
            Item "Gradle $($v.Name) cache" $v.FullName "Gradle deletes unused versions after 30 days of non-use; else remove when no project uses it" $f
        }
        Item "Gradle dependency cache" "$U\.gradle\caches\modules-2" "re-downloads on next build; Gradle prunes it automatically"
    }
    Versions "$U\.gradle\wrapper\dists" "Gradle distribution" "remove versions no project's gradle-wrapper.properties uses:"
    Item "Maven repository" "$U\.m2\repository" "re-downloads on next build"
    Item "Yarn cache" "$LA\Yarn\Cache" "'yarn cache clean'"
    Item "pnpm store" "$LA\pnpm\store" "'pnpm store prune'"
    Versions "$RA\nvm" "Node (nvm-windows)" "'nvm uninstall'"
    Versions "$U\.pyenv\pyenv-win\versions" "Python (pyenv-win)" "'pyenv uninstall'"
    Versions "$U\.rustup\toolchains" "Rust toolchain" "'rustup toolchain uninstall'"
    Item "Docker Desktop disk" "$LA\Docker\wsl" "'docker system df', then 'docker system prune' (add -a / --volumes only on request); shrink the .vhdx afterwards with Docker Desktop > Troubleshoot > Clean / Purge data"
    Get-ChildItem "$LA\Packages" -Directory | ForEach-Object {
        $vhd = Join-Path $_.FullName 'LocalState\ext4.vhdx'
        if (Test-Path $vhd) { Item "WSL distro disk ($($_.Name.Split('_')[0]))" $vhd "inside the distro clean up, then 'wsl --shutdown' and compact (playbooks: WSL); 'wsl --unregister <name>' deletes the distro" }
    }
    Item "Visual Studio component cache" "$LA\Microsoft\VisualStudio" "Visual Studio Installer > Modify; caches rebuild"
    Item "NuGet HTTP cache" "$LA\NuGet\v3-cache" "'dotnet nuget locals http-cache --clear'"
    SectionTotal
}

# --- AI AGENTS & IDE -----------------------------------------------------------------
Section "AI AGENTS & IDE"
Item "Claude app VM images (Cowork)" "$RA\Claude\vm_bundles" "Claude app re-downloads it when needed; manage in the Claude app, never by hand"
Item "Claude app cache" "$RA\Claude\Cache" "quit Claude; rebuilt on launch"
Item "Claude Code conversation history" "$U\.claude\projects" "personal history: never offered; lower 'cleanupPeriodDays' in ~/.claude/settings.json" 'HISTORY'
Item "Claude Code worktrees" "$U\.claude\worktrees" "see GIT WORKTREES ('git worktree remove')"
Item "Codex sessions" "$U\.codex\sessions" "personal history: never offered" 'HISTORY'
Item "Codex temp files" "$U\.codex\.tmp" "quit Codex; Codex recreates it"
Item "Gemini / Antigravity data" "$U\.gemini" "Antigravity / Gemini CLI settings"
Item "Cursor checkpoints" "$U\.cursor\snapshots" "Cursor deletes old checkpoints; clear chat history in Cursor"
$editors = @(@('Code', 'VS Code'), @('Code - Insiders', 'VS Code Insiders'), @('VSCodium', 'VSCodium'), @('Cursor', 'Cursor'),
    @('Windsurf', 'Windsurf'), @('Antigravity', 'Antigravity'), @('Kiro', 'Kiro'), @('Trae', 'Trae'), @('Qoder', 'Qoder'))
foreach ($e in $editors) {
    $dir = Join-Path $RA $e[0]; $name = $e[1]
    if (-not (Test-Path "$dir\User\workspaceStorage")) { continue }
    $orph = 0; $orphBytes = 0
    Get-ChildItem "$dir\User\workspaceStorage" -Directory | ForEach-Object {
        $j = Get-Content (Join-Path $_.FullName 'workspace.json') -Raw
        if ($j -match '"folder"\s*:\s*"file:///([^"]+)"') {
            $p = [uri]::UnescapeDataString($Matches[1]) -replace '/', '\'
            if (-not (Test-Path -LiteralPath $p)) { $orph++; $orphBytes += Get-FolderBytes $_.FullName }
        }
    }
    $f = if ($orph -gt 0) { "ORPHANED($orph, $(Format-Size $orphBytes))" } else { '-' }
    Item "$name workspace state" "$dir\User\workspaceStorage" "the editor has no cleanup command; orphaned ones are report only" $f
    Item "$name extension data" "$dir\User\globalStorage" "uninstall unused extensions in $name"
    Item "$name logs" "$dir\logs" "quit $name; it recreates logs"
    Item "$name cached extension installers" "$dir\CachedExtensionVSIXs" "quit $name; safe to let it recreate"
}
foreach ($x in @(@("$U\.vscode\extensions", 'VS Code'), @("$U\.cursor\extensions", 'Cursor'), @("$U\.windsurf\extensions", 'Windsurf'),
        @("$U\.antigravity\extensions", 'Antigravity'), @("$U\.kiro\extensions", 'Kiro'), @("$U\.trae\extensions", 'Trae'))) {
    Item "$($x[1]) extensions" $x[0] "uninstall unused extensions in $($x[1])"
}
Item "JetBrains IDE data" "$RA\JetBrains" "old IDE versions: JetBrains Toolbox or the IDE's 'Remove old IDE directories' prompt"
Item "JetBrains caches" "$LA\JetBrains" "old IDE versions: same as above; current version caches rebuild"
Versions "$LA\ms-playwright" "Playwright browser" "'npx playwright uninstall --all' (every project) or per folder:"
Item "Ollama models" "$U\.ollama\models" "'ollama list', then 'ollama rm <model>'"
Item "LM Studio models" "$U\.lmstudio\models" "LM Studio > My Models > Delete"
Item "Hugging Face cache" "$U\.cache\huggingface" "'hf cache scan' then 'hf cache delete'"
SectionTotal

# --- OFFICE ------------------------------------------------------------------------
if ($office) {
    Section "OFFICE"
    Item "Outlook mail cache (.ost)" "$LA\Microsoft\Outlook" "Outlook > Account Settings > Mail to keep offline: shorter period"
    Item "Microsoft Teams (new)" "$LA\Packages\MSTeams_8wekyb3d8bbwe" "Settings > Apps > Microsoft Teams > Advanced options > Reset (signs out)"
    Item "Microsoft Teams (classic)" "$RA\Microsoft\Teams" "uninstall classic Teams if the new one is used"
    Item "Slack" "$RA\Slack" "Slack > Help > Troubleshooting > Clear Cache and Restart"
    Item "Zoom data" "$RA\Zoom" "Zoom > Settings"
    Item "Zoom recordings" "$U\Documents\Zoom" "user's own recordings: review in File Explorer" 'PERSONAL_FILES'
    Item "WhatsApp" "$LA\Packages\5319275A.WhatsAppDesktop_cv1g1gvanyjgm" "WhatsApp > Settings > Storage"
    Item "Telegram downloads" "$U\Downloads\Telegram Desktop" "user's own files: review in File Explorer" 'PERSONAL_FILES'
    SectionTotal
}

# --- PERSONAL ------------------------------------------------------------------------
Section "PERSONAL"
$dl = "$U\Downloads"
if (Test-Path $dl) {
    $files = @(Get-ChildItem $dl -File -Recurse -Force)
    foreach ($age in 30, 90, 365) {
        $old = @($files | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$age) })
        $b = ($old | Measure-Object Length -Sum).Sum
        if ($age -eq 90) { $script:sectionBytes += $b }
        Write-Output ("  Downloads older than {0}d | ~\Downloads | {1} | review in File Explorer (sort by Date modified) | FILES({2})" -f $age, (Format-Size $b), $old.Count)
    }
    $files | Group-Object {
        $e = $_.Extension.ToLowerInvariant()
        if ($e -match '^\.(exe|msi|msix|zip|7z|rar|iso)$') { 'installers & archives' }
        elseif ($e -match '^\.(mp4|mov|mkv|avi|webm)$') { 'video' }
        elseif ($e -match '^\.(jpg|jpeg|png|heic|gif|webp|psd)$') { 'images' }
        elseif ($e -match '^\.(pdf|docx?|xlsx?|pptx?|txt|csv)$') { 'documents' }
        elseif ($e -match '^\.(mp3|m4a|wav|flac)$') { 'audio' } else { 'other' }
    } | ForEach-Object {
        $b = ($_.Group | Measure-Object Length -Sum).Sum
        if ($b -ge $minBytes) { Write-Output ("  Downloads: {0} | ~\Downloads | {1} | review in File Explorer | FILES({2})" -f $_.Name, (Format-Size $b), $_.Count) }
    }
}
Item "Videos" "$U\Videos" "user's own files: review in File Explorer" 'PERSONAL_FILES'
Item "Music" "$U\Music" "user's own files: review in File Explorer" 'PERSONAL_FILES'
Item "Pictures" "$U\Pictures" "user's own files: review in File Explorer" 'PERSONAL_FILES'
Item "iPhone/iPad backups (iTunes)" "$RA\Apple Computer\MobileSync\Backup" "iTunes / Apple Devices > Manage Backups"
Item "iPhone/iPad backups (Apple Devices app)" "$U\Apple\MobileSync\Backup" "Apple Devices > Manage Backups"
if ($env:OneDrive) { Item "OneDrive (local copies)" $env:OneDrive "OneDrive > Settings > Files On-Demand: 'Free up space' on folders" }
Write-Output "  files over 1 GB in the profile outside AppData (count | size per top folder):"
Get-ChildItem $U -Force -Directory | Where-Object { $_.Name -ne 'AppData' -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object {
    $big = @(Get-ChildItem $_.FullName -File -Recurse -Force | Where-Object { $_.Length -gt 1GB })
    if ($big.Count -gt 0) { Write-Output ("    ~\{0} | {1} | {2} files" -f $_.Name, (Format-Size (($big | Measure-Object Length -Sum).Sum)), $big.Count) }
}
SectionTotal

# --- COVERAGE ------------------------------------------------------------------------
Write-Output ""
Write-Output "=== COVERAGE: LARGE FOLDERS NOT EXPLAINED ABOVE ==="
Write-Output "  format: folder | size | hint"
$known = 'Claude|Code|Code - Insiders|Cursor|Windsurf|Antigravity|Kiro|Trae|Qoder|JetBrains|Slack|Zoom|Apple Computer|Microsoft|Google|Temp|Packages|Docker|Android|npm-cache|pip|Yarn|pnpm|NuGet|CrashDumps|ms-playwright|nvm|Programs'
$apps = @(Get-ItemProperty 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' | ForEach-Object { $_.DisplayName; $_.Publisher } | Where-Object { $_ })
$devDirs = '^\.(gradle|m2|npm|cargo|rustup|pyenv|android|cache|docker|ollama|nuget|vscode|cursor|windsurf|claude|codex|gemini|kiro|trae|lmstudio|conda|local)$'
foreach ($parent in @($RA, $LA, $U)) {
    Get-ChildItem $parent -Directory -Force | Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } | ForEach-Object {
        $n = $_.Name
        if ($n -match "^($known)$") { return }
        if ($parent -eq $U -and $n -match '^(AppData|Documents|Desktop|Downloads|Videos|Music|Pictures|OneDrive.*|Favorites|Links|Contacts|Searches|Saved Games|3D Objects)$') { return }
        $b = Get-FolderBytes $_.FullName
        if ($b -lt 1e9) { return }
        $hint = 'unknown owner: ask the user'
        if ($n -match $devDirs) { $hint = 'developer tool data (sections above where removable)' }
        elseif ($apps | Where-Object { $_.Length -ge 4 -and ($_ -like "*$n*" -or $n -like "*$_*") } | Select-Object -First 1) { $hint = 'likely data of an installed app (see audit_apps.ps1)' }
        Write-Output ("  {0} | {1} | {2}" -f (Short $_.FullName), (Format-Size $b), $hint)
    }
}
