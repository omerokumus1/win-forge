# Win-Forge Playbooks (Windows 10 & Windows 11)

## 1. Elevation Pattern

When `IsAdmin` is `False`, write an `.ps1` script to a scratch/temp path with `Start-Transcript`, run it elevated, then inspect the transcript:

```powershell
Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" -Verb RunAs -Wait
```

> **Fallback for non-elevatable / restricted shells:** If `Start-Process -Verb RunAs` throws `The request is not supported` (`InvalidOperationException`) or UAC cannot be spawned from the host runner, do **not** attempt any UAC bypass. Guard the generated `.ps1` script with an `IsAdmin` check at the top, save it, and give the user the exact command to paste into **Terminal (Admin)** (`Win + X → Terminal (Admin)`).

### Elevated re-run of a read-only audit (`ELEVATION_NEEDED`)
An audit run without admin prints `ELEVATION_NEEDED: <layer>` for each layer it could not read: system-wide Scheduled Tasks (`audit_system.ps1`), other users' Recycle Bins and protected folder sizes (`audit_disk.ps1`), Prefetch last-used dates (`audit_apps.ps1`). Never skip these silently:
1. Tell the user in one line: Windows will show a UAC prompt to let PowerShell run as administrator; the script only reads.
2. User route: they open **Terminal (Admin)** (`Win + X`) and run `powershell -NoProfile -ExecutionPolicy Bypass -File "<path>\scripts\audit_system.ps1"`, then paste or save the output.
3. Agent route (with consent):
   ```powershell
   $log = Join-Path $env:TEMP 'win-forge-audit-elevated.txt'
   Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"Start-Transcript -Path '$log' -Force; & '<path>\scripts\audit_system.ps1'; Stop-Transcript`"" -Verb RunAs -Wait
   Get-Content $log
   ```
4. If the user declines, list each `ELEVATION_NEEDED` layer as **incomplete** in the report.

---

## 2. Disk & Cache Cleanup

### User-Level Safe Clean (Non-Admin)
```powershell
Get-ChildItem $env:TEMP -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem "$env:LOCALAPPDATA\CrashDumps" -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem "$env:USERPROFILE\.nuget\packages" -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache" -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache" -Force -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
Clear-RecycleBin -DriveLetter C -Force -ErrorAction SilentlyContinue

