---
phase: quick-code-review
reviewed: 2026-04-13T00:00:00Z
depth: standard
files_reviewed: 6
files_reviewed_list:
  - Sources/StandingDeskTimer/main.swift
  - Sources/StandingDeskTimer/AppDelegate.swift
  - Sources/StandingDeskTimer/TimerEngine.swift
  - Sources/StandingDeskTimer/MenuView.swift
  - Sources/StandingDeskTimer/NotificationManager.swift
  - Package.swift
findings:
  critical: 0
  high: 4
  medium: 6
  low: 5
  info: 3
  total: 18
status: issues_found
---

# Standing Desk Timer: Code Review Report

**Reviewed:** 2026-04-13
**Depth:** standard
**Files Reviewed:** 6
**Status:** issues_found

## Summary

Overall the codebase is tight, well-commented, and shows good Swift idioms (weak self in closures, `[weak self]` in Timer callbacks, guarded optionals). The biggest real risks are all about edge cases in timer/cycle accounting and lifecycle cleanup, not crashes. Key concerns:

1. `tick()` credits the cycle mode *before* it checks for cycle end at `currentSeconds == 0`, so the "final" tick after a cycle boundary can double-credit or miscredit seconds. A related issue: when `advanceCycle()` fires from `tick()`, the *next* tick still uses the newly-switched state but credits the wrong totals under some transitions.
2. Global hotkey is registered but never unregistered, and the event handler is installed without storing the handler ref.
3. `NotificationCenter` / `NSWorkspace` observers are registered but never removed.
4. Sleep/wake observers will fire `pause()` off-main (NSWorkspace posts on its own queue in some cases), which mutates `@Published` properties and a `Timer` — not guaranteed main-thread safe.
5. `restoreState()` can restore `adjustedSeconds == 0` which will cause the very next tick to fire `onCycleComplete` with no notification previously shown — but the new state is whatever was persisted, not the next cycle. Minor but user-visible bug.
6. `resetCurrent()` while paused resets to the *paused mode's* duration but leaves `state == .paused` — correct, but the `previousState` logic could desync if called right after an earlier switch.

Nothing is an imminent crash risk. The recent Bundle.module/resource bundle fix in `NotificationManager` looks correct. No hardcoded secrets, no injection vectors, no force unwraps that are reachable (two `timer!` accesses are post-assignment on the same line).

---

## HIGH

### HI-01: Timer tick credits the wrong mode on cycle boundary

**File:** `Sources/StandingDeskTimer/TimerEngine.swift:145-161`

**Issue:** `tick()` increments `todaySittingSeconds` / `todayStandingSeconds` based on `state` *before* decrementing `currentSeconds` and checking for cycle completion. On the final tick of a cycle:

- Tick N enters with `currentSeconds == 0` (set last tick), credits the *old* mode (correct), then calls `advanceCycle()` which changes `state`. The previous tick at `currentSeconds == 1` credits the old mode, then decrements to 0. So at the boundary itself, the tick where `advanceCycle` runs *also* credits a second to the old mode before switching. That is effectively one extra credited second per cycle to the outgoing mode, and the new mode's first visible second (15:00 → 14:59) is *not* credited because `currentSeconds > 0` branch still runs right before the new state takes effect on the following tick.

Actually re-reading: when `currentSeconds == 0` we fall to the `else` branch, `advanceCycle()` flips to `.standing` and sets `currentSeconds = standingDuration`. Next tick credits `.standing` and decrements. So the old mode gets credited for one tick while the countdown shows `00:00`, but no tick credited `.standing` for the display second `15:00`. Net effect: every cycle over-credits the outgoing mode by ~1s and under-credits the incoming mode by ~1s. Small but real drift over a day (~2-3 minutes).

**Why it matters:** Daily totals the user sees in the menu are slightly wrong. Not a crash, but this is literally what the app displays.

