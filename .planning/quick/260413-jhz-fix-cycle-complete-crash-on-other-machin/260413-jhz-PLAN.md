---
quick_id: 260413-jhz
type: execute
wave: 1
autonomous: true
files_modified:
  - Sources/StandingDeskTimer/NotificationManager.swift
  - build-and-run.sh

must_haves:
  truths:
    - "App does not crash on any machine when a cycle completes"
    - "alarm.wav plays when cycle completes if it ships with the app"
    - "If alarm.wav is missing for any reason, app falls back silently to NSSound.beep() — never crashes"
    - "build-and-run.sh places the SwiftPM resource bundle where Bundle.main-based lookup can find it"
  artifacts:
    - path: "Sources/StandingDeskTimer/NotificationManager.swift"
      provides: "Crash-proof playAlarmSound() with no Bundle.module reference"
      contains: "Bundle.main"
    - path: "build-and-run.sh"
      provides: "Resource bundle copied to $APP_DIR/Contents/ (not Contents/Resources/)"
  key_links:
    - from: "NotificationManager.playAlarmSound()"
      to: "alarm.wav inside StandingDeskTimer_StandingDeskTimer.bundle"
      via: "Bundle.main.bundleURL manual lookup"
      pattern: "StandingDeskTimer_StandingDeskTimer\\.bundle"
    - from: "build-and-run.sh"
      to: "$APP_DIR/Contents/StandingDeskTimer_StandingDeskTimer.bundle"
      via: "cp -r of .build/release/StandingDeskTimer_StandingDeskTimer.bundle"
      pattern: "\\$APP_DIR/Contents/\""
---

<objective>
Fix the cycle-complete crash that happens on any machine other than the dev machine.

Root cause: `playAlarmSound()` uses `Bundle.module`, which SwiftPM generates with a hardcoded dev-machine absolute fallback path. On other machines both lookup paths miss (because the build script copies the resource bundle to the wrong location), SwiftPM's generated accessor calls `fatalError`, and the app crashes the first time a cycle completes.

Fix in two surgical edits:
1. Remove `Bundle.module` from `playAlarmSound()` — look the resource up via `Bundle.main` manually and silently fall back to `NSSound.beep()` on any miss. Crash-proof regardless of bundle layout.
2. Fix `build-and-run.sh` so the SwiftPM resource bundle is actually copied to where the manual lookup (and the default `Bundle.module` mainPath) expects it: `$APP_DIR/Contents/` — not `$APP_DIR/Contents/Resources/`.

Purpose: App must never crash on cycle completion on any user's machine; alarm sound should also actually play because the wav is shipped to the right location.
Output: Non-crashing alarm playback on any macOS 13+ machine.
</objective>

<context>
@.planning/STATE.md
@CLAUDE.md
@Sources/StandingDeskTimer/NotificationManager.swift
@build-and-run.sh

<interfaces>
<!-- Relevant existing contracts (no changes required) -->

From Sources/StandingDeskTimer/NotificationManager.swift:
```swift
class NotificationManager {
    static let shared: NotificationManager
    func requestAuthorization()
    func sendAlert(title: String, body: String)   // calls playAlarmSound()
    func notifyCycleChange(newState: TimerState)
    private func playAlarmSound()                 // <-- the only function we touch
}
```

SwiftPM-generated resource bundle name (fixed, derived from package + target name):
- `StandingDeskTimer_StandingDeskTimer.bundle`
- Contains `alarm.wav` at the bundle root.
- At runtime inside a shipped `.app`, expected path is:
  `Bundle.main.bundleURL/Contents/StandingDeskTimer_StandingDeskTimer.bundle/Contents/Resources/alarm.wav`
  (macOS-style nested resource bundle — SwiftPM wraps resources this way).
</interfaces>
</context>

<tasks>