# Enable Storage Sense
$ss = "HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy"
New-Item -Path $ss -Force | Out-Null
Set-ItemProperty -Path $ss -Name "01" -Value 1 -Type DWord
```

### `Windows.old` & Update Cleanup (`cleanmgr` — Elevated)
```powershell
$vcBase = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches"
foreach ($key in @("Previous Installations", "Update Cleanup", "Temporary Setup Files")) {
    $p = Join-Path $vcBase $key
    if (Test-Path $p) {
        Set-ItemProperty -Path $p -Name "StateFlags0099" -Value 2 -Type DWord -ErrorAction SilentlyContinue
    }
}
Start-Process -FilePath "cleanmgr.exe" -ArgumentList "/sagerun:99" -PassThru -Wait
```

### Move Large Folder to Secondary Drive via Junction (Elevated / Admin if protected)
```powershell
robocopy "C:\SourceFolder" "D:\TargetFolder" /E /COPYALL /MOVE /R:1 /W:1
cmd /c mklink /J "C:\SourceFolder" "D:\TargetFolder"
```

### Developer Caches, Build Outputs & Dependencies — `dev_caches.ps1`
- List (read-only): `.\scripts\dev_caches.ps1` (`-Roots <path[]>` to scan other project folders). Global: `%USERPROFILE%\.gradle\{caches,wrapper\dists,daemon,native,.tmp,jdks}`, `%USERPROFILE%\.kotlin\daemon`, `%USERPROFILE%\.android\{build-cache,cache}`, `%LOCALAPPDATA%\Microsoft\VisualStudio\<version>\ComponentModelCache`, `%LOCALAPPDATA%\NuGet\v3-cache`, and old IDE version caches `%LOCALAPPDATA%\{Google,JetBrains}\<Product><version>` (caches, indexes, logs; newest version of each product kept; settings and plugins in `%APPDATA%` never touched). Projects (same roots as `audit_worktrees.ps1`): git-ignored, untracked `build`, `.build`, `.next`, `dist`, `.expo`, `.gradle`, `.cxx`, `.turbo`, `.parcel-cache`, `.svelte-kit`, `.nuxt`, `.angular`, `__pycache__`, `.pytest_cache`, `.mypy_cache`, `.dart_tool`, and `bin` / `obj` next to a `*.csproj` / `*.fsproj` / `*.vbproj` (group 2), and `node_modules` / `Pods` (group 3), inside a git work tree. A matching folder that is not git-ignored is shown `UNIGNORED` (report only: it may be uncommitted source).
- Project roots (`lib_roots.ps1`, shared with `audit_worktrees.ps1` and `audit_projects.ps1 -List`): the usual project folders plus every top-level profile folder holding a `.git` or a project manifest within 5 levels; `AppData`, hidden folders, `OneDrive*`, `Pictures`, `Music`, `Videos`, `node_modules`, `Pods` and junctions are skipped. Roots outside the usual list show as `[EXTRA_ROOT]` on the `scanned:` line. Pass `-Roots <path[]>` to scan only specific folders.
- `RUNNING (skipped)`: a running process's command line names the project folder (Windows has no cheap per-process working directory). A server started with a relative path from inside the project is not caught: ask the user to stop dev servers first (`dev_ports.ps1`).
- Remove groups 1–2: `.\scripts\dev_caches.ps1 -Clean`. It stops Gradle daemons first (`gradle --stop` when Gradle is on `PATH`; if daemons keep running it skips the Gradle/Kotlin rows and says to run `gradlew --stop` or close Android Studio), skips `RUNNING` projects and the Visual Studio cache while `devenv.exe` runs, removes each folder with `rd /s /q` (junctions and symlinks inside are removed, never followed; retried once after 1 s), only under `%USERPROFILE%` or a scanned root, and logs every removal. Files still in use stay (`partly removed`). Then re-run the list to show `total: 0`.
- Cost: the next Gradle sync re-downloads dependencies and wrappers (minutes, needs network); the next Visual Studio start rebuilds its component cache; NuGet re-downloads package metadata.
- Dependencies (group 3: git-ignored `node_modules`, `Pods`): `.\scripts\dev_caches.ps1 -CleanDeps`, a separate 🟡 row because each project needs `npm install` / `pnpm install` / `yarn` or `pod install` again (log revert: that command). Same `RUNNING` / `UNIGNORED` rules.
- Never here: `.venv` / `venv` (Python version-specific), `.nuget\packages` (Module 1 / `dotnet nuget locals`), IDE settings in `%APPDATA%`, emulators and SDKs (§9 owning tools).

### Cache Leftovers in `%LOCALAPPDATA%` — `audit_caches.ps1`
- List (read-only, after `audit_disk.ps1`): `.\scripts\audit_caches.ps1` (`-MinMB 50` default). Walks `%LOCALAPPDATA%` up to 6 levels for cache folders (`Cache`, `Caches`, `cache2`, `Code Cache`, `GPUCache`, `Dawn*Cache`, `GrShaderCache`, `ShaderCache`, `DXCache`, `GLCache`, `htmlcache`, `Spotify\Storage`) and top-level update downloads (`<app>-updater`, `SquirrelTemp`). Skips `Microsoft\*` (only `Microsoft\Edge` is scanned), `Packages`, `Programs`, `Temp`, `CrashDumps`, `D3DSCache`, the Chrome/Edge `User Data\Default\Cache` and `pip`, `npm-cache`, `lm-studio-updater` (Module 1), `NuGet`, `JetBrains`, `Google\AndroidStudio*` (`dev_caches.ps1`), `pypoetry` (its `Cache` also holds Poetry's virtualenvs), `Yarn`, `pnpm`, `Docker`, `Android`, `ms-playwright` (`audit_gaps.ps1`, §9 owning tools), and junctions.
- Flags: `REMOVABLE`, `KEPT(user whitelist)` (a name or path, wildcards allowed, per line in `%LOCALAPPDATA%\win-forge\cache_whitelist.txt`; the user maintains it, never removed), `RUNNING` (a running process's name matches the app folder, or its executable runs from it; close the app, then re-run).
- Remove the folders the user picked: `.\scripts\audit_caches.ps1 -Clean -Name "Spotify\Storage,cursor-updater"` (names exactly as listed; bare `-Clean` exits 2; no `all`). `rd /s /q` through an environment variable; if the folder stays, `attrib -r` and `rd` again; what is still left goes to the Recycle Bin (`Microsoft.VisualBasic.FileIO.FileSystem.DeleteDirectory`, `SendToRecycleBin`); otherwise `PERMISSION_NEEDED`. Each removal is logged.
- Cost per row is printed (Spotify re-downloads streamed songs, GPU shaders recompile, browsers re-download pages, update downloads are fetched again).

### Change Log
Scripts that change something append one line per change to `%LOCALAPPDATA%\win-forge\changes.log`: `yyyy-MM-dd HH:mm | what changed | revert: <command or none>`. Show the new lines after each step.

---

## 3. OneDrive Full Disable (Known-Folder-Safe)

### Step A: Check & Repoint Known Folders FIRST
```powershell
$usf = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders"
$sf  = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders"
$paths = Get-ItemProperty $usf | Select-Object Desktop, Personal, "My Pictures"
```
If any path points inside `OneDrive\`:
1. Copy local files from those `OneDrive\*` folders to `C:\Users\$env:USERNAME\Desktop`, `Documents`, `Pictures` (skip cloud-only placeholders).
2. Repoint both `$usf` and `$sf`:
```powershell
foreach ($k in @($usf, $sf)) {
    Set-ItemProperty -Path $k -Name "Desktop"     -Value "$env:USERPROFILE\Desktop"
    Set-ItemProperty -Path $k -Name "Personal"    -Value "$env:USERPROFILE\Documents"
    Set-ItemProperty -Path $k -Name "My Pictures" -Value "$env:USERPROFILE\Pictures"
}
```
3. Restart `explorer.exe` and verify Desktop/Documents files before deleting `OneDrive`.

### Step B: Disable OneDrive Entirely
```powershell
Get-Process -Name "OneDrive" -ErrorAction SilentlyContinue | Stop-Process -Force
Remove-ItemProperty -Path "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "OneDrive" -ErrorAction SilentlyContinue
Get-ScheduledTask | Where-Object { $_.TaskName -like "OneDrive*" } | Disable-ScheduledTask -ErrorAction SilentlyContinue