**Fix:** Credit *after* decrement, or move the credit into the `if currentSeconds > 0` branch so you only credit a second actually spent in that mode:
```swift
private func tick() {
    rolloverTodayIfNeeded()
    if currentSeconds > 0 {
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

---

### HI-02: Global hotkey and Carbon event handler never unregistered

**File:** `Sources/StandingDeskTimer/AppDelegate.swift:120-145`

**Issue:** `RegisterEventHotKey` returns a handler ref stored in `hotKeyRef`, but `InstallEventHandler` also returns an `EventHandlerRef` via an out-param which is passed as `nil` (line 143 — the final `nil`). The event handler captures `self` via `Unmanaged.passUnretained`, and there is no `UnregisterEventHotKey` / `RemoveEventHandler` call anywhere. On quit the process dies so it doesn't leak in practice, but if this app ever gets restarted without a process exit (e.g. during development `applicationWillTerminate` cycles, or future refactors), you'd register a second hotkey handler and the `Unmanaged.passUnretained` pointer would dangle.

**Why it matters:** Latent crash risk if `AppDelegate` is ever recreated. Also `passUnretained` with no lifecycle guarantee is a footgun — a future refactor that makes AppDelegate non-singleton will crash.

**Fix:** Store the `EventHandlerRef`:
```swift
private var hotKeyEventHandler: EventHandlerRef?
// ...
InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventType, selfPtr, &hotKeyEventHandler)
```
And add cleanup in `applicationWillTerminate`:
```swift
if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
if let h = hotKeyEventHandler { RemoveEventHandler(h) }
```

---

### HI-03: Sleep/wake observers fire on NSWorkspace's notification queue, not guaranteed main

**File:** `Sources/StandingDeskTimer/AppDelegate.swift:77-100`

**Issue:** `NSWorkspace.shared.notificationCenter` delivers on the posting thread. `willSleepNotification` is documented as posted on the main thread in practice, but `screensDidSleepNotification` and system-level power events have historically been delivered off-main on some macOS versions. `systemDidSleep(_:)` calls `engine.pause()` which mutates `@Published` properties and invalidates a `Timer` that was scheduled on the main run loop. Timer invalidation must happen on the thread that scheduled it — otherwise it's undefined behavior and you get silent failures or crashes.

**Why it matters:** Intermittent, hard-to-reproduce bug. Could manifest as a crash or a stuck timer after waking from sleep.

**Fix:** Hop to main explicitly:
```swift
@objc private func systemDidSleep(_ notification: Notification) {
    DispatchQueue.main.async { [weak self] in
        guard let self, self.engine.isRunning else { return }
        self.engine.pause()
        self.engine.saveState()
    }
}
```

---

### HI-04: `NSApplication.willTerminateNotification` observer duplicates AppDelegate method

**File:** `Sources/StandingDeskTimer/AppDelegate.swift:56-61, 114-116`

**Issue:** `AppDelegate` is already the `NSApplicationDelegate`, so `applicationWillTerminate(_:)` is called automatically. Registering an *additional* NotificationCenter observer targeting `#selector(applicationWillTerminate(_:))` means the method gets called twice on quit: once by AppKit's delegate dispatch, once by the notification observer. `engine.saveState()` runs twice. Harmless today because `saveState()` is idempotent, but it's confusing and the observer is never removed.

**Why it matters:** Double-save on quit. Future `saveState()` changes (e.g. logging, analytics, incrementing a counter) could break. Also observer leak.

**Fix:** Delete lines 56-61 entirely — the delegate method is enough. If you want the observer pattern, remove the delegate method and keep the observer, and remove the observer in `applicationWillTerminate`.

---

## MEDIUM

### ME-01: `restoreState()` doesn't advance cycle when saved cycle has elapsed

**File:** `Sources/StandingDeskTimer/TimerEngine.swift:237-255`

**Issue:** If the app was killed mid-cycle while running, `adjustedSeconds = max(0, ps.currentSeconds - elapsed)`. If `elapsed > ps.currentSeconds`, user comes back to `00:00` stuck in the old state, paused. Should advance to the next cycle (or as many cycles as elapsed covers) or at minimum fire the cycle-complete notification and flip state.

**Why it matters:** User closes laptop with 2 minutes left on "Sit", opens it 40 minutes later, sees "Sit 00:00 paused" — confusing and wrong. Expected: should be in "Stand" mode (or have completed a full cycle).

**Fix:** Loop through elapsed seconds subtracting cycles and calling `advanceCycle()` until remaining elapsed fits within the current cycle, then set `currentSeconds` to the remainder. Keep `isRunning = false` as you already do.

---

### ME-02: `saveState()` persists `previousState` as `state` when paused, losing paused flag

**File:** `Sources/StandingDeskTimer/TimerEngine.swift:224-235`

