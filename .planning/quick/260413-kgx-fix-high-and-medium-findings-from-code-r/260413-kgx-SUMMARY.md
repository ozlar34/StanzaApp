---
quick_id: 260413-kgx
description: Fix all HIGH and HIGH-MEDIUM findings from code review REVIEW.md
mode: quick
completed: 2026-04-13
source: .planning/quick/REVIEW.md
findings_closed:
  high: [HI-01, HI-02, HI-03, HI-04]
  medium: [ME-01, ME-02, ME-03, ME-04, ME-05, ME-06]
commits: 10
build_status: green
---

# Quick Task 260413-kgx: Close HIGH/MEDIUM Code Review Findings

Closed all 4 HIGH and all 6 MEDIUM findings from `.planning/quick/REVIEW.md`
with one atomic commit per finding. No LOW/INFO findings addressed (out of
scope per plan). `./build-and-run.sh` still produces a launchable
`/Applications/Stanza.app`.

## Commits (base: `da2f8ea`)

| # | Commit | Finding | Description |
|---|--------|---------|-------------|
| 1 | `89fbfe8` | HI-04 | Remove duplicate `willTerminate` observer — delegate method already fires. |
| 2 | `b38e8cb` | ME-06 | Log each `playAlarmSound()` fallback branch so bundle regressions don't go silent. |
| 3 | `06e1c25` | ME-04 | Replace `?? -1` sentinels in `parseTimeInput` 3/4-digit branches with explicit `guard let`. |
| 4 | `4ae4fef` | ME-03 | Use non-scheduling `Timer(timeInterval:...)` + single `RunLoop.main.add(_: .common)` for all three timers. |
| 5 | `d6b6bdb` | HI-02 | Store `EventHandlerRef` from `InstallEventHandler`; release hotkey + handler in `applicationWillTerminate`. |
| 6 | `17b283a` | HI-03 | Wrap `systemDidSleep` body in `DispatchQueue.main.async` — NSWorkspace power events not guaranteed main. |
| 7 | `28146f9` | ME-05 | Expose `rolloverTodayIfNeeded` as internal and call from menu-bar tick each second (fires even while paused). |
| 8 | `8e8601c` | HI-01 | Move mode-credit inside `currentSeconds > 0` branch in `tick()` — eliminates ~2-3min/day drift. |
| 9 | `597a958` | ME-02 | Add optional `wasPaused: Bool?` to `PersistedState`; restore `.paused` UI state on relaunch. Backward-compat: older state.json decodes as nil → treated as not paused. |
| 10 | `529d6c8` | ME-01 | `restoreState` walks forward through cycles when `elapsed > currentSeconds` and `isRunning` was true. Silent advance (no queued notifications). |

## Files Modified

- `Sources/StandingDeskTimer/AppDelegate.swift` — HI-04, HI-02, HI-03, ME-03, ME-05
- `Sources/StandingDeskTimer/TimerEngine.swift` — HI-01, ME-01, ME-02, ME-03, ME-05
- `Sources/StandingDeskTimer/MenuView.swift` — ME-04
- `Sources/StandingDeskTimer/NotificationManager.swift` — ME-06

## Verification

- `swift build` — green after each task.
- `./build-and-run.sh` — produces `/Applications/Stanza.app`, launches cleanly.
- Backward-compat of `state.json`: `wasPaused` added as optional → older files without the key decode as nil → behavior preserved (restores in active mode, `isRunning = false`).
- No new dependencies, no Xcode project, no public API changes.

## Deviations from Plan

None. All 10 fixes applied exactly as specified in `260413-kgx-PLAN.md`.
Task 11 (build verify) used `./build-and-run.sh` as the final smoke; the
manual UI smoke steps (click menu bar, press hotkey, wait for cycle-complete)
cannot be performed from a subagent and are the user's responsibility.

## Skipped (Out of Scope)

Per plan: LO-01 through LO-05 and IN-01 through IN-03 remain open. These
are low-impact cosmetic / maintenance hazards and were intentionally excluded
to keep this pass surgical.

## Self-Check: PASSED

- All 10 commits present on `main` above `da2f8ea`.
- `Sources/StandingDeskTimer/*.swift` — all four target files modified.
- `swift build` / `./build-and-run.sh` — both succeed end-to-end.
