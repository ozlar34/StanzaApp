---
phase: 01-glanceable-mode-cycle-time-control
plan: 01
subsystem: menu-bar
tags: [macos, appkit, sf-symbols, menu-bar]
requires: []
provides: [menu-bar-mode-icon, menu-bar-paused-composite]
affects: [Sources/StandingDeskTimer/AppDelegate.swift]
tech-stack:
  added: []
  patterns: [sf-symbols-template-image, nsimage-drawinghandler-composite]
key-files:
  created: []
  modified:
    - Sources/StandingDeskTimer/AppDelegate.swift
decisions:
  - "Cached previousActiveMode locally in AppDelegate instead of adding a public accessor to TimerEngine, to respect parallel Plan 01-02 scope boundary on TimerEngine.swift."
  - "Implemented paused composite via Approach A (NSImage drawingHandler): pause.fill on left at 100% + mode symbol on right at 40%, returned as template image for menu-bar tint uniformity."
metrics:
  duration: "~8 min"
  completed: "2026-04-12"
  tasks_auto: 1
  tasks_checkpoint: 1
  build: "swift build -c release exit 0"
---

# Phase 1 Plan 01: Menu bar mode icon + paused treatment Summary

Replaced the countdown-only menu bar title with a glanceable mode icon + MM:SS countdown, and added a dim+pause-glyph composite for the paused state — rendered as template images so they inherit system tint in both light and dark mode.

## What Was Done

### Task 1: Derive active mode for paused rendering (adapted — see Deviations)
Instead of adding `displayedState` to TimerEngine (which is owned by parallel Plan 01-02), introduced a private `previousActiveMode: TimerState` on `AppDelegate` that caches the last non-paused `engine.state`. `updateStatusBarTitle()` then derives `activeMode = (engine.state == .paused) ? previousActiveMode : engine.state`. Semantically identical to the proposed `displayedState`; zero change to TimerEngine.

### Task 2: Render mode SF Symbol + countdown + paused treatment
Committed as `53e92c9`.

- `setupStatusItem()`: removed stale `button.title = "00:00"`, set `button.imagePosition = .imageLeft`.
- `updateStatusBarTitle()`: now builds `button.image` (SF Symbol for active mode) AND `button.attributedTitle` (MM:SS, same monospaced styling as before).
- Sitting → `figure.seated.side`, falls back to `chair.fill` if the symbol fails to load on macOS 13.0. Loaded choice is logged once via `print("[AppDelegate] Menu bar mode symbol loaded: …")`.
- Standing → `figure.stand`.
- Paused → composite built in `pausedComposite(modeSymbol:)`: `pause.fill` drawn at full alpha on the left, the active-mode symbol drawn at `fraction: 0.4` on the right, 2pt gap. Returned as `isTemplate = true` so the whole thing tints uniformly with the menu bar.
- No changes to popover, hotkey, notification, or persistence logic.

### Task 3: UAT checkpoint
BLOCKED on user verification (see Pending UAT below). This plan is `autonomous: false` — by design, the run stops here and hands off to the user.

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 3 - Scope boundary conflict] Task 1 re-routed from TimerEngine.swift to AppDelegate.swift**
- **Found during:** Pre-execution context loading.
- **Issue:** Plan 01-01 Task 1 specified adding `var displayedState` to `TimerEngine.swift`, but the orchestrator's `<scope>` block explicitly restricted this plan to `AppDelegate.swift ONLY` because Plan 01-02 (running in parallel) owns `TimerEngine.swift`. Editing that file would race against Plan 01-02.
- **Fix:** Used the alternative the plan itself permits in its `<interfaces>` note: "use `state == .paused ? previousActiveMode : state` where `previousActiveMode` is tracked in AppDelegate by caching the last non-paused state." Added a single `private var previousActiveMode: TimerState = .sitting` on AppDelegate, updated on every `updateStatusBarTitle()` tick whenever `engine.state != .paused`.
- **Files modified:** `Sources/StandingDeskTimer/AppDelegate.swift` only. `TimerEngine.swift` untouched.
- **Commit:** Folded into `53e92c9` (single atomic commit, since the alternative path made Task 1 a no-op against TimerEngine).

**2. [Rule 3 - Stale module cache] Initial build failed with "PCH was compiled with module cache path …personal-hub/…"**
- **Found during:** Baseline build check before any edits.
- **Issue:** `.build/` directory contained a PCH compiled against a previous project location; incremental build couldn't reconcile paths.
- **Fix:** `rm -rf .build && swift build -c release`. One transient "file modified during build" retry, then clean compile.
- **Files modified:** None (build artifact cleanup).

### Stale `button.title = "00:00"` removed
The old initial title line was redundant the moment `button.attributedTitle` took over, and leaving it would briefly flash `00:00` before the first tick. Removed per plan instruction.

## Pending UAT (Task 3 — blocks plan completion)

**Run from `/Users/oguzoral/projects/StandingDeskTimer`:**

```
./build-and-run.sh
```

Then verify all 7 steps:

1. App appears in the menu bar (no dock icon).
2. Menu bar shows a seated-figure symbol + countdown like `29:58`.
3. Open popover → click **Switch Now** → icon swaps to standing figure, countdown resets.
4. Click **Pause** in the popover → active-mode symbol visibly dims AND a pause-bars glyph appears next to it. You can still tell whether it was sitting vs standing.
5. From ~1.5 m away or glancing from another window → sitting vs standing is distinguishable without reading text.
6. Toggle macOS appearance (System Settings → Appearance: Light ↔ Dark) → icon inverts/tints cleanly in both.
7. `Console.app` (filter by process `StandingDeskTimer`) shows once: `[AppDelegate] Menu bar mode symbol loaded: figure.seated.side` (or `chair.fill` on fallback).

**Approval signal:** reply `approved` to mark plan complete, or describe the specific failure.

## Build Status

`swift build -c release` → exit 0, clean compile, 1.45s.

## Self-Check: PASSED

Verified:
- `Sources/StandingDeskTimer/AppDelegate.swift` exists and contains all required tokens (`button.imagePosition = .imageLeft`, `figure.seated.side`, `figure.stand`, `chair.fill`, `pause.fill`, `isTemplate = true`, `fraction: 0.4`, `previousActiveMode`).
- Commit `53e92c9` exists in `git log`.
- `TimerEngine.swift` unchanged (`git diff HEAD~1 -- Sources/StandingDeskTimer/TimerEngine.swift` empty).
- Release build passes.
