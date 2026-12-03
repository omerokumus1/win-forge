# Changelog

All notable changes to `win-forge` are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/) as defined in [FORGE_SPEC.md](./FORGE_SPEC.md) Section 8.

## [1.4.1] - 2026-12-03

Follows FORGE_SPEC v1.4.0.

### Changed
- README: link to [mac-forge](https://github.com/omerokumus1/mac-forge) for macOS cleanup near the top.
- `SKILL.md`: Related line linking mac-forge for macOS cleanup.

### Fixed
- `future_development.md`: current release is v1.4.0, and `audit_caches.ps1` (1.4.0) is listed under Disk Cleanup.

## [1.4.0] - 2026-12-03

Follows FORGE_SPEC v1.4.0.

### Added
- `audit_caches.ps1`: lists `%LOCALAPPDATA%` cache folders of 50 MB or more that no other step cleans (`Cache`, `Code Cache`, `GPUCache`, `cache2`, shader caches, `<app>-updater` downloads, `Spotify\Storage`) with the cost of rebuilding each; `-Clean -Name <names>` removes the folders the user picked (`rd /s /q`, read-only files made writable with `attrib -r` and retried, the Recycle Bin as fallback, `PERMISSION_NEEDED` otherwise). Skips Windows-managed folders (`Microsoft\*` except Edge, `Packages`, `Programs`, `Temp`), the user's keep list `%LOCALAPPDATA%\win-forge\cache_whitelist.txt` (`KEPT`), caches of running apps (`RUNNING`) and folders `audit_disk.ps1`, `audit_gaps.ps1` and `dev_caches.ps1` already own; `pypoetry` is skipped because its cache folder also holds Poetry's virtualenvs.
- Phase 2: cache leftovers are a 🟡 row with a per-folder table.

### Changed
- `FORGE_SPEC.md` 1.4.0: engine leftovers (large caches the cleanup engine keeps) should be listed as a conditional row.

## [1.3.0] - 2026-12-03

Follows FORGE_SPEC v1.3.0.

### Added
- `dev_caches.ps1`: lists Gradle caches, wrappers, daemons and JDKs, the Kotlin daemon folder, Android build caches, Visual Studio `ComponentModelCache`, the NuGet HTTP cache, cache folders of old Android Studio / JetBrains versions, git-ignored build folders in git projects (incl. .NET `bin`/`obj`) and project dependencies (`node_modules`, `Pods`), with totals per group; `-Clean` removes caches and build outputs, `-CleanDeps` removes dependencies (stops Gradle daemons first, skips projects a running process uses, removes with `rd /s /q` so links are never followed, retries once, logs each removal).
- `dev_ports.ps1`: lists development servers and databases listening on TCP ports with port, a short description of what each is, project folder and age; the agent asks before stopping, then `-Stop -All` or `-Stop -Id <pid>,...` stops them gracefully (`taskkill` without `/F`, `Stop-Service` for Windows services; bare `-Stop` refuses). Apps, IDE helpers and agent servers are never stopped.
- Both are always rows in the Phase 2 action table when they find something, marked safe and recommended.
- `ELEVATION_NEEDED: <layer>` lines when an audit runs without admin (`audit_system.ps1`: system-wide Scheduled Tasks; `audit_disk.ps1`: other users' Recycle Bins and protected folder sizes; `audit_apps.ps1`: Prefetch). The skill tells the user what UAC will ask and offers an elevated re-run; a layer is reported incomplete only if the user declines. `audit_system.ps1` also shows the Settings > Apps > Startup state (`StartupApproved\StartupFolder`) for Startup folder items.
- `lib_roots.ps1`: project scans (`audit_worktrees.ps1`, `dev_caches.ps1`, `audit_projects.ps1 -List`) find projects in any top-level profile folder, not only a fixed list of folder names; roots outside that list are shown as `[EXTRA_ROOT]` on the `scanned:` line.
- Change log: changes made by scripts are appended to `%LOCALAPPDATA%\win-forge\changes.log` with a revert hint.

### Changed
- Removal rule: a direct delete is allowed for the rebuildable caches, build outputs and dependency folders that `dev_caches.ps1` lists.
- `audit_gaps.ps1` Gradle rows now point to `dev_caches.ps1`, so the same space is shown once.
- `FORGE_SPEC.md` 1.3.0: developer caches, build outputs and dev servers are required checks on developer machines.

## [1.2.0] - 2026-12-03

### Added
- `audit_gaps.ps1`: developer, AI agent & IDE, office and personal space beyond the basic caches, with a coverage check for large unexplained folders. Personal folders show counts and sizes only.
- `audit_worktrees.ps1`: git worktrees left by people and AI agents with `MERGED` / `UPSTREAM_GONE` / `STALE` / `UNPUSHED` / `DIRTY` / `LOCKED` flags.
- `audit_apps.ps1`: installed app inventory with size, last-used hints (UserAssist, Prefetch when elevated), `UNUSED` flags and available updates from `winget`.
- `audit_apps.ps1` Built-in & Shell Tools section (Windows build, cmd, Windows PowerShell, PowerShell 7, Windows Terminal, winget, WSL, Git: installed vs latest) and pending non-driver Windows updates; `-Offline` skips all network checks.
- `audit_projects.ps1`: opt-in, read-only project dependency update scan (npm/pnpm/yarn, Gradle wrapper, Python venv, .NET/NuGet, Go, Rust, Dart/Flutter, Ruby).
- SKILL modules 7 (App Inventory & Updates) and 8 (Optional Project Dependency Scan); playbooks §9 (owning-tool removal, worktrees, coverage) and §10 (app and project dependency updates).

### Changed
- `FORGE_SPEC.md` 1.2.0 (built-in and shell tools and pending OS updates are part of the updates check); 1.1.0: nothing silently skipped, removal route order, never-offered items, opt-in modules, app updates in the report.
- Report section 2 adds a Beyond the Basic Caches table and a Coverage line; section 3 adds an Apps summary and App Updates table.

## [1.1.0] - 2026-12-03

### Added
- `FORGE_SPEC.md`: the shared contract for the forge skill family (win-forge, mac-forge).
- Phase 0 (Pre-Flight): OS build, architecture, elevation and sandbox detection before Phase 1.
- `metadata.version` and `metadata.forge_spec` in the `SKILL.md` frontmatter.
- `CHANGELOG.md` and an MIT `LICENSE`.
- README sections for versioning, the forge family and the license.

### Changed
- Elevation rule: the user picks between running an Admin terminal command themselves or letting the agent trigger the native UAC prompt. Passwords are never handled in chat.

## [1.0.0] - 2026-11-25

First complete release.

### Added
- Interactive 4-phase workflow: Read-Only Discovery, User Selection, One-by-One Execution & Verification, Final Re-Scan.
- Read-only audits: `audit_system.ps1` (OS, CPU/RAM, performance flags, GPU routing, 5 startup layers, Known Folders, Store apps), `audit_disk.ps1` (junction-safe sizing, caches) and `audit_drivers.ps1` (drivers, BIOS age, device errors, Windows Update drivers).
- Fixed 5-step Phase 1 plan and 3-section report with a Merged Numbered Action Table (`🟢 Safe` / `🟡 Conditional` / `🎮 Gaming`) and nested-bullet Already Clean list.
- Playbooks for disk cleanup, Known-Folder-safe OneDrive disable with VSS recovery, startup/service optimization, Win10/11 widget removal, power/dev/gaming/locale checks and driver updates.
- Phase 4 Disk Space and System Load delta tables with an iterative-process notice.
- Opening greeting, multilingual responses and X contact links.
- 9-module `future_development.md` roadmap.
