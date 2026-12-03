# FORGE_SPEC (`v1.4.0`)

The shared contract for the **forge** family of agent skills: [win-forge](https://github.com/omerokumus1/win-forge) (Windows 10/11) and [mac-forge](https://github.com/omerokumus1/mac-forge) (macOS). Each skill lives in its own repository and keeps a copy of this file at its root. A skill declares which spec version it follows in its `SKILL.md` frontmatter (`metadata.forge_spec`).

This spec defines **how** a forge skill behaves and reports. **What** it checks and changes is platform-specific and lives in each skill's `SKILL.md`, `scripts/` and `references/playbooks.md`.

The key words **MUST**, **SHOULD** and **MAY** are used as in RFC 2119.

---

## 1. Philosophy

1. **Read before you change.** Nothing is modified until the user has seen a read-only baseline and picked what to run.
2. **The user decides, one item at a time.** No blind all-in-one presets. Every change is chosen by number, run alone, verified, and reported before the next one starts.
3. **Scripts measure, the agent explains.** Audit scripts produce raw, deterministic facts in English. The agent reads them against the user's hardware and habits, explains trade-offs, and tailors the plan.
4. **Optimization is iterative.** OS updates, store/app updates and new installs undo changes and add new background work, so a forge skill is built to be re-run and compared against its last run.

---

## 2. Repository Layout

Every forge repository MUST have this structure, with the repo root being the skill folder so `git clone <repo> <skills-dir>/<name>` installs it:

```text
<name>-forge/
├── SKILL.md                  # Agent instructions: rules, phases, modules (required)
├── README.md                 # Overview, safety model, install, usage, credits (required)
├── FORGE_SPEC.md             # Copy of this spec (required)
├── CHANGELOG.md              # Release history (required)
├── LICENSE                   # Open-source license (required)
├── future_development.md     # 9-module roadmap (required)
├── references/
│   └── playbooks.md          # Verified execution commands per module (required)
└── scripts/
    ├── audit_*.{ps1,sh}      # Read-only audit scripts (at least system + disk)
    └── dev_*.{ps1,sh}        # Developer caches and dev servers: list by default, act only with a flag
```

---

## 3. `SKILL.md` Contract

### 3.1 Frontmatter

```yaml
---
name: <name>-forge
description: >-
  <One paragraph: platform, what it audits/cleans, and trigger phrases such as
  "clean up", "speed up", "audit disk space", "startup bloat".>
metadata:
  version: 1.0.0          # skill version (Section 8)
  forge_spec: 1.0.0       # spec version this skill follows
---
```

### 3.2 Header & Greeting

- The title MUST be `# <Name>-Forge (vMAJOR)`, e.g. `# Mac-Forge (v1)`.
- The skill MUST open each session with the shared greeting, translated into the user's language:
  > *"Hello, friend! I built this skill to help you clean up your <PC / Mac> and get the most out of your hardware—safely and on your own terms."*

### 3.3 Core Execution Rules

Every forge skill MUST include these six rules, adapted to its platform's tools:

1. **Baseline first.** Run all read-only audit scripts before proposing anything.
2. **Scannable findings.** Report in the fixed 3-section format (Section 5). Never dense prose plus a duplicate list.
3. **Wait for selection.** Let the user choose numbered items.
4. **One by one with verification.** Run one approved item, verify it (exit code, space delta, resulting state), report, then continue.
5. **Elevation on the user's terms.** See Section 6.
6. **User's language.** Translate summaries, explanations and prompts. Keep paths, registry keys, service/`launchd` labels, process names and commands verbatim.

---

## 4. The Four Phases

| Phase | Name | Changes anything? | Output |
|---|---|---|---|
| 0 | Pre-Flight | Only engine updates (Section 4.0) | One line: versions, admin/sandbox state |
| 1 | Read-Only Discovery | No | Fixed 5-step plan, then audit results |
| 2 | User Selection | No | 3-section report (Section 5) |
| 3 | One-by-One Execution & Verification | Yes, approved items only | Per-item result line |
| 4 | Final Re-Scan & Iterative Tracking | No | Delta tables + iterative notice |

### 4.0 Pre-Flight

- Detect OS version/build and architecture, and branch on them explicitly.
- Detect whether the shell is elevated and whether it is sandboxed (writes outside the workspace denied). A sandboxed shell MUST stay read-only and say so instead of reporting "nothing to clean".
- If the skill depends on an external engine (e.g. Mole for mac-forge), check its version against the latest **stable** release and update it when a newer one exists. A failed or offline update MUST NOT block the run; continue with the installed version and say so. After an update, re-check the flags the skill relies on via the engine's `--help`.

### 4.1 Phase 1 — Read-Only Discovery

- Show a **fixed 5-step analysis plan** (no plan designing), then run every audit script immediately. The five steps SHOULD cover:
  1. Storage, large files & caches
  2. Installed apps & bloatware
  3. Background processes, CPU, RAM & GPU
  4. All startup layers & services
  5. Performance/power flags, security state & drivers/updates
- Combine **targeted checks** (known bloat, updaters, telemetry) with **open-ended discovery** (all running processes, all startup layers) so unknown bloat is still surfaced.
- **Nothing silently skipped.** Beyond what the cleanup engine covers, audits SHOULD cover the space and apps of three user profiles, detected from what is installed: **personal** (downloads, media, device backups, photos, cloud sync), **office** (mail, chat and meeting apps) and **developer** (emulators, SDKs, toolchain versions, containers, git worktrees, **AI agent and IDE data**). A **coverage** list SHOULD name large folders no rule explains, so the user can say what they are.
- **Apps and updates.** The app inventory SHOULD show each removable app's size, data size, last-used date when the OS records one, an unused flag, and available updates with the command or place to update. **Built-in and shell tools** (the OS's own terminal and shells, the platform's command-line tools, package managers and git) MUST be listed with their installed version and how they update; tools that ship with the OS update only through an OS update, so pending OS updates MUST be shown too.
- **Developer leftovers and dev servers.** On a developer machine the audits MUST list (a) rebuildable developer caches the engine leaves or keeps (build-tool caches and wrappers, IDE build data such as Xcode DerivedData or Android/Gradle caches, package-manager download caches) and git-ignored build output folders inside git projects, and (b) development servers and databases listening on network ports, with project folder and age. Both MUST appear as rows in the action table whenever they found something, marked safe and part of the recommended set. Project dependency folders (`node_modules`, `Pods`, ...) MUST be listed too, as a separate conditional row (they re-download). Before stopping any server the agent MUST show each one's port, a short description of what it is, and its project, and ask which to stop. Git-tracked or not-ignored folders and projects with a running process are never listed for removal; apps, IDE helpers and agent servers are never stopped.
- **Projects anywhere.** Scans of the user's projects (worktrees, build outputs, dependencies, dependency updates) MUST find projects anywhere in the user's home folder (any top-level folder holding a repository or project manifest within a few levels), not only in the cleanup engine's configured paths or a fixed list of folder names. Project folders the engine's configuration misses SHOULD be reported so the user can add them.
- **Startup layers are never skipped for lack of permission.** When a startup layer needs a permission or admin rights (macOS Automation for Login Items, `sfltool dumpbtm`; Windows elevation for system-wide Scheduled Tasks), the agent MUST tell the user what will be asked and request it, and say the layer is incomplete only if the user declines.
- Personal folders are reported as counts, types, ages and sizes, never file names.
- Flag safety risks before recommending anything (e.g. OneDrive Known Folder Move active, Windows Update locking a folder, Mac Trash holding files the user may want).

### 4.2 Phase 3 — Execution

- Use only the verified commands in `references/playbooks.md`.
- Every destructive action MUST have a preview or dry run when the tool offers one, and the user MUST have seen it.
- Record a revert command for every reversible change.
- Never bypass OS security (UAC bypasses, disabling SIP, editing protected system volumes).
- **Removal route order.** (1) the cleanup engine (Mole, or the skill's own verified playbook where there is none), (2) the owning tool's own command (`git worktree remove`, emulator/SDK managers, `docker`, package and version managers, `winget`/`brew`), (3) the owning app, which the user operates with the agent's guidance. An item with none of these is **report only**: never removed with a raw delete. **Exception:** rebuildable developer caches, git-ignored build outputs and dependency folders listed by the skill's own `dev_caches` script may be deleted directly after approval, with each removal logged; they regrow on the next build.
- **Stopping dev servers.** Graceful stop first, per platform: macOS `SIGTERM` with a wait, never `SIGKILL`; Windows `Stop-Service` for services, otherwise `taskkill /PID <pid>` without `/F` (a close request; `Stop-Process` always terminates hard, `-Force` only skips the prompt), and a headless console server that ignores it is reported for the user to stop in its terminal. A server run by a service manager (`brew services`, Windows services) is stopped through that manager. The agent's own process chain and servers an agent or app started directly are never stopped. Name dependent processes before stopping (e.g. a database a running API uses).
- **Engine leftovers.** After the cleanup engine's preview, the skill SHOULD list large user-cache folders the engine keeps (its own keep list, protected apps, folders it cannot delete), with the cost of rebuilding each. They are a 🟡 Conditional row the user picks from; the user's own engine whitelist and caches of running apps are never removed.
- **Never offered for removal:** AI agent conversation history, credentials and settings, the user's own files (shown for review in the file manager only), worktrees or projects with uncommitted work, and anything the audit could not read.

### 4.3 Phase 4 — Re-Scan

Re-run the audits once and report two lightweight tables (crisp, numeric cells, no dates):

**1. Disk Space**

| Drive / Volume | Before | Now | Gained |
|---|---|---|---|
| `C: (SSD)` / `Macintosh HD` | 41.2 GB free | 63.8 GB free | +22.6 GB |

**2. System Load**

| Metric | Before | Now | Change |
|---|---|---|---|

Required rows: `Processes`, `RAM Used` (Windows) or `Memory Pressure` + `Swap Used` (macOS), `Startup Items` (count), `Background Bloat` (brief list → `Removed / Disabled / Manual`), plus `Drivers Updated` / `Updates Installed` when applicable.

End with the **iterative-process notice**: updates and new installs can revert settings or add background work, so re-run the skill periodically.

### 4.4 Opt-in Modules

Some checks read the user's own projects or depend on the network beyond OS and engine updates, e.g. a **project dependency scan** (which libraries in the user's code projects have newer versions). Such a module:

1. MUST be offered as an option after Phase 2 and run only after the user agrees.
2. MUST list what it would read first (e.g. the projects found) and let the user choose.
3. MUST be read-only: it never installs, updates or edits project files. Applying an update is a separate, per-project decision the user makes, ideally on a new branch with tests run afterwards.

---

## 5. Report Format (Phase 2)

The report MUST use exactly these three numbered sections:

### 1. System, Performance & <Display | Power> State

A compact summary table, one row per area, each with a status tag:

| Area | State | Status |
|---|---|---|
| OS & Chip | macOS 26.1 · Apple M3 · 16 GB | 🟢 Healthy |

Status tags: `🟢 Healthy` · `🟡 Review` · `🔴 Action Needed`.

### 2. Storage & Caches

A `Storage Snapshot` table (`Folder / Cache` | `Size` | `Notes`). Never an inline run-on line. Add a **Beyond <engine / built-in cleanup>** table (`Item` | `Size` | `How to Remove`) grouped by profile (Developer, AI Agents & IDE, Office, Personal) and the **coverage** rows from Section 4.1.

### 3. Startups, Services, Apps & <Drivers | Updates>

- A brief drivers/updates status line, including **app updates** (count and the largest few, with how to update).
- An **Apps** summary: largest apps with data size and last used; unused apps called out as removal candidates.
- A **Merged Numbered Action Table**:

| # | Item | Size / RAM | What It Does | If Disabled / Removed | Tag |
|---|---|---|---|---|---|

- **Already Clean / Protected** as **nested bullets** (category bullet + indented items, never semicolon-separated text).
- Close with: `"Reply with the numbers to run (e.g., 1, 2)"`, translated.

### Action Tags

| Tag | Meaning | Platform |
|---|---|---|
| `🟢 Safe` | No feature loss; rebuilds or re-downloads itself | All |
| `🟡 Conditional` | Safe for most users; a named feature or workflow is affected | All |
| `🎮 Gaming` | Touches components that games, anti-cheat or controllers may need | win-forge |
| `🍎 Ecosystem` | Touches iCloud, Siri, Apple Intelligence, Handoff, Screen Time, HomeKit, etc. | mac-forge |

New platforms MAY add one platform tag; they MUST keep `🟢 Safe` and `🟡 Conditional`.

---

## 6. Elevation Contract

1. User-scoped actions run directly.
2. Admin/root actions are offered in **two ways**, and the user picks:
   - **User runs it:** the agent gives the exact one-line command (or a self-contained script that checks for admin rights at the top) for an admin terminal.
   - **Agent runs it** (when the user says "you do it"): the agent triggers the **OS's native elevation prompt** — UAC via `Start-Process -Verb RunAs` on Windows; the macOS password dialog via `osascript … with administrator privileges`, or a Terminal window with the command pre-filled for tools that refuse to run as root.
3. The agent MUST NOT ask for, read, type or store a password in chat, and MUST NOT attempt to bypass the elevation prompt.
4. Each elevated step needs approval for that exact command. If the host cannot show the native prompt, fall back to "user runs it".
5. Elevated runs SHOULD log output (e.g. `Start-Transcript`, a log file in a temp path) so the agent can verify the result.

---

## 7. Script Conventions

- **Read-only.** `audit_*` scripts MUST NOT modify anything. They MAY measure, list and query.
- **English output** with `=== SECTION NAME ===` headers so the agent can parse and translate them.
- **Locale-safe.** Windows: `CultureInvariant` / `.ToLowerInvariant()` (avoids the `tr-TR` `I`/`i` bug). macOS: run parsing under `LC_ALL=C`; stay compatible with the system `bash` 3.2 and `zsh`.
- **No double counting.** Skip junctions/reparse points (Windows `robocopy /XJ`) and cloud-storage mounts (`~/Library/CloudStorage`, OneDrive placeholders).
- **Fail soft.** A missing tool or denied path prints `unavailable` for that item and continues; a partial size is reported as a lower bound, never as a total.
- **No personal content.** Report folder names and sizes, not file names inside Documents, Desktop, Pictures or similar.

---

## 8. Versioning

Each skill uses **Semantic Versioning** independently:

| Change | Bump | Example |
|---|---|---|
| New module, or a breaking change to the phases or report format (a phase removed or reordered, a section or table column changed) | MAJOR | v1 → v2 |
| New check, playbook item, action within a module, or a non-breaking workflow addition | MINOR | 1.2.0 → 1.3.0 |
| Fix, wording, or OS-build workaround | PATCH | 1.3.0 → 1.3.1 |

On every release:

1. Update `metadata.version` in `SKILL.md` (and the `(vMAJOR)` title on a MAJOR bump).
2. Add a `CHANGELOG.md` entry (`## [1.3.0] - YYYY-MM-DD` with `Added` / `Changed` / `Fixed`).
3. Move shipped items in `future_development.md` from **Planned (v2+)** to **In vX**.
4. Tag the commit `vX.Y.Z`.

This spec is versioned the same way. A spec change that alters the report format or phases is MAJOR, and each skill bumps `metadata.forge_spec` when it adopts it.

---

## 9. `future_development.md` Format

- Exactly **9 modules**, numbered, using the platform's names. The shared module set:

| # | win-forge | mac-forge |
|---|---|---|
| 1 | System Audit | System Audit |
| 2 | Disk Cleanup | Disk Cleanup |
| 3 | App Manager | App Manager |
| 4 | Debloat | Debloat & Privacy |
| 5 | Process Manager | Process Manager |
| 6 | Driver Manager | Software & Firmware Updates |
| 7 | Startup Optimizer | Startup Optimizer |
| 8 | Performance Tuning | Performance & Power Tuning |
| 9 | System Repair | System Repair |

- Each module has an **In vX** line (what ships today) and a **Planned (v2+)** bullet list.
- End with **Cross-Cutting Standards** for platform-specific engineering rules.

---

## 10. Credits & Licensing

- Every forge repository MUST include a `LICENSE` file. MIT is recommended.
- External tools a skill calls (e.g. Mole) are **invoked as CLIs, not copied**, so their license does not apply to the skill. Copying code from a GPL project would make the skill GPL.
- `README.md` MUST include a **Credits** section naming every project whose code, ideas or workflow the skill builds on, with its license.

---

## 11. Contributing & Contact

Every `SKILL.md` and `README.md` ends with the shared section:

> If you want to contribute or share feedback, don't hesitate—open an issue or PR, or reach out to me on X: [@omerokumusx](https://x.com/omerokumusx) and [@omerokumusx_tr](https://x.com/omerokumusx_tr).
