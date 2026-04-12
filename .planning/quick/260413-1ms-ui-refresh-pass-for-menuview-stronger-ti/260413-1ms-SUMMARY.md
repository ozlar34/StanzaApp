---
phase: 260413-1ms
plan: 01
subsystem: MenuView UI
tags: [ui, swiftui, menu-bar, inline-edit]
requires: [TimerEngine]
provides: [setCurrentCycleSeconds, inline-MM:SS-edit, paused-pulse, icon-footer]
affects: [MenuView, TimerEngine]
tech_stack:
  added: []
  patterns: [@FocusState, RadialGradient, .repeatForever animation, dashed StrokeStyle]
key_files:
  created: []
  modified:
    - Sources/StandingDeskTimer/TimerEngine.swift
    - Sources/StandingDeskTimer/MenuView.swift
decisions:
  - Used legacy single-parameter .onChange(of:perform:) API because macOS 13 deployment target does not support the new two-parameter closure signature
metrics:
  duration: ~5 min
  completed: 2026-04-13
  tasks: 2
  commits: 2
---

# Phase 260413-1ms Plan 01: UI Refresh for MenuView Summary

UI refresh pass for the popover: stronger timer typography with radial glow, inline MM:SS editing replacing ±1/±5 buttons, SF Symbol icon footer, dashed ring + pulsing time when paused, softened indigo/amber color palette, and a 0.4s cross-fade on state transitions. TimerEngine gained one small helper (`setCurrentCycleSeconds`) so the inline edit commits to the current cycle without advancing phase.

## What Changed

### Task 1: TimerEngine.setCurrentCycleSeconds
- Added public method that sets `currentSeconds` to an absolute value with a low-end clamp of 1.
- Does not touch `state`, `previousState`, `isRunning`, or the timer — safe during running or paused.
- `PersistedState` / `saveState` / `restoreState` untouched. `state.json` schema preserved.
- Commit: `6aaf67b`

### Task 2: MenuView UI refresh
- Timer text upgraded to 36pt medium rounded (was 32pt light); added mode-tinted radial-gradient glow behind it.
- Ring stroke thickened to 4pt; track opacity reduced to 0.08; paused state renders with dashed stroke `dash: [2, 6]`.
- Paused-state time text pulses between 1.0 and 0.6 opacity over ~2s (easeInOut, autoreversing, repeatForever).
- ±1/±5 adjust buttons removed along with the `adjustButton` helper.
- Tap timer text → inline `TextField` (MM:SS), auto-focused; Enter commits via `setCurrentCycleSeconds`; Esc / focus-loss cancels; invalid input reverts.
- Footer replaced word labels ("Stood"/"Sat") with `figure.stand` and `figure.seated.side` SF Symbols at 10pt.
- Color palette: sitting `Color(red: 0.40, green: 0.55, blue: 1.0)` (soft indigo-blue), standing `Color(red: 1.0, green: 0.60, blue: 0.20)` (warm amber), paused `.secondary`.
- State-dot/label row and ring ZStack each animate with `.easeInOut(duration: 0.4)` keyed on `engine.state` for cross-fade.
- Panel width stays 200pt; control row (reset/play-pause/switch) and Quit button unchanged.
- Commit: `a1f39bf`

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Blocker] Two-parameter `.onChange(of:_:)` API unavailable on macOS 13**
- **Found during:** Task 2 build verification
- **Issue:** Initial write used the iOS 17 / macOS 14 two-parameter closure form `onChange(of:) { _, newValue in ... }`, but the package's deployment target is `.macOS(.v13)` (Package.swift). The compiler emitted `'onChange(of:initial:_:)' is only available in macOS 14.0 or newer`.
- **Fix:** Swapped both `.onChange` call sites to the legacy single-parameter closure form `onChange(of:) { newValue in ... }`, which is still available on macOS 13.
- **Files modified:** Sources/StandingDeskTimer/MenuView.swift
- **Commit:** Folded into `a1f39bf`

## Verification

- `swift build` returned "Build complete!" after both tasks (TimerEngine and MenuView compile cleanly).
- Automated grep checks pass: `setCurrentCycleSeconds` present in both files; `isEditingTime` present in MenuView; `figure.stand` present; `adjustButton` fully removed; `.blue` / `.orange` state colors replaced with soft RGB values.
- `PersistedState` struct byte-for-byte unchanged — `state.json` schema preserved, existing resume path intact.

## Known Stubs

None.

## Commits

- `6aaf67b` feat(260413-1ms): add TimerEngine.setCurrentCycleSeconds for absolute-time commits
- `a1f39bf` feat(260413-1ms): UI refresh — stronger timer, inline edit, icon footer, paused pulse, cross-fade

## Self-Check: PASSED

- FOUND: Sources/StandingDeskTimer/TimerEngine.swift (setCurrentCycleSeconds method)
- FOUND: Sources/StandingDeskTimer/MenuView.swift (isEditingTime, figure.stand, 36pt medium rounded, pulse, dashed stroke)
- FOUND: commit 6aaf67b
- FOUND: commit a1f39bf
- Build: green (swift build → "Build complete!")
