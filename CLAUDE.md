<!-- GSD:project-start source:PROJECT.md -->
## Project

**Standing Desk Timer**

A macOS menu bar app that cycles between sitting (30 min) and standing (15 min) with native notifications, a custom alarm sound, and a global hotkey. Built with Swift + SwiftUI + Swift Package Manager — no Xcode project file, no Developer account required. Personal tool for Oguz, replacing the Horo timer app (which didn't allow custom alarm sounds on the free tier).

**Core Value:** Glanceable sit/stand state from the menu bar with zero-friction manual control — if the user can't tell at a glance which mode they're in, the app has failed its primary job.

### Constraints

- **Tech stack:** Swift + SwiftUI + Swift Package Manager only — no Xcode project, no external dependencies, no paid Apple Developer account.
- **Platform:** macOS 13 (Ventura) or newer.
- **Build:** `./build-and-run.sh` produces ad-hoc signed `.app` at `/tmp/StandingDeskTimer.app`. Must keep working.
- **State compatibility:** Existing users have saved state at `~/Library/Application Support/StandingDeskTimer/state.json` — changes must not break resume-from-state.
- **Scope discipline:** Personal tool, not a product. Keep changes small and shippable same-session.
<!-- GSD:project-end -->

<!-- GSD:stack-start source:STACK.md -->
## Technology Stack

Technology stack not yet documented. Will populate after codebase mapping or first phase.
<!-- GSD:stack-end -->

<!-- GSD:conventions-start source:CONVENTIONS.md -->
## Conventions

Conventions not yet established. Will populate as patterns emerge during development.
<!-- GSD:conventions-end -->

<!-- GSD:architecture-start source:ARCHITECTURE.md -->
## Architecture

Architecture not yet mapped. Follow existing patterns found in the codebase.
<!-- GSD:architecture-end -->

<!-- GSD:skills-start source:skills/ -->
## Project Skills

No project skills found. Add skills to any of: `.claude/skills/`, `.agents/skills/`, `.cursor/skills/`, or `.github/skills/` with a `SKILL.md` index file.
<!-- GSD:skills-end -->

<!-- GSD:workflow-start source:GSD defaults -->
## GSD Workflow Enforcement

Before using Edit, Write, or other file-changing tools, start work through a GSD command so planning artifacts and execution context stay in sync.

Use these entry points:
- `/gsd-quick` for small fixes, doc updates, and ad-hoc tasks
- `/gsd-debug` for investigation and bug fixing
- `/gsd-execute-phase` for planned phase work

Do not make direct repo edits outside a GSD workflow unless the user explicitly asks to bypass it.
<!-- GSD:workflow-end -->



<!-- GSD:profile-start -->
## Developer Profile

> Profile not yet configured. Run `/gsd-profile-user` to generate your developer profile.
> This section is managed by `generate-claude-profile` -- do not edit manually.
<!-- GSD:profile-end -->