**Issue:** When paused, you save `previousState` as `state` and `isRunning = false`. On restore, `state = ps.state` (the active mode, not `.paused`) and `isRunning = false` — so the restored UI shows the active mode with a non-running clock, not the paused visual state. Compare to the intent documented elsewhere ("paused in sitting" vs "paused in standing" glanceability): after a relaunch, the user loses the "paused" indicator entirely. The timer is effectively paused (isRunning=false) but the UI treats it as running-but-not-ticking.

**Why it matters:** Menu bar shows the sitting/standing icon without the pause composite after a restart. User may not realize timer is paused.

**Fix:** Persist a separate `wasPaused: Bool` flag, or persist `state` as-is (`.paused`) and also persist `previousState`. Add backward-compat path that tolerates missing `wasPaused` (default false).

---

### ME-03: `Timer.scheduledTimer` + `RunLoop.main.add` double-registration

**File:** `Sources/StandingDeskTimer/AppDelegate.swift:44-53`, `TimerEngine.swift:133-138`

**Issue:** `Timer.scheduledTimer(withTimeInterval:repeats:block:)` already adds the timer to the current run loop in `.default` mode. Then calling `RunLoop.main.add(timer, forMode: .common)` adds it *again* in `.common`. The timer fires correctly (because `.common` includes tracking mode — desired), but you now have the timer registered twice. It happens to only fire once per tick interval because `Timer` dedupes by identity, but the explicit double-add is a code smell and can mask bugs if anyone ever switches from `scheduledTimer` to `Timer(timeInterval:...)`.

**Why it matters:** Minor. Mostly a maintenance hazard.

**Fix:** Use `Timer(timeInterval:repeats:block:)` (not `scheduledTimer`) and add it once to `RunLoop.main` in `.common`. Or just drop the `RunLoop.main.add` line — for a tick that only needs to fire in default mode, `scheduledTimer` alone is fine. If you need `.common` (menu tracking), use `Timer(...)` + single add.

---

### ME-04: `editBuffer` parse returns wrong MM value when `Int(prefix)` silently returns nil for "00X"

**File:** `Sources/StandingDeskTimer/MenuView.swift:248-255`

**Issue:** `Int(trimmed.prefix(1)) ?? -1` on a 3-char input — if `allSatisfy(\.isNumber)` passed, this is safe. But the fallback `?? -1` plus the later `mm >= 0` check means a parse failure silently becomes "input rejected" with no user feedback. Also: `"000"` → `mm = 0, ss = 00` → 0 seconds → clamped to 1. A user entering `000` gets 1 second of timer, surprising.

**Why it matters:** Minor UX issue. `parseTimeInput` is correct for all realistic input but silently accepts nonsense like `"099"` → `0:99` → rejected (ss > 59, good). `"050"` → `0:50` → 50s → works. The `?? -1` dead paths can't actually be reached given `allSatisfy(\.isNumber)`, but they obscure intent.

**Fix:** Force-unwrap with `!` (safe after the `allSatisfy(\.isNumber)` guard) or use `guard let` to make the intent explicit:
```swift
case 3:
    guard let m = Int(trimmed.prefix(1)), let s = Int(trimmed.suffix(2)) else { return nil }
    mm = m; ss = s
```

---

### ME-05: `todayKey` rollover missed when app is idle past midnight

**File:** `Sources/StandingDeskTimer/TimerEngine.swift:186-193`

**Issue:** `rolloverTodayIfNeeded()` is only called from inside `tick()`. If the app is paused at 11:55pm and stays paused until 9am, the totals never roll over — user wakes up and sees yesterday's totals on the menu bar. First `tick()` after resume will roll over, but if user never resumes, the menu `formatMinutes(engine.todaySittingSeconds)` still shows yesterday's data.

**Why it matters:** Menu display is wrong overnight for users who pause at EOD.

**Fix:** Also call `rolloverTodayIfNeeded()` from the menu-bar `tickTimer` in AppDelegate (fires every second regardless of engine running state), or from `updateStatusBarTitle()`, or register a calendar day-change notification (`NSCalendarDayChanged`).

---

### ME-06: `Bundle.main` resource path assumes SPM's mangled bundle name

**File:** `Sources/StandingDeskTimer/NotificationManager.swift:63-77`

