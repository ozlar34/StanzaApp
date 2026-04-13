---
project: Standing Desk Timer
milestone: v1.1
phase: 1
phase_name: Glanceable Mode + Cycle Time Control
status: not_started
updated: 2026-04-13
---

# STATE — Standing Desk Timer

## Project Reference

**Core Value:** Glanceable sit/stand state from the menu bar with zero-friction manual control — if the user can't tell at a glance which mode they're in, the app has failed its primary job.

**Current Focus:** v1.1 — make the current mode visible at a glance from the menu bar, and let the user adjust the remaining time on the current cycle without switching phases.

## Current Position

- **Milestone:** v1.1 — Glanceability + Control
- **Phase:** 1 — Glanceable Mode + Cycle Time Control
- **Plan:** none yet
- **Status:** Not started
- **Progress:** [░░░░░░░░░░] 0% (0/1 phases complete)

## Performance Metrics

- Phases complete: 0/1
- Requirements mapped: 5/5 (100%)
- Plans executed: 0

## Accumulated Context

### Decisions
- SF Symbols chosen for menu bar mode icon (likely `figure.seated.side` / `figure.stand`) — native, no asset work, scales, accessible.
- Per-cycle time adjust only; base durations (30/15) remain hardcoded constants.
- GSD research/plan-check/verifier disabled — small personal project.

### Todos
- None yet (populated when Phase 1 plan is written).

### Blockers
- None.

### Quick Tasks Completed

| # | Description | Date | Commit | Directory |
|---|-------------|------|--------|-----------|
| 260413-1ms | UI refresh pass for MenuView: stronger timer hierarchy, minimal icon footer, remove adjust buttons with tap-to-edit time, paused state visual, softer mode palette, cross-fade transitions | 2026-04-13 | a522119 | [260413-1ms-ui-refresh-pass-for-menuview-stronger-ti](./quick/260413-1ms-ui-refresh-pass-for-menuview-stronger-ti/) |
| 260413-jhz | Fix cycle-complete crash on other machines: make playAlarmSound resilient + fix build script bundle path | 2026-04-13 | 733a695 | [260413-jhz-fix-cycle-complete-crash-on-other-machin](./quick/260413-jhz-fix-cycle-complete-crash-on-other-machin/) |
| 260413-kgx | Close all 4 HIGH + 6 MEDIUM code-review findings (tick crediting drift, hotkey/observer cleanup, sleep thread safety, restore cycle walk, paused-state persistence, rollover while paused, diagnostic logging, parse hardening) | 2026-04-13 | 89fbfe8..529d6c8 | [260413-kgx-fix-high-and-medium-findings-from-code-r](./quick/260413-kgx-fix-high-and-medium-findings-from-code-r/) |
| 260413-pt1 | Fix custom time input dismissal: Escape cancels edit (not popover) and clicking empty area inside popover cancels edit | 2026-04-13 | fe0951f | [260413-pt1-fix-custom-time-input-dismissal-escape-c](./quick/260413-pt1-fix-custom-time-input-dismissal-escape-c/) |

## Session Continuity

**Next action:** `/gsd-plan-phase 1` to write the Phase 1 plan.

**Key files to know:**
- `Sources/StandingDeskTimer/AppDelegate.swift` — status item / menu bar button (icon + title)
- `Sources/StandingDeskTimer/MenuView.swift` — popover UI (add +/- time buttons here)
- `Sources/StandingDeskTimer/TimerEngine.swift` — needs a method to add/subtract seconds from current cycle without phase advance
- `~/Library/Application Support/StandingDeskTimer/state.json` — persistence target; must keep compatible

**Build command:** `./build-and-run.sh`

---
*Last updated: 2026-04-13 - Completed quick task 260413-pt1: Fix custom time input dismissal (Esc + click-outside)*