<task type="auto">
  <name>Task 1: Make playAlarmSound() crash-proof by removing Bundle.module</name>
  <files>Sources/StandingDeskTimer/NotificationManager.swift</files>
  <action>
Replace the body of `private func playAlarmSound()` so it never references `Bundle.module`. The new implementation:

1. Get the app bundle URL: `let appBundleURL = Bundle.main.bundleURL`
2. Build the candidate resource-bundle URL:
   `let resourceBundleURL = appBundleURL.appendingPathComponent("Contents/StandingDeskTimer_StandingDeskTimer.bundle")`
3. Try to create a Bundle from that URL: `guard let resourceBundle = Bundle(url: resourceBundleURL) else { NSSound.beep(); return }`
4. Look up the wav inside that bundle:
   `guard let url = resourceBundle.url(forResource: "alarm", withExtension: "wav") else { NSSound.beep(); return }`
5. Play it, falling back to beep if `NSSound(contentsOf:byReference:)` returns nil:
   `if let sound = NSSound(contentsOf: url, byReference: false) { sound.play() } else { NSSound.beep() }`

Hard rules:
- Do NOT reference `Bundle.module` anywhere in this function — that's the whole point; it's the thing that crashes.
- Every failure path must silently fall back to `NSSound.beep()`. No fatalError, no force-unwraps, no throws.
- Keep the function signature `private func playAlarmSound()` unchanged.
- Do not touch any other function in this file. `sendAlert`, `notifyCycleChange`, `requestAuthorization` must remain byte-identical.
- No new imports needed — `Foundation` and `AppKit` are already imported.

Why this shape: `Bundle.main.bundleURL` resolves at runtime to the actual `.app` location on any user's machine — no hardcoded dev paths. SwiftPM nests resource bundles at `<app>/Contents/<Package>_<Target>.bundle` when its default `Bundle.module` mainPath is honored; we match that layout manually so Task 2's corrected copy target lines up with this lookup.
  </action>
  <verify>
    <automated>swift build -c release 2>&1 | tee /tmp/stanza-build.log && ! grep -q "Bundle\.module" Sources/StandingDeskTimer/NotificationManager.swift && grep -q "Bundle.main.bundleURL" Sources/StandingDeskTimer/NotificationManager.swift</automated>
  </verify>
  <done>
- `swift build -c release` succeeds.
- `Sources/StandingDeskTimer/NotificationManager.swift` contains no `Bundle.module` reference.
- `playAlarmSound()` uses `Bundle.main.bundleURL` + a nested `Bundle(url:)` lookup and falls back to `NSSound.beep()` on every failure path.
- No other function in the file changed.
  </done>
</task>

<task type="auto">
  <name>Task 2: Fix build-and-run.sh to copy resource bundle to Contents/ (not Contents/Resources/)</name>
  <files>build-and-run.sh</files>
  <action>
In `build-and-run.sh`, change the resource-bundle copy destination.

Current lines (around 36–40):
```
# Copy resource bundle if present
RESOURCE_BUNDLE=".build/release/StandingDeskTimer_StandingDeskTimer.bundle"
if [ -d "$RESOURCE_BUNDLE" ]; then
    cp -r "$RESOURCE_BUNDLE" "$RESOURCES_DIR/"
fi
```

Change the destination from `"$RESOURCES_DIR/"` to `"$APP_DIR/Contents/"`:
```
# Copy resource bundle if present (must live directly under Contents/, not Contents/Resources/,
# so Bundle.main-based lookup in NotificationManager finds it at:
#   <app>/Contents/StandingDeskTimer_StandingDeskTimer.bundle
RESOURCE_BUNDLE=".build/release/StandingDeskTimer_StandingDeskTimer.bundle"
if [ -d "$RESOURCE_BUNDLE" ]; then
    cp -r "$RESOURCE_BUNDLE" "$APP_DIR/Contents/"
fi
```