# Elevated:
$odPol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive"
New-Item -Path $odPol -Force | Out-Null
Set-ItemProperty -Path $odPol -Name "DisableFileSyncNGSC" -Value 1 -Type DWord
```

### Emergency Recovery from Volume Shadow Copy (Elevated)
```powershell
vssadmin list shadows
# Replace ShadowCopyVolume with the observed \\?\GLOBALROOT\Device\HarddiskVolumeShadowCopyN path
cmd /c mklink /d "C:\ShadowTemp_OneDrive" "\\?\GLOBALROOT\Device\HarddiskVolumeShadowCopy1\Users\$env:USERNAME\OneDrive"
robocopy "C:\ShadowTemp_OneDrive\<DesktopFolder>" "$env:USERPROFILE\Desktop" /E /COPYALL /R:1 /W:1
cmd /c rmdir "C:\ShadowTemp_OneDrive"
```

---

## 4. Startup, Process & Service Optimization

- **Startup Apps (Settings > Apps > Startup, Task Manager > Startup apps):** these switches are stored in `HKCU`/`HKLM` `...\Explorer\StartupApproved\Run`, `Run32` and `StartupFolder` (first byte even = enabled, odd = disabled). `audit_system.ps1` shows them as `[Enabled]` / `[Disabled in TaskMgr]` on layer 1 and 2 rows. Turning an item off there is reversible and leaves the app installed: prefer it, or open `ms-settings:startupapps` for the user.
- **Store App Startups (`State = 1` disables, `2` enables):**
  `HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData\<PackageFamily>\<TaskId>`
- **PowerToys Auto-Run (Both `settings.json` AND Scheduled Task):**
  1. Set `"startup": false` in `$env:LOCALAPPDATA\Microsoft\PowerToys\settings.json`.
  2. Disable Scheduled Task `\PowerToys\Autorun for <username>`:
     `Disable-ScheduledTask -TaskPath "\PowerToys\" -TaskName "Autorun for $env:USERNAME"`
