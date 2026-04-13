---
quick_id: 260413-kgx
description: Fix all HIGH and HIGH-MEDIUM findings from code review REVIEW.md
mode: quick
created: 2026-04-13
source: .planning/quick/REVIEW.md
findings_addressed:
  high: [HI-01, HI-02, HI-03, HI-04]
  medium: [ME-01, ME-02, ME-03, ME-04, ME-05, ME-06]
  skipped: [LO-01, LO-02, LO-03, LO-04, LO-05, IN-01, IN-02, IN-03]
files_modified:
  - Sources/StandingDeskTimer/AppDelegate.swift
  - Sources/StandingDeskTimer/TimerEngine.swift
  - Sources/StandingDeskTimer/MenuView.swift
  - Sources/StandingDeskTimer/NotificationManager.swift
---

<objective>
Close every HIGH and MEDIUM finding from `.planning/quick/REVIEW.md` with surgical, one-finding-per-commit fixes. No refactors beyond the fix. No new dependencies. No Xcode project. Must not break the existing `~/Library/Application Support/StandingDeskTimer/state.json` format (backward-compat required on `PersistedState` schema changes).

Purpose: Tighten correctness in timer crediting, lifecycle cleanup, threading, and state restoration — the review called out real user-visible drift (~2-3 min/day daily totals error), latent crash vectors on sleep/wake, and confusing post-restart UX.

Output: 10 atomic commits (one per finding) + 1 build verification commit. All HIGH and MEDIUM findings closed. Build still green via `./build-and-run.sh`.
</objective>

<context>
@.planning/quick/REVIEW.md
@CLAUDE.md
@Sources/StandingDeskTimer/AppDelegate.swift
@Sources/StandingDeskTimer/TimerEngine.swift
@Sources/StandingDeskTimer/MenuView.swift
@Sources/StandingDeskTimer/NotificationManager.swift

<execution_rules>
- ONE finding = ONE commit. Never bundle findings.
- Commit message format: `fix(260413-kgx): <finding-id> <short description>`
- Do not touch LOW/INFO findings even if tempting.
- Preserve existing comments unless the fix contradicts them; update comments to match new behavior.
- Backward-compat test for state.json: after ME-02, ensure decoding a PRE-change state.json (no `wasPaused` key) still works.
</execution_rules>
</context>

<tasks>

<task type="auto">
  <name>Task 1 (HI-04): Remove duplicate willTerminate observer</name>
  <files>Sources/StandingDeskTimer/AppDelegate.swift</files>
  <action>Delete lines 56-61 (the `NotificationCenter.default.addObserver` call registering for `NSApplication.willTerminateNotification`). `AppDelegate` is already `NSApplicationDelegate`, so `applicationWillTerminate(_:)` is invoked automatically by AppKit — the observer is redundant and causes double `engine.saveState()` on quit. Do NOT delete the `applicationWillTerminate(_:)` method at lines 114-116; that is the canonical path. No other changes in this task.</action>
  <verify>
    <automated>grep -c "NSApplication.willTerminateNotification" Sources/StandingDeskTimer/AppDelegate.swift | grep -q '^0$'</automated>
  </verify>
  <done>Observer removed; `applicationWillTerminate(_:)` delegate method remains and still saves state; `./build-and-run.sh` succeeds.</done>
</task>

<task type="auto">
  <name>Task 2 (ME-06): Log fallback when resource bundle missing in playAlarmSound</name>
  <files>Sources/StandingDeskTimer/NotificationManager.swift</files>
  <action>In `playAlarmSound()` (lines 62-78), add diagnostic `print(...)` calls on each fallback path so a future Swift toolchain bump that changes the SPM bundle naming doesn't silently degrade to `NSSound.beep()` unnoticed. Specifically:
  1. When `Bundle(url: resourceBundleURL)` returns nil → `print("[NotificationManager] Resource bundle not found at \(resourceBundleURL.path); falling back to beep")`
  2. When `resourceBundle.url(forResource:withExtension:)` returns nil → `print("[NotificationManager] alarm.wav missing in resource bundle; falling back to beep")`
  3. When `NSSound(contentsOf:byReference:)` returns nil → `print("[NotificationManager] NSSound failed to load \(url.path); falling back to beep")`