**Issue:** Hardcoded `"Contents/StandingDeskTimer_StandingDeskTimer.bundle"`. This is SPM's naming convention today, but it is not guaranteed across Swift toolchain versions — the manifest target name and module name collision scheme has changed before. Falls back to `NSSound.beep()` gracefully if the bundle is missing (good), but silent fallback means a toolchain upgrade could break the alarm sound without any visible symptom besides "it beeps now."

**Why it matters:** This is exactly the bug that was just fixed. The next Swift version bump could reintroduce it.

**Fix:** Log the fallback path so you notice: `print("[NotificationManager] Resource bundle not found at \(resourceBundleURL.path); falling back to beep")`. Also consider searching `Contents/Resources/` and `Contents/` at runtime for any `*.bundle` containing `alarm.wav` as a last resort.

---

## LOW

### LO-01: `NSSound` instance is dropped at end of `playAlarmSound()` — may cut off

**File:** `Sources/StandingDeskTimer/NotificationManager.swift:73-74`

**Issue:** `NSSound` must be retained for the duration of playback. `sound.play()` is async; once the function returns, `sound` goes out of scope and ARC may deallocate mid-playback. In practice `NSSound.play()` retains itself briefly, but it's not documented to do so.

**Fix:** Store on `NotificationManager` as a property: `private var currentSound: NSSound?`.

---

### LO-02: `@Published` mutations in `TimerEngine` from Timer callback assumed main

**File:** `Sources/StandingDeskTimer/TimerEngine.swift:133-138`

**Issue:** Timer is scheduled from whatever thread calls `startTimer()`. If `start()` is ever invoked from a non-main context (e.g. the Carbon hotkey handler — which does hop to main correctly today, but others might not), the timer callback fires on that thread, and `@Published` mutations off-main will emit SwiftUI runtime warnings / potential hangs.

**Fix:** Document that `start()` must be called on main, or force main inside `startTimer`: `Timer.scheduledTimer(...) { [weak self] _ in DispatchQueue.main.async { self?.tick() } }`.

---

### LO-03: `resetCurrent()` ignores `activeMode` helper

**File:** `Sources/StandingDeskTimer/TimerEngine.swift:104-111`

**Issue:** Open-coded the "if paused, use previousState" dance — you already have `activeMode` for this. Minor duplication.

**Fix:**
```swift
func resetCurrent() {
    currentSeconds = (activeMode == .standing) ? TimerEngine.standingDuration : TimerEngine.sittingDuration
}
```

---

### LO-04: `hasDidLogSymbol` static flag means only the first symbol choice is ever logged

**File:** `Sources/StandingDeskTimer/AppDelegate.swift:212-217`

**Issue:** If the symbol resolves to `chair.fill` on first call (old macOS) and later macOS updates give you `figure.seated.side`, you'd never log the change. Also the flag never resets.

**Fix:** Log on change instead: store the last logged name, log when it differs.

---

### LO-05: `formatMinutes` returns "0m" for values 0-59 seconds

**File:** `Sources/StandingDeskTimer/MenuView.swift:265-273`

**Issue:** `seconds / 60` is 0 for anything under a minute. Menu will show `0m` for the first 59 seconds of the day. Minor cosmetic.

**Fix:** Show `<1m` or `Ns` for sub-minute values, or accept as-is.

---

## INFO

### IN-01: `previousActiveMode` in `AppDelegate` duplicates engine state

**File:** `Sources/StandingDeskTimer/AppDelegate.swift:21, 162-166`

The comment explains it's because `TimerEngine.previousState` is private. You already expose `activeMode` publicly on the engine — use that instead and drop `previousActiveMode` from `AppDelegate`.

### IN-02: `NSApplication.shared.terminate(nil)` in SwiftUI button

**File:** `Sources/StandingDeskTimer/MenuView.swift:32`

Fine, but consider calling `engine.saveState()` first — `applicationWillTerminate` handles this, but an explicit save before terminate is belt-and-suspenders.

### IN-03: `Package.swift` could benefit from explicit Swift version

Already at `swift-tools-version: 5.9` which is fine. Consider pinning `.swiftLanguageVersion(.v5)` if you ever add dependencies.

---

_Reviewed: 2026-04-13_
_Reviewer: Claude (gsd-code-reviewer)_
_Depth: standard_