- **Edge Startup Boost & Background Mode (Elevated):**
  ```powershell
  $edgePol = "HKLM:\SOFTWARE\Policies\Microsoft\Edge"
  New-Item -Path $edgePol -Force | Out-Null
  Set-ItemProperty -Path $edgePol -Name "StartupBoostEnabled" -Value 0 -Type DWord
  Set-ItemProperty -Path $edgePol -Name "BackgroundModeEnabled" -Value 0 -Type DWord
  ```
- **Services (Elevated):** Use `Set-Service -Name "<name>" -StartupType Manual` (use `Disabled` for services that self-revert to `Automatic`, e.g., `PCManager Service Store`). Note that MSIX/Store-packaged services whose `PathName` is inside `C:\Program Files\WindowsApps\` (e.g., `IntelGraphicsSoftwareService`, `SamsungQuickShareService`) throw `Access is denied` (`ERROR 5`) on `Set-Service` / `sc config` even as Admin—uninstall the parent Store `AppxPackage` if unwanted.

### Background Dev Servers & Ports — `dev_ports.ps1`
- List (read-only): `.\scripts\dev_ports.ps1` → `pid | port(s) | what it is | project folder | running for | flags`. "What it is" comes from the process's and its parent's command line (Next.js dev server, Vite, Metro, Expo, NestJS, Node API (built app), Webpack, Storybook, Django, Python web server, Rails, Redis, PostgreSQL, MySQL / MariaDB, MongoDB, Memcached, Gradle daemon; else `<runtime> server`). `DEV` = dev runtime or database (node, bun, deno, python, ruby, java, php, go, dotnet, redis, postgres, mysql, mariadb, mongo, nginx, caddy, ...). Windows itself (`System`, `svchost`, `lsass`), Store apps (`WindowsApps`), IDE extensions (`.vscode\extensions`, `.cursor\extensions`), agent servers (`claude`, `codex`, `opencode`, ...) and runtimes an app or agent started directly are listed apart and never stopped, as is the agent's own process chain. The project folder comes from the command line (first absolute path argument), else the program's folder.
- Check dependencies first: a database row with clients (`Get-NetTCPConnection -LocalPort <port> -State Established`) is used by another process; name it and stop that one too or keep both.
- Ask first: show `Port | What it is | Project | Running for` and let the user pick (all, or by port).
- Stop all `DEV` rows: `.\scripts\dev_ports.ps1 -Stop -All` (bare `-Stop` refuses, exit code 2); some: `.\scripts\dev_ports.ps1 -Stop -Id <pid>,<pid>`. `taskkill /PID <pid>` without `/F` (plus the `npm` / `pnpm` / `yarn` / `node` runner when its command line names the same project), 10 s wait. Never `Stop-Process` (it always terminates hard) and never `/F`. A console server usually refuses the close request: it is reported `still running` and the user presses `Ctrl+C` in its terminal.
- `SERVICE(<name>)` rows: `Stop-Service -Name '<name>'` from an elevated shell (revert `Start-Service -Name '<name>'`). The startup type stays; to keep it from starting at boot, `Set-Service -Name '<name>' -StartupType Manual` is a separate decision (revert `-StartupType Automatic`).

---

## 5. Taskbar Widget Removal (Win 10 vs. Win 11)

```powershell
$build = [System.Environment]::OSVersion.Version.Build
if ($build -ge 22000) {
    # Windows 11 Widgets
    $pol = "HKLM:\SOFTWARE\Policies\Microsoft\Dsh"
    New-Item -Path $pol -Force | Out-Null
    Set-ItemProperty -Path $pol -Name "AllowNewsAndInterests" -Value 0 -Type DWord
} else {
    # Windows 10 News and interests
    $pol = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds"
    New-Item -Path $pol -Force | Out-Null
    Set-ItemProperty -Path $pol -Name "EnableFeeds" -Value 0 -Type DWord
}
Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
```

> **Windows 11 Build 26300+ Fallback:** If writing `Dsh\AllowNewsAndInterests` or `TaskbarDa` throws `UnauthorizedAccessException` (`Attempted to perform an unauthorized operation`) even when elevated, remove the Widgets/Feeds packages instead (with user approval):
> ```powershell
> foreach ($pkg in @("Microsoft.WidgetsPlatformRuntime", "Microsoft.StartExperiencesApp", "MicrosoftWindows.Client.WebExperience")) {
>     Get-AppxPackage $pkg | Remove-AppxPackage -ErrorAction SilentlyContinue
> }
> ```

---

## 6. Power, Dev/Gaming & Locale Checks

- **Hibernate Timeout Check:** `powercfg /query SCHEME_CURRENT SUB_SLEEP HIBERNATEIDLE` (AC `0` = Never, DC in seconds). Only run `powercfg /h off` if the user confirms they do not need Hibernate or Fast Startup.
- **Ultimate Performance Power Plan (Elevated):**
  `powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61` then `powercfg /setactive <GUID>`.
- **Regional Format Check:** Check `(Get-ItemProperty "HKCU:\Control Panel\International").LocaleName` and `Get-WinSystemLocale` before changing Windows Display Language; set `Set-Culture <locale>` if Regional Format needs to stay pinned after switching UI language.

---

## 7. Driver Verification & Silent Install

```powershell
# Verify Authenticode signature before installing
$sig = Get-AuthenticodeSignature $installerPath
if ($sig.Status -ne 'Valid') { throw "Invalid signature: $($sig.Status)" }

