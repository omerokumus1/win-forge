# Changelog

All notable changes to `win-forge` are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/) as defined in [FORGE_SPEC.md](./FORGE_SPEC.md) Section 8.

## [1.3.0] - 2026-12-03

Follows FORGE_SPEC v1.3.0.

### Added
- `dev_caches.ps1`: lists Gradle caches, wrappers, daemons and JDKs, the Kotlin daemon folder, Android build caches, Visual Studio `ComponentModelCache`, the NuGet HTTP cache and git-ignored build folders in git projects (incl. .NET `bin`/`obj`); `-Clean` removes them (stops Gradle daemons first, skips projects a running process uses, removes with `rd /s /q` so links are never followed, logs each removal).
- `dev_ports.ps1`: lists development servers and databases listening on TCP ports with project folder and age; `-Stop [-Id <pid>,...]` stops them gracefully (`taskkill` without `/F`, `Stop-Service` for Windows services). Apps, IDE helpers and agent servers are never stopped.
- Both are always rows in the Phase 2 action table when they find something, marked safe and recommended.
- Change log: changes made by scripts are appended to `%LOCALAPPDATA%\win-forge\changes.log` with a revert hint.

### Changed
- Removal rule: a direct delete is allowed for the rebuildable caches and build outputs that `dev_caches.ps1` lists.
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
