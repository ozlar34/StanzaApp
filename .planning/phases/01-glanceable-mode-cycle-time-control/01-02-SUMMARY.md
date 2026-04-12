---
phase: 01-glanceable-mode-cycle-time-control
plan: 02
subsystem: timer-engine + popover-ui
tags: [ctrl-01, ctrl-02, ctrl-03, swiftui, timer]
requires: [TimerEngine.currentSeconds, TimerEngine.saveState]
provides: [TimerEngine.adjustCurrentCycle, popover-adjust-buttons]
affects: [MenuView, README]
tech-stack:
  added: []
  patterns: ["@Published mutation without side-effects for clamp-and-nudge"]
key-files:
  created: []
  modified:
    - Sources/StandingDeskTimer/TimerEngine.swift
    - Sources/StandingDeskTimer/MenuView.swift
    - README.md
decisions:
  - "Used U+2212 MINUS SIGN (−) for minus button labels, not ASCII hyphen, per CONTEXT.md lock"
  - "Clamped subtract at 1s (not 0) so the paused cycle never shows 00:00 or disappears"
  - "No objectWillChange calls needed — @Published currentSeconds triggers UI update automatically"
metrics:
  duration: "~5 min"
  completed: 2026-04-12
status: awaiting-uat
---

# Phase 1 Plan 02: Cycle Time Adjust Controls — Summary

Added `TimerEngine.adjustCurrentCycle(bySeconds:)` plus four popover buttons (−5, −1, +1, +5 min) that nudge the current cycle's remaining time without advancing phases, toggling run state, or restarting the internal Timer. Persistence is free via the existing `state.json` serializer.

## Tasks Completed

| Task | Name                                      | Commit  | Files                                            |
| ---- | ----------------------------------------- | ------- | ------------------------------------------------ |
| 1    | Add TimerEngine.adjustCurrentCycle        | 11cbf5b | Sources/StandingDeskTimer/TimerEngine.swift      |
| 2    | Add 4 adjust buttons to MenuView popover  | d013962 | Sources/StandingDeskTimer/MenuView.swift         |
| 3    | Update README for SF symbols + adjust UI  | a807e7b | README.md                                        |
| 4    | UAT — adjust, clamp, persistence          | pending | N/A (human verification)                         |

## Implementation Notes

- `adjustCurrentCycle(bySeconds:)` lives in the `// MARK: - Controls` section, one line of logic: `currentSeconds = max(1, currentSeconds + delta)`. No touching of `state`, `previousState`, `isRunning`, or the `timer`.
- Popover layout: new HStack of 4 buttons placed between the countdown ZStack and the existing reset/play/switch Controls. 4 × 36pt + 3 × 8pt spacing = 168pt inside the 200pt-wide popover.
- Minus buttons are disabled and dimmed when `engine.currentSeconds <= 1` via `.disabled()` and a reduced-opacity background.
- Helper method `adjustButton(label:seconds:disabled:)` added below `body` to avoid repeating the button styling four times.

## Deviations from Plan

None — plan executed exactly as written.

## Verification

- `swift build -c release` exits 0 after each code task.
- U+2212 MINUS SIGN confirmed on both minus button labels via grep.
- Old `S = Sitting, UP = Standing, || = Paused` prose fully removed from README.

## Awaiting UAT (Task 4)

The plan is `autonomous: false`. Tasks 1–3 are complete and committed. Task 4 requires human verification per `<how-to-verify>` in the plan — see the checkpoint message returned to the orchestrator.

## Self-Check: PASSED

- Sources/StandingDeskTimer/TimerEngine.swift — present with `adjustCurrentCycle` method.
- Sources/StandingDeskTimer/MenuView.swift — present with all four adjust button labels and `engine.adjustCurrentCycle` wiring.
- README.md — present with updated Usage section.
- Commits 11cbf5b, d013962, a807e7b — present in `git log`.