Hard rules:
- Only change this block. Do NOT touch: binary copy, icon generation (still writes to `$RESOURCES_DIR/AppIcon.icns`), Info.plist, codesign, pkill/open.
- Keep `RESOURCES_DIR` variable and its `mkdir -p` line intact — AppIcon.icns still needs it.
- Do not change shebang, `set -e`, or `APP_DIR`.
- Keep the script idempotent (the existing `rm -rf "$APP_DIR"` at the top already clears stale bundles).

Why: `Bundle.module`'s mainPath AND the Task 1 manual lookup both resolve to `<app>/Contents/<Package>_<Target>.bundle`. Copying it into `Contents/Resources/` put it one level too deep, so on non-dev machines no lookup path could find `alarm.wav`.
  </action>
  <verify>
    <automated>bash -n build-and-run.sh && ./build-and-run.sh >/tmp/stanza-run.log 2>&1 && test -d "/Applications/Stanza.app/Contents/StandingDeskTimer_StandingDeskTimer.bundle" && test -f "/Applications/Stanza.app/Contents/StandingDeskTimer_StandingDeskTimer.bundle/Contents/Resources/alarm.wav" && ! test -d "/Applications/Stanza.app/Contents/Resources/StandingDeskTimer_StandingDeskTimer.bundle"</automated>
  </verify>
  <done>
- `bash -n build-and-run.sh` passes (no syntax errors).
- Running `./build-and-run.sh` completes without error.
- `/Applications/Stanza.app/Contents/StandingDeskTimer_StandingDeskTimer.bundle/` exists.
- `alarm.wav` exists inside it (`.../Contents/Resources/alarm.wav`).
- `/Applications/Stanza.app/Contents/Resources/StandingDeskTimer_StandingDeskTimer.bundle/` does NOT exist (old wrong location is gone).
- `/Applications/Stanza.app/Contents/Resources/AppIcon.icns` still exists (icon generation untouched).
- App launches (menu bar icon appears) without crashing.
  </done>
</task>

</tasks>

<verification>
End-to-end validation after both tasks:

1. Clean build + install: `./build-and-run.sh` — no errors, app launches, Stanza icon appears in menu bar.
2. Resource layout check:
   - `test -f /Applications/Stanza.app/Contents/StandingDeskTimer_StandingDeskTimer.bundle/Contents/Resources/alarm.wav` → PASS
   - `! test -e /Applications/Stanza.app/Contents/Resources/StandingDeskTimer_StandingDeskTimer.bundle` → PASS (old location gone)
3. Source check: `! grep -q "Bundle\.module" Sources/StandingDeskTimer/NotificationManager.swift` → PASS
4. Crash-proof proof: Temporarily rename the bundle (`mv /Applications/Stanza.app/Contents/StandingDeskTimer_StandingDeskTimer.bundle{,.bak}`), trigger a cycle completion. App should log nothing catastrophic and fall back to system beep (not crash). Rename back after.
5. Happy path: With bundle in place, force a cycle completion (either wait, or use the Switch button in the menu). Custom alarm.wav should play, not the system beep.
</verification>

<success_criteria>
- `swift build -c release` succeeds.
- `./build-and-run.sh` produces `/Applications/Stanza.app` that launches without crashing.
- Menu bar icon visible; timer runs.
- Cycle completion on dev machine: plays `alarm.wav` (custom sound), no crash.
- Cycle completion with bundle artificially removed: plays system beep, no crash.
- Zero references to `Bundle.module` in `NotificationManager.swift`.
- Resource bundle lives at `<app>/Contents/StandingDeskTimer_StandingDeskTimer.bundle` (not under `Contents/Resources/`).
- No changes to TimerEngine, MenuView, AppDelegate, or state.json persistence format.
</success_criteria>

<output>
After completion, create `.planning/quick/260413-jhz-fix-cycle-complete-crash-on-other-machin/260413-jhz-SUMMARY.md` following the quick-task summary template.
</output>
