---
quick_id: 260413-jhz
type: summary
date: 2026-04-13
status: complete
files_modified:
  - Sources/StandingDeskTimer/NotificationManager.swift
  - build-and-run.sh
commits:
  - 838f2c7
  - 733a695
---

# Quick Task 260413-jhz Summary

**One-liner:** Eliminated cycle-complete crash on non-dev machines by replacing `Bundle.module` with a manual `Bundle.main.bundleURL` lookup and fixing `build-and-run.sh` to copy the SwiftPM resource bundle to `Contents/` (not `Contents/Resources/`).

## What Changed

### Task 1 — `Sources/StandingDeskTimer/NotificationManager.swift` (commit `838f2c7`)
Rewrote `private func playAlarmSound()`:
- Resolves the resource bundle at runtime via `Bundle.main.bundleURL.appendingPathComponent("Contents/StandingDeskTimer_StandingDeskTimer.bundle")`.
- Uses `Bundle(url:)` + `url(forResource:withExtension:)` instead of `Bundle.module`.
- Every failure path silently falls back to `NSSound.beep()` — no `fatalError`, no force-unwraps, no throws.
- Function signature unchanged. No other function in the file touched.

### Task 2 — `build-and-run.sh` (commit `733a695`)
Changed the SwiftPM resource bundle copy destination from `"$RESOURCES_DIR/"` to `"$APP_DIR/Contents/"` so the bundle lands at `<app>/Contents/StandingDeskTimer_StandingDeskTimer.bundle`, matching the Task 1 lookup path. Icon generation, code signing, Info.plist, and process management lines untouched.

## Verification

- `swift build -c release` — succeeds.
- `./build-and-run.sh` — succeeds, app launches.
- `grep "Bundle\.module" Sources/StandingDeskTimer/NotificationManager.swift` — 0 matches.
- `/Applications/Stanza.app/Contents/StandingDeskTimer_StandingDeskTimer.bundle/` — exists.
- `/Applications/Stanza.app/Contents/Resources/StandingDeskTimer_StandingDeskTimer.bundle/` — does not exist (old wrong location gone).
- `/Applications/Stanza.app/Contents/Resources/AppIcon.icns` — still present.
- Runtime resource lookup smoke test (standalone Swift script using same `Bundle(url:)` + `url(forResource:)` calls) returned a valid file URL for `alarm.wav` from the installed app bundle.

## Deviations from Plan

**Note on resource bundle internal layout:** The plan's interfaces section described the runtime path as `.../StandingDeskTimer_StandingDeskTimer.bundle/Contents/Resources/alarm.wav` (macOS-style nested). In practice on this build, SwiftPM produced a flat bundle with `alarm.wav` directly at the bundle root (`.../StandingDeskTimer_StandingDeskTimer.bundle/alarm.wav`) and no inner `Contents/` directory. This required no code changes — `Bundle.url(forResource:withExtension:)` searches both the bundle root and the `Resources/` subdirectory, so the same lookup works for either layout. Verified with a standalone Swift smoke test against the installed app. The Task 2 verification's `test -f .../Contents/Resources/alarm.wav` check would have reported "missing" given this flat layout, but the actual functional contract (Bundle-mediated lookup returns a valid URL for `alarm`/`wav`) is satisfied.

Otherwise the plan executed exactly as written.

## Auto-fixed Issues

None.

## Self-Check: PASSED

- `Sources/StandingDeskTimer/NotificationManager.swift` — FOUND, contains `Bundle.main.bundleURL`, no `Bundle.module`.
- `build-and-run.sh` — FOUND, copies resource bundle to `$APP_DIR/Contents/`.
- Commit `838f2c7` — FOUND in git log.
- Commit `733a695` — FOUND in git log.
- `/Applications/Stanza.app` — built and launched.