# Intel DCH Graphics installer: pass -s only (avoid --overwrite/--report if ExitCode 1007 occurs)
$p = Start-Process -FilePath $installerPath -ArgumentList "-s" -PassThru -Wait
```
Delete the temporary installer after verifying `Win32_VideoController` / `Win32_PnPSignedDriver` reports the updated `DriverVersion` and `Status = OK`.

---

## 8. Process, Service & Gaming Reference (What It Does & Removal Impact)

Use these reference notes alongside open-ended discovery so every option presented to the user explains **what it does** and **what happens if removed/disabled**:

### Microsoft, Chrome & Vendor Targets (Targeted + General Scan)
| Target | What It Does | Impact If Disabled / Removed |
| :--- | :--- | :--- |
| `WidgetService` / `MicrosoftStartFeedProvider` / `msedgewebview2` (Widgets) | Renders Win 11 Taskbar Widgets and MSN news/weather feeds in RAM (~150–250 MB). | Taskbar Widgets board is removed/disabled; desktop and Edge browser are unaffected. |
| `edgeupdate` / `StartupBoostEnabled` / `BackgroundModeEnabled` | Pre-loads Microsoft Edge at sign-in and polls for Edge updates in the background. | Edge launches slightly slower cold, and updates when opened instead of in the background. |
| `GoogleUpdater*` / `RunPlatformExperienceHelper_*` | Chrome/Google background auto-update polling and telemetry tasks. | Chrome still updates when opened or via `chrome://settings/help`; stops background polling. |
| `MapsBroker` / `MapsToastTask` | Downloads and maintains offline maps for the Windows Maps app. | Offline Windows Maps sync stops; online maps in browsers work normally. |
| `lfsvc` (Geolocation Service) | Provides Wi-Fi/IP approximate location to Windows Store/desktop apps. | Windows Weather/Maps/Find My Device lose automatic location unless re-enabled. |
| `WSearch` (Windows Search) | Indexes local files for fast Start Menu and File Explorer searches. | Start/Explorer file searches become slower (keep `Auto` unless using a 3rd-party tool like Everything). |
| `DiagTrack` / `CEIP` (`Consolidator`, `UsbCeip`) / `Compatibility Appraiser` / `SoftLanding*` | Windows telemetry, diagnostics, and feature/promo suggestions. | Stops diagnostic uploads and OS suggestions with no impact on apps or stability. |
| `Intel Telemetry 3` / `NvTmRep_CrashReport*` / `NvDriverUpdateCheckDaily` | Intel/NVIDIA crash reporting and daily driver update polling. | GPU drivers keep working; you check/update drivers manually when desired. |
| `Office*` update tasks / `ClickToRunSvc` | Polls for Microsoft 365/Office updates on a schedule. | Set `ClickToRunSvc` to `Manual` and disable polling tasks if you prefer updating Office manually from File → Account. |
| **Core OS (Never Remove)** | `svchost.exe`, `dwm.exe`, `explorer.exe`, `StartMenuExperienceHost`, `ShellExperienceHost`, `RuntimeBroker`, `TextInputHost`, `WinDefend`, `MDCoreSvc` | Disabling or killing these breaks desktop shell, input, or Windows security. |

