---
phase: 260413-pt1
plan: 01
subsystem: ui/input
tags: [ux, swiftui, appkit, custom-time, keyboard, gesture]
dependency_graph:
  requires: []
  provides: [custom-time-esc-cancel, custom-time-tap-cancel]
  affects: [TimerEngine, MenuView, AppDelegate]
tech_stack:
  added: []
  patterns: [engine-published-flag-for-cross-layer-signaling, zstack-tap-catcher]
key_files:
  created: []
  modified:
    - Sources/StandingDeskTimer/TimerEngine.swift
    - Sources/StandingDeskTimer/MenuView.swift
    - Sources/StandingDeskTimer/AppDelegate.swift
decisions:
  - Engine @Published flag as single source of truth between SwiftUI (MenuView) and AppKit (AppDelegate) — avoids direct coupling between UI layers
  - ZStack tap-catcher using Color.clear + contentShape sits behind VStack so buttons/TextField on top still receive their taps; only empty-area taps fall through
  - onChange(of: engine.isEditingCustomTime) guard (newValue == false && isEditingTime) prevents re-entrancy when cancelEdit itself sets the flag false
metrics:
  duration: ~5 min
  completed: 2026-04-13T16:38:51Z
  tasks_completed: 2
  tasks_total: 2
  files_changed: 3
---

# Phase 260413-pt1 Plan 01: Fix Custom Time Input Dismissal (Esc + Empty Click) Summary

**One-liner:** Engine-level `isEditingCustomTime` flag routes Esc through AppDelegate's key monitor to cancel-edit instead of close-panel, and a ZStack tap-catcher cancels edit on empty-area clicks inside the popover.

## Tasks Completed

| # | Task | Commit | Files |
|---|------|--------|-------|
| 1 | Expose edit state on TimerEngine + wire from MenuView + conditional Esc in AppDelegate | fe0951f | TimerEngine.swift, MenuView.swift, AppDelegate.swift |

## Verification

| # | Task | Type | Status |
|---|------|------|--------|
| 2 | Verify Esc + empty-click dismissal semantics | checkpoint:human-verify | APPROVED — all 5 cases passed |

## What Was Built

Three-file wiring to fix two UX bugs in the custom time input:

**TimerEngine.swift**
- Added `@Published var isEditingCustomTime: Bool = false` — transient UI flag, NOT written into `PersistedState`, `saveState`, or `restoreState`. State.json schema unchanged.

**MenuView.swift**
- `beginEdit()`: sets `engine.isEditingCustomTime = true` after `isEditingTime = true`
- `cancelEdit()`: sets `engine.isEditingCustomTime = false` after `isEditingTime = false`
- `.onChange(of: engine.isEditingCustomTime)`: if flag flipped false externally (Esc path) and `isEditingTime` is still true, calls `cancelEdit()` to tear down local SwiftUI state — guarded against re-entrancy
- Outer `VStack` wrapped in `ZStack`; `Color.clear` + `.contentShape(Rectangle())` + `.onTapGesture { cancelEdit() }` inserted as ZStack child behind VStack, only when `isEditingTime` — catches empty-area taps without blocking buttons or TextField

**AppDelegate.swift**
- Esc key monitor (lines ~374-384): before `closeMenuPanel()`, checks `engine.isEditingCustomTime == true` — if so, sets flag false and swallows keystroke (return nil); otherwise falls through to close the panel as before

## Deviations from Plan

None - plan executed exactly as written.

## Known Stubs

None.

## Threat Flags

None — no new network endpoints, auth paths, file access patterns, or schema changes introduced.

## Self-Check

- [x] `Sources/StandingDeskTimer/TimerEngine.swift` — modified, exists
- [x] `Sources/StandingDeskTimer/MenuView.swift` — modified, exists
- [x] `Sources/StandingDeskTimer/AppDelegate.swift` — modified, exists
- [x] Commit fe0951f exists
- [x] Build succeeded (`./build-and-run.sh` — "Build complete!")
- [x] `isEditingCustomTime` NOT present in `PersistedState`, `saveState`, or `restoreState`

## Self-Check: PASSED
