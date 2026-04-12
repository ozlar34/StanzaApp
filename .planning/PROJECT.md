# Standing Desk Timer

## What This Is

A macOS menu bar app that cycles between sitting (30 min) and standing (15 min) with native notifications, a custom alarm sound, and a global hotkey. Built with Swift + SwiftUI + Swift Package Manager — no Xcode project file, no Developer account required. Personal tool for Oguz, replacing the Horo timer app (which didn't allow custom alarm sounds on the free tier).

## Core Value

Glanceable sit/stand state from the menu bar with zero-friction manual control — if the user can't tell at a glance which mode they're in, the app has failed its primary job.

## Requirements

### Validated

<!-- Shipped and confirmed valuable — existing capabilities inferred from codebase. -->

- ✓ Menu bar app with countdown display (MM:SS) — existing
- ✓ 30-min sitting / 15-min standing cycle with auto-advance — existing
- ✓ Native macOS notifications on cycle end — existing
- ✓ Custom alarm sound (alarm.wav) — existing
- ✓ Start / Pause / Switch Now controls via popover — existing
- ✓ State persistence to `~/Library/Application Support/StandingDeskTimer/state.json` — existing
- ✓ Global hotkey: Ctrl+Shift+Cmd+S (start/pause toggle) — existing
- ✓ Auto-launch on login via SMAppService — existing
- ✓ Ad-hoc code signing via `build-and-run.sh` — existing

### Active

<!-- Current milestone scope. -->

- [ ] Menu bar icon visually distinguishes sitting vs standing mode (current text `S` / `UP` is not glanceable enough)
- [ ] User can manually adjust the remaining time on the current cycle without switching phases

### Out of Scope

- Settings popover for adjusting base cycle durations — deferred; only per-cycle adjust is in scope now
- Smart desk API integration — future idea, not needed
- Alternative alarm sounds / sound picker — current alarm is fine
- Custom icon asset (raster PNG for dock etc.) — current icon.png works

## Context

- **User:** Oguz, solo developer, runs the app daily on his own Mac. Also a learning exercise for building macOS apps with Claude Code.
- **Codebase:** ~540 LOC across 5 Swift files (main, AppDelegate, MenuView, TimerEngine, NotificationManager). Small enough that architecture is self-evident.
- **Current UX gap:** Menu bar currently shows text indicators (`S`, `UP`, `||`) alongside countdown. In practice the distinction is too subtle at a glance — user reports not being able to tell which mode is active while working.
- **Installed app location:** `/Applications/StandingDeskTimer.app` (built from `~/projects/StandingDeskTimer/` via `./build-and-run.sh`).

## Constraints

- **Tech stack:** Swift + SwiftUI + Swift Package Manager only — no Xcode project, no external dependencies, no paid Apple Developer account.
- **Platform:** macOS 13 (Ventura) or newer.
- **Build:** `./build-and-run.sh` produces ad-hoc signed `.app` at `/tmp/StandingDeskTimer.app`. Must keep working.
- **State compatibility:** Existing users have saved state at `~/Library/Application Support/StandingDeskTimer/state.json` — changes must not break resume-from-state.
- **Scope discipline:** Personal tool, not a product. Keep changes small and shippable same-session.

## Key Decisions

| Decision | Rationale | Outcome |
|----------|-----------|---------|
| SF Symbols for mode icon (likely `figure.seated.side` / `figure.stand`) | Native, no asset work, scales with menu bar height, accessible | — Pending |
| Per-cycle time adjust (not base-duration settings) | Narrower scope; base durations can stay as constants | — Pending |
| No GSD research/plan-check/verifier | Project is small and personal; overhead not warranted | — Pending |

## Evolution

This document evolves at phase transitions and milestone boundaries.

**After each phase transition** (via `/gsd-transition`):
1. Requirements invalidated? → Move to Out of Scope with reason
2. Requirements validated? → Move to Validated with phase reference
3. New requirements emerged? → Add to Active
4. Decisions to log? → Add to Key Decisions
5. "What This Is" still accurate? → Update if drifted

**After each milestone** (via `/gsd-complete-milestone`):
1. Full review of all sections
2. Core Value check — still the right priority?
3. Audit Out of Scope — reasons still valid?
4. Update Context with current state

---
*Last updated: 2026-04-12 after initialization*