### Gaming Distinctions (Never Break What Your Games Use)
- **Play PC Game Pass / Xbox App / Microsoft Store games → DO NOT REMOVE:**
  - `GamingServices`, `GamingServicesNet`, `Microsoft.GamingApp`, `XboxService`, `XblAuthManager`, `XblGameSave`, `XboxNetApiSvc`, `Microsoft.XboxIdentityProvider`, `Microsoft.XboxGamingOverlay`. Removing these breaks Game Pass launches, Xbox Live sign-in, and cloud saves.
- **Play Steam / Epic / Riot / Standalone games only (do NOT use Xbox/Game Pass):**
  - Even though you play games, unused Xbox/Game Pass items (`XboxService`, `XblGameSaveTask`, Game Bar) are **safe** to set to `Manual` or disable—Steam, CS2, PUBG, and Epic titles do not require them.
- **Keep for Controllers, Anti-Cheat & Hardware:**
  - `GameInputRedistService`: Keep if you use gamepads/controllers on Windows.
  - Anti-cheat services (`vgc` / Riot Vanguard, `EasyAntiCheat`, `BattlEye`): Never disable while playing games that require them.
  - GPU & peripheral agents (`NVDisplay.ContainerLocalSystem`, `logioptionsplus_agent`, Synapse, iCUE): Keep if you rely on driver overlays, custom mouse/keyboard mappings, or per-game DPI profiles (unless saved to onboard device memory).

---

## 9. Space Beyond the Basic Caches — Owning Tool or Owning App

`audit_gaps.ps1` and `audit_worktrees.ps1` report space the Module 1 cache cleanup does not cover. Remove it with the tool that owns it, never with a blind `Remove-Item -Recurse` (only exception: `dev_caches.ps1 -Clean` / `-CleanDeps` for the rebuildable caches, build outputs and dependency folders it lists, §2). Run one command at a time and re-measure after each.

| Item | Command (owning tool) | Notes |
| :--- | :--- | :--- |
| Android system images not used by an AVD | `sdkmanager --uninstall "system-images;android-34;google_apis;x86_64"` | Keep images flagged `USED_BY_AVD`. |
| Android Virtual Devices | `avdmanager delete avd -n <name>` | Or Android Studio > Device Manager. |
| Old Android NDK versions | `sdkmanager --uninstall "ndk;<version>"` | Keep the version in the project's `ndkVersion`. |
| Gradle caches, per-version caches and wrapper distributions (`~\.gradle\caches`, `~\.gradle\wrapper\dists`) | Through the `dev_caches.ps1` row (§2), not here | `audit_gaps.ps1` Gradle rows are the same space: show it once. |
| Docker images, build cache, volumes | `docker system df`, then `docker image prune -a`, `docker builder prune` | `docker volume prune` deletes data: ask separately. |
| WSL distro disks (`ext4.vhdx`) | Inside the distro clean first, then `wsl --shutdown` and `Optimize-VHD -Path <vhdx> -Mode Full` (Hyper-V module, elevated) or `diskpart` `compact vdisk` | Never delete a `.vhdx`; `wsl --unregister <distro>` deletes the distro and is a separate, explicit decision. |
| Ollama models | `ollama list`, then `ollama rm <model>` | |
| LM Studio / Hugging Face models | LM Studio > My Models; `huggingface-cli delete-cache` | |
| Node versions (nvm-windows) | `nvm list`, then `nvm uninstall <version>` | |
| Python versions (pyenv-win) | `pyenv versions`, then `pyenv uninstall <version>` | |
| Rust toolchains | `rustup toolchain list`, then `rustup toolchain uninstall <name>` | |
| npm / pnpm / Yarn caches | `npm cache clean --force`, `pnpm store prune`, `yarn cache clean` | |
| NuGet caches | `dotnet nuget locals all --clear` | |
| Playwright browsers | `npx playwright uninstall --all` | Re-download on next test run. |
| VS Code-family orphaned `workspaceStorage` | Report-only: the editor has no cleanup command | `ORPHANED(n)` = project folder no longer exists. |
| Claude desktop `vm_bundles` | Claude app > quit, then the app re-creates what it needs | Report-only unless the user asks. |

