---
name: win-forge
description: >-
  Interactive Windows 10 and Windows 11 system audit, disk cleanup, startup/process
  de-bloating, OneDrive removal, dev/gaming tuning, and driver update workflow.
  Use when the user asks to clean up, speed up, audit disk space, inspect Task
  Manager/startup bloat, disable OneDrive safely, or check/update drivers on Windows.
  Also covers developer, AI agent/IDE and office/personal space, git worktrees,
  installed apps with unused detection, available app updates (winget),
  developer cache and build-output cleanup, stopping background dev servers,
  and an opt-in project dependency update scan.
metadata:
  version: 1.4.1
  forge_spec: 1.4.0
---

# Win-Forge (v1)

An interactive, step-by-step Windows 10 & Windows 11 optimization and cleanup skill.

> **Opening Greeting (translate into the user's language at the start of a session):** *"Hello, friend! I built this skill to help you clean up your PC and get the most out of your hardware—safely and on your own terms."*

## Core Execution Rules (Interactive & One-by-One)

1. **Never modify anything during initial discovery; always baseline disk, performance, and driver states first.** Before proposing or executing any changes, run [audit_system.ps1](./scripts/audit_system.ps1), [audit_disk.ps1](./scripts/audit_disk.ps1), [audit_gaps.ps1](./scripts/audit_gaps.ps1), [audit_worktrees.ps1](./scripts/audit_worktrees.ps1), [audit_apps.ps1](./scripts/audit_apps.ps1), [audit_drivers.ps1](./scripts/audit_drivers.ps1), [dev_caches.ps1](./scripts/dev_caches.ps1), [dev_ports.ps1](./scripts/dev_ports.ps1) and [audit_caches.ps1](./scripts/audit_caches.ps1) read-only (these three change nothing without a switch) to record current disk space, CPU/RAM load, power/performance flags, GPU routing, startup state, and pending driver updates.
2. **Present scannable findings with clear trade-offs.** Never dump dense prose paragraphs alongside a duplicate bottom list. Always organize Phase 1 output under these exact 3 numbered sections:
   - **1. System, Performance & Display State** — compact summary table (`OS & Power`, `CPU & RAM`, `Performance Flags`, `GPU Routing`, `SSD Health` with `🟢 Healthy` / `🟡 Review` / `🔴 Action Needed` tags).
   - **2. Storage & Caches** — clean `Storage Snapshot` table (`Folder / Cache`, `Size`, `Notes`—never an inline run-on line), then a **Beyond the Basic Caches** table from `audit_gaps.ps1` and `audit_worktrees.ps1` (`Area` (Developer / AI agents & IDE / Office / Personal / Worktrees), `Item`, `Size`, `How to remove`, `Flags`) and one **Coverage** line listing large folders no rule explains. Personal folders show only counts and sizes, never file names.
   - **3. Startups, Services, Apps & Drivers** — brief **Drivers & BIOS** status, a **Merged Numbered Action Table** (`#`, `Item`, `Size / RAM`, `What It Does`, `If Disabled / Removed`, `Tag` — `🟢 Safe` / `🟡 Conditional` / `🎮 Gaming`), **Already Clean / Protected** formatted as **nested bullets** (category header bullet + indented sub-bullets, never semicolon-separated inline text), an **Apps** summary from `audit_apps.ps1` (total apps, `UNUSED` apps and their size, top 5 largest, `NO_USAGE_DATA` count) with an **App Updates** table (`App`, `Installed`, `Available`, `How to update`) that also includes **Built-in & Shell Tools** rows with `UPDATE` (Windows build, PowerShell 7, Windows Terminal, winget, WSL, Git) and the count of **pending Windows updates** (non-driver), and `"Reply with the numbers to run (e.g., 1, 2)"`. When the user is a developer, end with one line offering the opt-in **Project Dependency Scan** (Module 8); never run it without a yes.
3. **Wait for user selection.** Let the user choose which numbered items to run.
4. **Execute one by one with verification.** Run **one approved task at a time**, verify its result (exit code, free space delta, registry/service/process state), report the outcome briefly, then proceed to the next item.
5. **Handle elevation on the user's terms.** Check if the shell is elevated (`IsAdmin`) and run user-scoped actions directly. For `HKLM`, `Service`, `cleanmgr`, `powercfg`, or driver installs, offer two routes and let the user pick:
   - **User runs it:** save a self-contained `.ps1` script to scratch/temp that verifies `IsAdmin` at the top, and give the exact one-line command to run from an Administrator PowerShell (`Win + X → Terminal (Admin)`). This suits users comfortable with a terminal.
   - **Agent runs it** (when the user says "you do it" or isn't comfortable with a terminal): launch the script elevated with `Start-Process powershell -Verb RunAs -Wait` so the native UAC prompt appears, log it with `Start-Transcript`, then read the transcript to verify.
   - Never ask for, read, or type a password in chat, and never attempt to bypass UAC. Each elevated step needs approval for that exact action. If `-Verb RunAs` fails or is unsupported (`InvalidOperationException` / non-interactive runner), fall back to "User runs it".
6. **Respond in the user's language.** This skill works in any language—automatically match the user's language and translate all audit summaries, 1-line explanations, removal impacts, and prompts naturally, while keeping exact Windows file paths, registry keys, service names, and process names intact for precision.

---

## Phase 0: Pre-Flight

Before Phase 1, detect and state in one line: OS edition and build (`Build >= 22000` = Windows 11), architecture, whether the shell is elevated (`IsAdmin`), and whether the host shell is sandboxed (writes outside the workspace denied). A sandboxed shell stays read-only: say so instead of reporting "nothing to clean".

---

## Phase 1: Read-Only Discovery

1. **Display the Fixed 5-Step Read-Only Analysis Plan (No Plan Designing Needed):** Open with the greeting (translated to the user's language), show this fixed 5-step plan, and immediately execute all read-only audits without modifying anything:
   - **Storage, Large Files & Caches:** Measure top-level drive usage (`robocopy /L /XJ`), `pagefile.sys` / `hiberfil.sys`, Recycle Bin, and cleanable dev/browser/system caches (`Temp`, `CrashDumps`, `.nuget`, `pip`, `npm`, `huggingface`, Chrome/Edge).
   - **Bloatware & Installed Apps:** Inventory optional/vendor Store apps (`Get-AppxPackage`) and safety-critical Known Folders (`Desktop`, `Documents`, `Pictures` OneDrive redirection check).
   - **Background Processes, CPU & RAM:** Snapshot live CPU load/clock, total process count, top RAM & CPU consumers, and targeted Microsoft/Chrome/vendor/gaming processes.
   - **All 5 Startup Layers & Services:** Audit `HKCU`/`HKLM`/`WOW6432Node` `Run` and Startup folders (with the `StartupApproved` on/off state that **Settings > Apps > Startup** and the **Task Manager Startup** tab show), Store startup tasks, non-Windows & telemetry Scheduled Tasks, and 3rd-party `Automatic` services (flagging orphaned binaries and MSIX-protected services).
   - **Performance Flags, GPU Routing, BIOS & Drivers:** Inspect `HAGS`, `GameMode`, `HVCI`, `DevMode`, SSD health/TRIM, active display-to-GPU routing, BIOS age, PnP device errors, and pending Windows Update drivers.
2. **Execute the Mandatory Pre-Flight Baseline (Zero Changes):** Run **all** read-only audits below and present only the scannable analysis results—do not take any action until the user decides what to do:

- **System, Performance State, Processes, Startups & Known Folders:** [audit_system.ps1](./scripts/audit_system.ps1)
- **Disk Space, Pagefile & Caches (Junction-Safe):** [audit_disk.ps1](./scripts/audit_disk.ps1)
- **Developer, AI Agent & IDE, Office and Personal Space + Coverage:** [audit_gaps.ps1](./scripts/audit_gaps.ps1)
- **Git Worktrees Left by People and AI Agents:** [audit_worktrees.ps1](./scripts/audit_worktrees.ps1)
- **Installed Apps, Unused Apps & App Updates (winget):** [audit_apps.ps1](./scripts/audit_apps.ps1)
- **Installed Drivers, BIOS Age, Device Errors & Windows Update Drivers:** [audit_drivers.ps1](./scripts/audit_drivers.ps1)
- **Developer Caches, Build Outputs & Dependencies (developer profile, list only):** [dev_caches.ps1](./scripts/dev_caches.ps1) lists in three groups: (1) caches: Gradle caches/wrappers/daemons/JDKs, the Kotlin daemon folder, Android build caches, Visual Studio `ComponentModelCache`, the NuGet HTTP cache (`v3-cache`), and the `%LOCALAPPDATA%` cache folders of old Android Studio / JetBrains versions (newest kept; settings in `%APPDATA%` never touched); (2) build outputs in git projects (`build`, `.next`, `dist`, `.expo`, `.gradle`, `.cxx`, .NET `bin`/`obj`, ...); (3) project dependencies (`node_modules`, `Pods`). Only git-ignored, untracked folders are listed, so committed or uncommitted source never is (`UNIGNORED` = report only); projects whose path appears in a running process's command line are flagged `RUNNING` and skipped. The Gradle rows of `audit_gaps.ps1` are covered by this row: show the space once, with the `dev_caches.ps1` route.
- **Background Dev Servers & Ports (developer profile, list only):** [dev_ports.ps1](./scripts/dev_ports.ps1) lists dev servers and databases listening on TCP ports (node, python, ruby, java, php, dotnet, redis, postgres, mysql, mongo, ...) with port, a short "what it is" (e.g. Next.js dev server, Node API, Redis, PostgreSQL), project folder and age, and flags `SERVICE(<name>)` for Windows services. Windows, apps, IDE helpers and agent servers are listed apart and never stopped.
- **Cache Leftovers (after `audit_disk.ps1`, list only):** [audit_caches.ps1](./scripts/audit_caches.ps1) lists cache folders in `%LOCALAPPDATA%` of 50 MB or more that no other step cleans (`Cache`, `Code Cache`, `GPUCache`, `cache2`, shader caches, `<app>-updater` downloads, `Spotify\Storage`, ...) with the cost of rebuilding each. It skips Windows-managed folders (`Microsoft\*` except Edge, `Packages`, `Programs`, `Temp`) and everything `audit_disk.ps1`, `audit_gaps.ps1` and `dev_caches.ps1` own, so the space is shown once. Flags: `REMOVABLE`, `KEPT(user whitelist)` (the user's `%LOCALAPPDATA%\win-forge\cache_whitelist.txt`), `RUNNING`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\dev_caches.ps1   # caches, build outputs, dependencies (list only)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\dev_ports.ps1    # dev servers / databases on TCP ports (list only)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\audit_caches.ps1 # after audit_disk.ps1: %LOCALAPPDATA% cache leftovers (list only)
```

**Project folders are found everywhere in the profile.** Every project scan (`audit_worktrees.ps1`, `dev_caches.ps1`, `audit_projects.ps1 -List`) uses [lib_roots.ps1](./scripts/lib_roots.ps1) when no `-Roots` are given: the usual project folders (`~\source`, `~\Documents`, `~\Projects`, AI agent worktree folders, `C:\dev`, `D:\Projects`, ...) and every top-level profile folder that holds a `.git` or a project manifest within 5 levels (e.g. `~\<name>\workspace`). Roots outside the usual list are marked `[EXTRA_ROOT]` on the `scanned:` line: name them in the report so the user knows they were included.

**Layers that need admin are never skipped silently.** When Phase 1 ran without elevation, the audits print `ELEVATION_NEEDED: <layer>` for what they could not read (system-wide Scheduled Tasks, other users' Recycle Bins and protected folder sizes, Prefetch last-used dates). Tell the user in one line what will happen ("Windows will show a UAC prompt asking to let PowerShell make changes; the re-run only reads") and offer the elevated re-run of that script via Rule 5: the user runs it from **Terminal (Admin)**, or the agent runs it with `Start-Process powershell -Verb RunAs -Wait` and a transcript ([playbooks.md §1](./references/playbooks.md#1-elevation-pattern)). Only if the user declines, report each such layer as **incomplete** in the findings.

Before recommending any action, verify the OS version (`Build >= 22000` = Windows 11, `< 22000` = Windows 10) and flag any safety risks (e.g., OneDrive Known Folder Move active, or Windows Update actively locking `SoftwareDistribution\Download`). Combine **targeted checks** for known bloat/updaters (Microsoft telemetry/Widgets/OneDrive/Edge/Maps/Geolocation/Office polling, Chrome/Google updaters, Intel/NVIDIA telemetry/updaters, gaming services) with **open-ended discovery** across all running processes, 5 startup layers, and installed apps so unknown bloat is never missed. Note that running Phase 1 elevated (`IsAdmin: True`) also reveals system-wide Scheduled Tasks (e.g. `\Intel\*`, `\GoogleSystem\*`) and multi-SID `$Recycle.Bin` usage hidden from non-admin scans.

---

## Phase 2 & 3: Action Modules (Execute One by One)

Use the exact verified commands and OS-specific branches in [playbooks.md](./references/playbooks.md) for each approved item.

**Removal route (in this order):** the owning tool's own command first (`sdkmanager`, `avdmanager`, `docker`, `wsl`, `ollama`, `nvm`, `pyenv`, `rustup`, `npm`/`pnpm`/`yarn`, `dotnet nuget locals`, `winget uninstall`, `git worktree remove`), then the owning app's own settings (the user operates it, e.g. Teams/Slack/WhatsApp cache, Outlook offline mail), else report-only; never a blind `Remove-Item -Recurse`. Cache folders listed in Module 1 may be cleared directly. **One more exception:** rebuildable developer caches, git-ignored project build outputs and dependency folders (`node_modules`, `Pods`) listed by `dev_caches.ps1` are removed with `dev_caches.ps1 -Clean` / `-CleanDeps` (direct delete, logged), because they regrow on the next build or install. The same applies to the `%LOCALAPPDATA%` cache folders `audit_caches.ps1` lists as `REMOVABLE`, removed with `audit_caches.ps1 -Clean -Name <names>` after the user picks them; what cannot be deleted directly goes to the Recycle Bin. **Never offered for removal:** AI agent conversation history, personal files (Documents, Pictures, Videos, Music, Downloads content — show counts and sizes only), browser profiles and logins, folders the scan could not read, and anything flagged `DIRTY`, `LOCKED` or currently running.

1. **Disk & Cache Cleanup**
   - Clear User `Temp` (skip locked files), `CrashDumps`, `.nuget\packages`, Chrome/Edge `Cache` folders only (never cookies/logins), and Recycle Bin.
   - **Cache leftovers:** when `audit_caches.ps1` lists `REMOVABLE` folders (app, browser, GPU shader and dev tool caches and pending app update downloads no other step cleans), they are one 🟡 row with a `Folder | Size | Cost of rebuilding` table; the user picks, then run `audit_caches.ps1 -Clean -Name "<name>,<name>"` (names exactly as listed; no `all`). Never `KEPT(user whitelist)` or `RUNNING` rows; `PERMISSION_NEEDED` means files are in use or access is denied: the user closes the owning app and re-runs, or deletes the folder in File Explorer.
   - Enable **Storage Sense** (`StoragePolicy\01 = 1`).
   - Check `UsoSvc` / recent timestamps before touching `C:\Windows\SoftwareDistribution\Download`; if locked by an active Windows Update download, skip and advise cleaning after restart.
   - Clean `C:\Windows.old`, `Update Cleanup`, and `Temporary Setup Files` safely via `cleanmgr.exe /sagerun:99` (`VolumeCaches` `StateFlags0099 = 2`).
   - Move large folders/games from `C:` to a secondary drive (`D:`) via `robocopy` + directory junction (`mklink /J`) when requested.
   - **Developer caches & build outputs:** when `dev_caches.ps1` found groups 1–2, they are always a row in the action table (`🟢 Safe`, part of the recommended set). On approval run `dev_caches.ps1 -Clean` (stops Gradle daemons first and skips the Gradle/Kotlin rows if they keep running, skips `RUNNING` projects and a running Visual Studio's cache), then re-run it to show the totals at 0 (items still in use show as `partly removed`).
   - **Project dependencies:** when group 3 found anything, it is always a separate row (`🟡 Conditional`: each project needs `npm install` / `pnpm install` / `yarn` / `pod install` again, minutes and network). On approval run `dev_caches.ps1 -CleanDeps`. `.nuget\packages` stays with Module 1 / `dotnet nuget locals`.

2. **OneDrive Full Disable (Known-Folder-Safe)**
   - **MANDATORY PRE-CHECK:** Inspect `HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders` (`Desktop`, `Personal`, `My Pictures`) **before** deleting `OneDrive`.
   - If redirected into `OneDrive\`, migrate local files out and repoint both `User Shell Folders` and `Shell Folders` to local paths (`C:\Users\<user>\Desktop`, `Documents`, `Pictures`) **first**.
   - Stop `OneDrive`, remove its `HKCU\...\Run` entry, disable its 3 Scheduled Tasks, and set `HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive\DisableFileSyncNGSC = 1`.
   - *(Emergency recovery reference in `playbooks.md`: VSS `vssadmin` + `mklink /d` + `robocopy`.)*

3. **Startup, Background Process & Service Optimization**
   - Audit all 5 layers: `HKCU/HKLM\...\Run`, Startup folders, Store `AppModel\SystemAppData` (`State = 1` disables), Scheduled Tasks (e.g., `\PowerToys\Autorun for <user>`), and Services.
   - Disable Edge `StartupBoostEnabled` & `BackgroundModeEnabled` via `HKLM:\SOFTWARE\Policies\Microsoft\Edge`.
   - Set on-demand third-party services to `Manual` (or `Disabled` if they self-revert to `Automatic` on reboot, such as `PCManager Service Store`).
   - **Background dev servers:** when `dev_ports.ps1` found `DEV` rows, they are always a row in the action table (`🟢 Safe`, recommended). **Before stopping anything, show a short table — `Port`, `What it is` (from the script), `Project`, `Running for` — and ask which to stop** (all, or by port). Only after the user answers run `dev_ports.ps1 -Stop -All` or `-Stop -Id <pid>,<pid>` (bare `-Stop` refuses, exit code 2): `taskkill /PID` without `/F` (a close request) with a 10 s wait; never `Stop-Process`, never `/F`. Console servers usually refuse a close request: the script then reports `still running`, and the user stops it with `Ctrl+C` in its terminal. `SERVICE(<name>)` rows are stopped with `Stop-Service` (elevated; otherwise give the exact command for **Terminal (Admin)**); the startup type stays as it is, so say it starts again at boot if it is `Automatic`. Before stopping, name any server another running process depends on (e.g. a database a running API uses), and say that a stopped API whose `dist` was cleaned needs a rebuild before it starts again. The agent's own process chain and servers an agent or app started directly (MCP servers, language servers) are never `DEV`.

4. **Taskbar & UI Cleanup (Win 10 vs. Win 11)**
   - **Windows 10** (`Build < 22000`): Set `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds\EnableFeeds = 0` (News and interests / weather widget).
   - **Windows 11** (`Build >= 22000`): Set `HKLM:\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests = 0` (Widgets). On newer Win 11 builds where `Dsh` / `TaskbarDa` registry writes throw `UnauthorizedAccessException` even as Admin, remove `Microsoft.WidgetsPlatformRuntime`, `Microsoft.StartExperiencesApp`, and `MicrosoftWindows.Client.WebExperience` via `Remove-AppxPackage` (if approved) or toggle Widgets off in Settings.
   - Restart `explorer.exe` to apply immediately.

5. **Dev, Gaming, Power & Locale Checks**
   - **Power & Hibernation:** Check `powercfg /query SCHEME_CURRENT SUB_SLEEP HIBERNATEIDLE` (AC vs. DC timeouts) and `hiberfil.sys` / Fast Startup trade-offs; activate Ultimate Performance (`powercfg -duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61`) if requested.
   - **Dev & Gaming Safety Distinctions:** Add Windows Defender exclusions for project `Workspace` and IDE paths; enable Developer Mode; check external display GPU routing when gaming. **Never remove gaming components the user's games depend on** (keep `GamingServices`, `XboxService`, `XblGameSave`, `Microsoft.GamingApp`, `XboxIdentityProvider` for PC Game Pass / Microsoft Store games; keep `GameInputRedistService` for controllers; keep anti-cheats like `vgc`, `EasyAntiCheat`, `BattlEye`; keep GPU/peripheral suites if used). **Conversely, even if the user plays games**, unused gaming services (e.g., Xbox/Game Pass services when the user only plays Steam/Epic/Riot titles) are safe to manualize or remove. Always disclose HVCI (Memory Integrity) security vs. FPS/anti-cheat trade-offs before toggling.
   - **Language & Locale Safety:** Audit `WinSystemLocale`, `WinUserLanguageList`, and `HKCU:\Control Panel\International` (`LocaleName`) before Display Language changes so Regional Format (`d.MM.yyyy`, `,` decimal) and non-Unicode apps don't unexpectedly change.

6. **Driver Audit & Update**
   - Compare `Win32_PnPSignedDriver` versions and `Microsoft.Update.Session` (`IsInstalled=0 and Type='Driver'`) against OEM/vendor releases.
   - Verify `Get-AuthenticodeSignature` (`Status -eq 'Valid'`) on any downloaded installer before running.
   - For Intel Graphics DCH packages (`gfx_win_101*.exe`), use `-s` only (extra flags like `--overwrite`/`--report` can fail with `ExitCode 1007` / `ERROR_BAD_COMMAND`). Delete temporary installers after verification.

7. **App Inventory, Unused Apps & App Updates**
   - From `audit_apps.ps1`: offer `UNUSED` apps one by one for uninstall via `winget uninstall --id <Id> -e` (find the Id with `winget list --name "<app>"`) or **Settings > Apps > Installed apps**. `NO_USAGE_DATA` means unknown, not unused: ask the user before suggesting removal.
   - Built-in tools: cmd and Windows PowerShell 5.1 update only through Windows Update; PowerShell 7, Windows Terminal, winget, WSL and Git use the command in the row (`winget upgrade`, Microsoft Store, `wsl --update`, `git update-git-for-windows`). Pending Windows updates install from **Settings > Windows Update** (never trigger an install or restart unasked).
   - Offer updates one by one (`winget upgrade --id <Id> -e`), or all at once only on explicit request (`winget upgrade --all`). Store apps update from **Microsoft Store > Library**.
   - Never uninstall Microsoft-published system components, drivers' companion apps the user relies on, or gaming components listed in Module 5.

8. **Optional Project Dependency Scan (opt-in)**
   - Offer it in one line; run nothing until the user says yes. Then run `audit_projects.ps1 -List` (no network), let the user pick projects by number, and run `audit_projects.ps1 <path> ...` (uses the package registries, read-only).
   - Report per project: outdated counts (`MAJOR` / `MINOR` / `IN_RANGE`), the top rows, and the Gradle wrapper / NuGet / Python state. Updating is a separate, per-project decision; follow playbooks §10 and never edit a project without approval.

---

## Phase 4: Final Re-Scan & Iterative Tracking

1. **Final Post-Action Re-Scan:** After all approved tasks finish, run [audit_system.ps1](./scripts/audit_system.ps1), [audit_disk.ps1](./scripts/audit_disk.ps1) and [audit_caches.ps1](./scripts/audit_caches.ps1) (plus [audit_drivers.ps1](./scripts/audit_drivers.ps1) if drivers were updated) **one last time** and summarize the before-vs-after delta using these two lightweight tables (keep cells crisp and numeric—no dates):
   - **1. Disk Space** (`Drive` | `Before` | `Now` | `Gained`) — fixed drives only (e.g., `C: (SSD)`, `D: (HDD)`).
   - **2. System Load** (`Metric` | `Before` | `Now` | `Change`) — rows for `Processes`, `RAM Used`, `Startup Apps (Run)` (numeric counts), `Background Bloat` (brief list → `Removed / Disabled / Manual`), and `Drivers Updated` (if any).
2. **Iterative-Process Notice:** Always conclude with a brief reminder that Windows optimization is **an iterative process**—Windows Updates, Store updates, and newly installed apps can re-enable features (e.g., `HVCI`), revert services, or add new background updaters—so the user should actively track changes and re-run `win-forge` periodically.

---

## Related

For macOS cleanup: [mac-forge](https://github.com/omerokumus1/mac-forge). Both follow [FORGE_SPEC.md](./FORGE_SPEC.md).

## Contributing

Contributions and feedback are welcome: open an issue or a pull request.

## Contact

- **GitHub**: [@omerokumus1](https://github.com/omerokumus1)
- **LinkedIn**: [Ömer Faruk Okumuş](https://www.linkedin.com/in/omerokumus1/)
- **X (Twitter)**: [@omerokumusx](https://x.com/omerokumusx) · [@omerokumusx_tr](https://x.com/omerokumusx_tr)
