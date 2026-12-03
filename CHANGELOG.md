# Changelog

All notable changes to `win-forge` are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/) as defined in [FORGE_SPEC.md](./FORGE_SPEC.md) Section 8.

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