**Owning app (the user operates it):** Teams (Settings > clear cache / sign out), Slack (Help > Troubleshooting > Clear Cache), WhatsApp / Telegram (Storage usage), Zoom recordings, Outlook offline mail (`.ost`: reduce *Download email for the past* in Account Settings), OneDrive (Free up space / Files On-Demand), iTunes / Apple Devices backups (app > Manage backups).

**Report-only / never offered:** AI agent conversation history (`.claude\projects`, `.codex\sessions`, …), personal files, browser profiles, folders the scan could not read, and anything `DIRTY`, `LOCKED` or running.

### Git Worktrees

```powershell
git -C <main repo> worktree list
git -C <main repo> worktree remove <worktree path>   # refuses if it has uncommitted changes; never add --force
git -C <main repo> worktree prune                    # clears records whose folder is already gone
git -C <main repo> branch -d <branch>                # optional, only for MERGED branches the user approves
```

Offer only worktrees flagged `MERGED`, `UPSTREAM_GONE` or `STALE` that are not `DIRTY` or `LOCKED`. `UNPUSHED(n)` means local commits exist only there: warn before removal.

### Coverage

The `COVERAGE` section lists large folders under `%APPDATA%`, `%LOCALAPPDATA%` and the user profile that no rule explains. Name the probable owner (installed app match), suggest that app's own cleanup, and never delete them directly.

---

## 10. App Updates & Project Dependency Updates

### App updates and uninstall (winget)
```powershell
winget upgrade                                    # list available updates
winget upgrade --id <Id> -e                       # update one app (preferred: one by one)
winget upgrade --all --include-unknown            # only on explicit request
winget list --name "<app>"                        # find the Id of an installed app
winget uninstall --id <Id> -e                     # uninstall an approved UNUSED app
```
Store apps: Microsoft Store > Library > Get updates. Apps winget does not manage update from their own Help/About menu.

### Built-in & shell tools
| Tool | How it updates |
| :--- | :--- |
| Windows, cmd, Windows PowerShell 5.1, OpenSSH client | Settings > Windows Update (5.1 is final; new features only in PowerShell 7) |
| PowerShell 7 | `winget upgrade --id Microsoft.PowerShell -e` |
| Windows Terminal | Microsoft Store > Library (or `winget upgrade --id Microsoft.WindowsTerminal -e`) |
| winget (App Installer) | Microsoft Store > Library > App Installer |
| WSL | `wsl --update` |
| Git for Windows | `git update-git-for-windows` or `winget upgrade --id Git.Git -e` |

"Latest" comes from each project's GitHub release; the Store can roll a new Terminal or App Installer out a few days later.

### Project dependency updates (after the opt-in scan)
Never update without the user's approval for that project. Suggest a clean branch first (`git switch -c chore/deps-update`), then:

| Ecosystem | Safe (within range) | Major versions (one at a time, read the changelog) |
| :--- | :--- | :--- |
| npm / pnpm / yarn | `npm update` / `pnpm update` / `yarn upgrade` | `npm install <pkg>@latest` |
| Gradle wrapper | `gradlew wrapper --gradle-version <v>` | Check the AGP / Kotlin compatibility table first |
| Python (venv) | `pip install -U <pkg>` inside the venv, then refresh `requirements.txt` | |
| .NET / NuGet | `dotnet add package <pkg>` (latest) | Check target framework support |
| Go | `go get -u ./... && go mod tidy` | |
| Rust | `cargo update` | Edit `Cargo.toml` for majors |
| Dart / Flutter | `flutter pub upgrade` | `flutter pub upgrade --major-versions` |
| Ruby | `bundle update <gem>` | |

After updating: build and run the project's tests, and leave committing to the user.