Do NOT change the fallback behavior itself — still call `NSSound.beep()`. Do NOT add the "search Contents/Resources/ as last resort" behavior suggested in the review; logging alone is sufficient for a personal tool.</action>
  <verify>
    <automated>grep -c "falling back to beep" Sources/StandingDeskTimer/NotificationManager.swift | awk '$1>=3{exit 0} {exit 1}'</automated>
  </verify>
  <done>Three print statements added covering each fallback branch. Build succeeds. No behavioral change when bundle is present.</done>
</task>

<task type="auto">
  <name>Task 3 (ME-04): Tighten parseTimeInput to use explicit guard let</name>
  <files>Sources/StandingDeskTimer/MenuView.swift</files>
  <action>In `parseTimeInput(_:)` lines 248-255, replace the `?? -1` fallbacks with explicit `guard let` to make intent clear. The outer `allSatisfy(\.isNumber)` guard already ensures these parses succeed, so `guard let` paths are unreachable in practice — but they document intent and remove the dead `mm >= 0` check's reliance on the `-1` sentinel. Change:
```swift
case 3:
    // "430" → 4:30
    mm = Int(trimmed.prefix(1)) ?? -1
    ss = Int(trimmed.suffix(2)) ?? -1
case 4:
    // "1230" → 12:30
    mm = Int(trimmed.prefix(2)) ?? -1
    ss = Int(trimmed.suffix(2)) ?? -1
```
to:
```swift
case 3:
    // "430" → 4:30
    guard let m = Int(trimmed.prefix(1)), let s = Int(trimmed.suffix(2)) else { return nil }
    mm = m; ss = s
case 4:
    // "1230" → 12:30
    guard let m = Int(trimmed.prefix(2)), let s = Int(trimmed.suffix(2)) else { return nil }
    mm = m; ss = s
```
Do NOT change the single-separator branch or the 1/2-char branch. Do NOT change the `mm >= 0` validation on line 261 (it's harmless now but removing it is scope creep).</action>
  <verify>
    <automated>grep -c '?? -1' Sources/StandingDeskTimer/MenuView.swift | grep -q '^0$'</automated>
  </verify>
  <done>No `?? -1` sentinels remain in `parseTimeInput`. Build succeeds. "4" still parses to 240s, "430" to 270s, "1230" to 750s.</done>
</task>

<task type="auto">
  <name>Task 4 (ME-03): Remove duplicate RunLoop registration for timers</name>
  <files>Sources/StandingDeskTimer/AppDelegate.swift, Sources/StandingDeskTimer/TimerEngine.swift</files>
  <action>`Timer.scheduledTimer(withTimeInterval:repeats:block:)` already adds the timer to the current run loop. The explicit `RunLoop.main.add(...)` afterwards is a double-registration. We DO need `.common` mode though, so the timers keep ticking while the menu is being tracked. Switch to `Timer(timeInterval:repeats:block:)` (non-scheduling initializer) and add to `RunLoop.main` exactly once in `.common`.

In `AppDelegate.swift` lines 44-47 (tickTimer), change:
```swift
tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
    self?.updateStatusBarTitle()
}
RunLoop.main.add(tickTimer!, forMode: .common)
```
to:
```swift
let tt = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
    self?.updateStatusBarTitle()
}
RunLoop.main.add(tt, forMode: .common)
tickTimer = tt
```

Apply the same pattern to `persistTimer` (lines 50-53) in AppDelegate.

In `TimerEngine.swift` `startTimer()` lines 133-138, apply the same pattern:
```swift
private func startTimer() {
    let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
        self?.tick()
    }
    RunLoop.main.add(t, forMode: .common)
    timer = t
}
```
No behavior change expected — timers continue to fire every second in all runloop modes including menu tracking.</action>
  <verify>
    <automated>swift build 2>&1 | tee /tmp/kgx-me03-build.log; test ${PIPESTATUS[0]} -eq 0</automated>
  </verify>
  <done>All three timers use `Timer(...)` + single `RunLoop.main.add(_:forMode: .common)`. `swift build` succeeds. App still updates menu bar title every second.</done>
</task>

<task type="auto">
  <name>Task 5 (HI-02): Store and unregister hotkey + event handler refs</name>
  <files>Sources/StandingDeskTimer/AppDelegate.swift</files>
  <action>Currently `InstallEventHandler` is called with a `nil` out-param (line 143), so the handler ref is discarded and can never be removed. `RegisterEventHotKey` stores its ref in `hotKeyRef` but nothing ever calls `UnregisterEventHotKey`. Fix:

1. Add a property near `hotKeyRef` (line 16):
```swift
private var hotKeyEventHandler: EventHandlerRef?
```

2. In `registerGlobalHotKey()` (line 143), change the final `nil` to `&hotKeyEventHandler`:
```swift
InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPtr, &hotKeyEventHandler)
```

3. In `applicationWillTerminate(_:)` (currently line 114-116), add cleanup BEFORE `engine.saveState()`:
```swift
func applicationWillTerminate(_ notification: Notification) {
    if let ref = hotKeyRef {
        UnregisterEventHotKey(ref)
        hotKeyRef = nil
    }
    if let h = hotKeyEventHandler {
        RemoveEventHandler(h)
        hotKeyEventHandler = nil
    }
    engine.saveState()
}
```

Do NOT change `Unmanaged.passUnretained` to `passRetained` — the lifecycle is still bounded by AppDelegate for this app (singleton until quit). The review flagged this as a footgun for FUTURE refactors, not a live bug.</action>
  <verify>
    <automated>grep -q "UnregisterEventHotKey" Sources/StandingDeskTimer/AppDelegate.swift && grep -q "RemoveEventHandler" Sources/StandingDeskTimer/AppDelegate.swift && grep -q "hotKeyEventHandler" Sources/StandingDeskTimer/AppDelegate.swift</automated>
  </verify>
  <done>`hotKeyEventHandler` stored via `InstallEventHandler` out-param. `UnregisterEventHotKey` + `RemoveEventHandler` called in `applicationWillTerminate`. `swift build` succeeds.</done>
</task>

<task type="auto">
  <name>Task 6 (HI-03): Hop sleep/wake observer handler to main thread</name>
  <files>Sources/StandingDeskTimer/AppDelegate.swift</files>
  <action>`NSWorkspace.screensDidSleepNotification` and related power events are not documented to be delivered on the main thread. `systemDidSleep(_:)` currently calls `engine.pause()` which mutates `@Published` properties and invalidates a `Timer` — both of which MUST happen on the thread that scheduled the timer (main). Wrap the body in `DispatchQueue.main.async`.

Change `systemDidSleep(_:)` (lines 93-100) to:
```swift
@objc private func systemDidSleep(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in
        guard let self, self.engine.isRunning else { return }
        self.engine.pause()
        self.engine.saveState()
    }
}
```

Keep the comment about "We intentionally do NOT auto-resume on wake" from the original. No other changes to observer registration — both observer names still fire this same selector.</action>
  <verify>
    <automated>grep -A 6 "func systemDidSleep" Sources/StandingDeskTimer/AppDelegate.swift | grep -q "DispatchQueue.main.async"</automated>
  </verify>
  <done>`systemDidSleep(_:)` body wrapped in `DispatchQueue.main.async { [weak self] in ... }`. `swift build` succeeds. App still pauses when Mac sleeps.</done>
</task>

<task type="auto">
  <name>Task 7 (ME-05): Call rolloverTodayIfNeeded from menu bar tick</name>
  <files>Sources/StandingDeskTimer/TimerEngine.swift, Sources/StandingDeskTimer/AppDelegate.swift</files>
  <action>Currently `rolloverTodayIfNeeded()` is private and only called from `tick()`. If the user pauses at 11:55pm and doesn't resume until 9am, the menu bar shows yesterday's totals all morning.

1. In `TimerEngine.swift`, expose the rollover check:
   - Change `private func rolloverTodayIfNeeded()` (line 186) to `func rolloverTodayIfNeeded()` (internal, so AppDelegate can call it).
   - Leave the implementation unchanged.

2. In `AppDelegate.swift`, inside the `tickTimer` block (the one that calls `updateStatusBarTitle()` every second, modified in Task 4), add a rollover call BEFORE the title update:
```swift
let tt = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
    self?.engine.rolloverTodayIfNeeded()
    self?.updateStatusBarTitle()
}
```
The menu bar tick runs every second regardless of engine running state, so rollover fires on the first tick after midnight even if the timer is paused. `rolloverTodayIfNeeded` is cheap (one `DateFormatter` call) — no throttling needed.</action>
  <verify>
    <automated>grep -q "engine.rolloverTodayIfNeeded" Sources/StandingDeskTimer/AppDelegate.swift && ! grep -q "private func rolloverTodayIfNeeded" Sources/StandingDeskTimer/TimerEngine.swift</automated>
  </verify>
  <done>`rolloverTodayIfNeeded` is internal-visibility and called from the AppDelegate tickTimer each second. `swift build` succeeds.</done>
</task>

<task type="auto">
  <name>Task 8 (HI-01): Fix tick() to credit seconds actually spent in the mode</name>
  <files>Sources/StandingDeskTimer/TimerEngine.swift</files>
  <action>Current `tick()` (lines 145-161) credits the mode BEFORE checking `currentSeconds > 0`, which over-credits the outgoing mode by ~1s per cycle and under-credits the incoming mode by ~1s. Over a day that's ~2-3 minutes of drift in the totals displayed in the menu.

Replace `tick()` with:
```swift
private func tick() {
    rolloverTodayIfNeeded()
    if currentSeconds > 0 {
        // Credit the mode that owns this second, then tick down.
        switch state {
        case .sitting: todaySittingSeconds += 1
        case .standing: todayStandingSeconds += 1
        case .paused: break
        }
        currentSeconds -= 1
    } else {
        advanceCycle()
        onCycleComplete?()
    }
}
```

Update the pre-existing comment: replace "Credit the active mode for this second *before* advancing, so the final tick of a cycle counts toward the mode that just finished." with "Credit the mode that owns this second, then tick down. Only credit when seconds remain so we don't over-credit the outgoing mode on the cycle boundary (see HI-01)."

Do NOT touch `advanceCycle()`. Do NOT change `rolloverTodayIfNeeded` ordering.</action>
  <verify>
    <automated>swift build 2>&1 | tail -5; test ${PIPESTATUS[0]} -eq 0</automated>
  </verify>
  <done>`tick()` only credits inside the `currentSeconds > 0` branch. Comment updated. Build succeeds. Smoke: 30-min sitting cycle credits exactly 1799 seconds to sitting + 1 tick to advance (the 00:00 tick is now uncredited), then 15-min standing cycle credits exactly 899 seconds to standing. Acceptable drift: zero over-credit per cycle.</done>
</task>

<task type="auto">
  <name>Task 9 (ME-02): Persist paused flag and restore paused visual state</name>
  <files>Sources/StandingDeskTimer/TimerEngine.swift</files>
  <action>Currently `saveState()` writes `state == .paused ? previousState : state` as `state`, so on restore the UI loses the paused indicator (menu bar shows the active-mode icon without the pause composite). Add a `wasPaused` flag with backward-compat decoding.

1. Update `PersistedState` (lines 210-215) to include `wasPaused`:
```swift
struct PersistedState: Codable {
    let state: TimerState          // the active mode (never .paused on disk)
    let currentSeconds: Int
    let isRunning: Bool
    let savedAt: Date
    let wasPaused: Bool?           // optional for backward compat with pre-kgx state.json

    enum CodingKeys: String, CodingKey {
        case state, currentSeconds, isRunning, savedAt, wasPaused
    }
}
```
Note: making `wasPaused` `Optional` makes `JSONDecoder` tolerate its absence in older files automatically (no custom init needed). The default for old files is `nil`, which we treat as `false` on restore.

2. In `saveState()` (lines 224-235), persist the flag:
```swift
func saveState() {
    let ps = PersistedState(
        state: state == .paused ? previousState : state,
        currentSeconds: currentSeconds,
        isRunning: isRunning,
        savedAt: Date(),
        wasPaused: state == .paused
    )
    if let data = try? JSONEncoder().encode(ps) {
        try? data.write(to: stateFileURL)
    }
    persistTodayTotals()
}
```

3. In `restoreState()` (lines 237-255), after setting `currentSeconds` and `isRunning`, honor the flag:
```swift
state = ps.state
previousState = ps.state
currentSeconds = adjustedSeconds
isRunning = false  // Always start paused; user must re-engage

// If the user had explicitly paused before quit, restore the paused UI state
// so the menu bar shows the pause composite. Pre-kgx state.json files omit
// this flag — default to false (treat as "was running, user must re-engage").
if ps.wasPaused == true {
    previousState = ps.state
    state = .paused
}
```

4. Do NOT change the `isRunning = false` line — we still require user re-engagement on every launch.</action>
  <verify>
    <automated>swift build 2>&1 | tail -5; test ${PIPESTATUS[0]} -eq 0</automated>
  </verify>
  <done>`PersistedState` has optional `wasPaused: Bool?`. `saveState` writes the flag. `restoreState` restores `state = .paused` when flag was true. Old state.json files (no `wasPaused` key) decode successfully and behave as before (restore in active-mode, isRunning=false). Build succeeds.</done>
</task>

<task type="auto">
  <name>Task 10 (ME-01): Advance cycle during restoreState when elapsed exceeds remaining</name>
  <files>Sources/StandingDeskTimer/TimerEngine.swift</files>
  <action>If `elapsed > ps.currentSeconds` on restore, user is stuck at `00:00` in the old mode. Should advance through however many cycles elapsed covers and leave the user in the correct mode with the correct remainder.

Modify `restoreState()` (lines 237-255). Between computing `elapsed` and setting `state`, add cycle-advance logic:

```swift
func restoreState() {
    guard let data = try? Data(contentsOf: stateFileURL),
          let ps = try? JSONDecoder().decode(PersistedState.self, from: data) else {
        return
    }

    let elapsed = Int(Date().timeIntervalSince(ps.savedAt))
    var restoredState = ps.state
    var adjustedSeconds = ps.currentSeconds

    if ps.isRunning && elapsed > 0 {
        // Walk forward through cycles until the remaining elapsed time fits
        // within the current cycle. Each iteration consumes one full cycle.
        var remaining = elapsed
        while remaining >= adjustedSeconds {
            remaining -= adjustedSeconds
            // Flip mode and reset to that mode's full duration
            switch restoredState {
            case .sitting:
                restoredState = .standing
                adjustedSeconds = TimerEngine.standingDuration
            case .standing:
                restoredState = .sitting
                adjustedSeconds = TimerEngine.sittingDuration
            case .paused:
                // saveState never writes .paused as `state`, but handle defensively.
                restoredState = .standing
                adjustedSeconds = TimerEngine.standingDuration
            }
        }
        adjustedSeconds -= remaining
    }

    state = restoredState
    previousState = restoredState
    currentSeconds = adjustedSeconds
    isRunning = false  // Always start paused; user must re-engage

    // Honor the paused flag (added in ME-02)
    if ps.wasPaused == true {
        previousState = restoredState
        state = .paused
    }
}
```

Key invariants:
- Only advance cycles if the saved state was `isRunning` — if paused, the clock didn't move while the app was gone, so the old `adjustedSeconds = ps.currentSeconds` behavior is correct and preserved.
- Loop is bounded: each iteration consumes at least 900 seconds (standing, shortest cycle), so `elapsed / 900` iterations max — even after a week off, ~672 iterations, instant.
- Does NOT fire `onCycleComplete?()` — we don't want 40 missed notifications to queue. Silent advance only.
- `isRunning = false` preserved — user must re-engage regardless.
- ME-02 `wasPaused` handling still applies AFTER cycle-advance (though in practice `ps.isRunning` being true means `wasPaused` was false; keeping the check for defensive symmetry).</action>
  <verify>
    <automated>swift build 2>&1 | tail -5; test ${PIPESTATUS[0]} -eq 0</automated>
  </verify>
  <done>`restoreState` walks cycles forward when `elapsed > currentSeconds` and `isRunning` was true. Paused state.json files restore unchanged (no cycle walk). Build succeeds. Smoke: save state with sitting/120s/running, wait 15 min (900s elapsed), restore → should be standing with ~780s left (900 remaining in standing cycle minus 120 consumed from sit). Actually: 120 consumed → flip to standing 900s, remaining = 900-120 = 780. Wait, recount: elapsed=900, adjustedSeconds=120 → remaining=900, loop: remaining(900)>=adjustedSeconds(120) → remaining=780, flip to standing, adjustedSeconds=900. Loop: remaining(780)>=adjustedSeconds(900)? No. adjustedSeconds -= remaining → 900-780=120. Result: standing with 120s left. isRunning=false.</done>
</task>

<task type="checkpoint:human-verify" gate="blocking">
  <name>Task 11: Build + smoke verify</name>
  <what-built>All 10 HIGH/MEDIUM fixes applied across AppDelegate, TimerEngine, MenuView, NotificationManager.</what-built>
  <how-to-verify>
    Run automated checks first:
    1. `./build-and-run.sh` — must produce `/tmp/StandingDeskTimer.app` and launch without crash.
    2. `swift build` in repo root — exit 0, no warnings introduced by these fixes (existing warnings OK).
    3. Backward-compat check: before launching, back up existing state.json:
       `cp ~/Library/Application\ Support/StandingDeskTimer/state.json /tmp/state-pre-kgx.json 2>/dev/null || true`
       Then launch the rebuilt app. If the backed-up file existed, verify the app loaded it without error (check console: no "Failed to decode" messages).

    Then manual smoke (user):
    1. Menu bar icon visible, shows correct mode symbol + countdown.
    2. Click icon → menu panel opens, shows ring + countdown + controls.
    3. Click pause → timer stops, pause composite icon appears in menu bar.
    4. Quit app (menu → x button). Relaunch. Verify: menu bar still shows pause composite (ME-02 working).
    5. Press Ctrl+Shift+Cmd+S → timer toggles. Press again → toggles. Quit app → verify no crash log (HI-02 cleanup ran).
    6. Set timer to 5s, let it fire cycle-complete → notification + alarm sound. Confirm daily totals increment by ~4s for the completed mode (not 5s — HI-01 fix).

    Expected console output additions:
    - `[NotificationManager] Resource bundle not found ...` should NOT appear (bundle exists in normal builds). If it DOES appear, ME-06 logging is working as intended — investigate.
  </how-to-verify>
  <resume-signal>Type "approved" after build + manual smoke pass, or describe issues with finding-ID reference.</resume-signal>
</task>

</tasks>

<verification>
Each finding closed by its named commit. After Task 11:
- `git log --oneline` shows 10 fix commits + 1 verify commit, each referencing a finding ID (HI-XX / ME-XX).
- `./build-and-run.sh` succeeds end-to-end.
- Existing state.json (if present pre-change) still decodes.
- No regressions in core flows: start, pause, switch, cycle-complete, quit, relaunch.
</verification>

<success_criteria>
- [ ] HI-01 through HI-04: all 4 HIGH findings closed with one commit each
- [ ] ME-01 through ME-06: all 6 MEDIUM findings closed with one commit each
- [ ] Each commit message follows `fix(260413-kgx): <ID> <short description>`
- [ ] `./build-and-run.sh` exits 0 and app launches
- [ ] Old state.json (pre-ME-02 format) decodes without error
- [ ] No LOW/INFO findings addressed (out of scope)
- [ ] `git log --oneline -12` shows 11 atomic commits on top of `da2f8ea`
</success_criteria>

<output>
After completion, update `.planning/STATE.md` to append a new row to "Quick Tasks Completed" with quick_id `260413-kgx`, commit range, and brief description.
</output>
