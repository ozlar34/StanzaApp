# Phase 1 — CONTEXT

**Phase:** Glanceable Mode + Cycle Time Control
**Requirements:** MENU-01, MENU-02, CTRL-01, CTRL-02, CTRL-03

## Scout Findings

- **Current menu bar reality:** `AppDelegate.updateStatusBarTitle()` sets `button.attributedTitle` to `engine.formattedTime` only (MM:SS). There is **no existing state indicator** in the menu bar — README is out of date. "Can't tell which mode we are in" = there's nothing to tell it from.
- **TimerEngine API already exposes:** `state: TimerState`, `currentSeconds: Int`, `isRunning: Bool`, `formattedTime`, `stateLabel` — all `@Published`.
- **No existing adjust method** on TimerEngine. Phase 1 must add one that only mutates `currentSeconds` without advancing phase, without toggling `isRunning`, without affecting `previousState`.
- **State persistence** (`persistTimer` every 10s + `applicationWillTerminate` + `state.json`) already captures `currentSeconds` via `PersistedState.remaining`. Manual adjustments will therefore persist "for free" as long as they mutate `currentSeconds` directly. No schema change required for CTRL-03.
- **Popover size** is fixed at 200×300pt in `setupStatusItem()` — plenty of room for 4 adjust buttons in a horizontal row next to the countdown.

## Locked Decisions

### MENU-01 · Menu bar icon + countdown layout
**Decision:** Mode icon (SF Symbol) on the left, countdown (MM:SS) on the right, same `NSStatusItem.button`.
**Implementation note:** Use `button.image` for the symbol and `button.attributedTitle` for the time. Set `button.image` to `NSImage(systemSymbolName:)` with `isTemplate = true` so it inherits menu bar tinting in both light and dark mode. `imagePosition = .imageLeft`.
**Why:** Familiar pattern (see Battery/Wi-Fi), preserves the existing countdown users rely on.

### MENU-01 · Mode symbols
**Decision:**
- Sitting → `figure.seated.side`
- Standing → `figure.stand`

**Why:** Explicit posture semantics; both ship on macOS 13+ (SF Symbols 4); visually distinct silhouettes.
**Verify before commit:** The executor MUST sanity-check these symbol names render on macOS 13. Fallback plan: if either symbol is missing on 13.0, fall back to `chair.fill` (sit) / `figure.stand` (stand). Log which symbol was used at startup.

### MENU-02 · Paused appearance
**Decision:** Keep the active mode's SF Symbol but render it at ~40% opacity and overlay (or prefix) a small `pause.fill` glyph.
**Why:** Preserves context ("paused *in sitting mode*") while making pause unambiguous. A mode-less `pause.circle` was rejected — it drops information the user wants.
**Implementation sketch:** Compose via `NSImage` with two subimages, OR render an SF Symbol with `symbolConfiguration` tinted at reduced alpha and concatenate a `pause.fill` symbol. Pick whichever is simpler; acceptance is visual, not API.

### CTRL-01/02 · Time adjust UX
**Decision:** Four small buttons in the popover — `−5`, `−1`, `+1`, `+5` minutes — laid out horizontally near the countdown display. Each click adjusts immediately; no apply step.
**Clamping:**
- Subtract clamps at `1` second (never 0 or negative). At 1 second the `−` buttons are visibly disabled.
- Add has no upper clamp. User can inflate a sit cycle past 30 minutes if they want; this is explicitly allowed (personal tool, user discretion).

**Why:** Matches the ergonomic pattern of thermostat / volume controls; no keyboard focus required in a popover; `±5` is enough granularity for the typical "I just need 5 more minutes" use case.

### CTRL-03 · Persistence
**Decision:** No new persistence code. Manual adjustments mutate `engine.currentSeconds`, which is already serialized by `TimerEngine.saveState()` → `state.json`. No schema change, no migration.
**Acceptance:** Manually add +5 min, Cmd-Q the app, relaunch, verify remaining time resumes with the adjustment applied (within ±10s of periodic save cadence).

## TimerEngine API Additions

Planner should propose a single method on `TimerEngine`:

```swift
func adjustCurrentCycle(bySeconds delta: Int)
```

Rules (non-negotiable):
- Mutates only `currentSeconds`.
- Clamps at `max(1, currentSeconds + delta)`.
- Must NOT change `state`, `previousState`, or `isRunning`.
- Must NOT invalidate or restart the running `Timer`.
- Safe to call while paused (adjusts the frozen `currentSeconds`).
- Posts `objectWillChange` via `@Published` assignment so the MenuView label updates.

## Out of Scope for This Phase

- Changing base `sittingDuration` / `standingDuration` constants (deferred to v1.2 settings popover).
- Keyboard shortcuts for adjust (global hotkey stays Ctrl+Shift+Cmd+S for start/pause only).
- Undo for adjustments.
- Replacing `icon.png` (dock/about icon) — only menu bar template icons change.

## Open Questions — None

All four gray areas resolved. Planner can proceed.

## Suggested Plan Shape

One PLAN.md covering both areas is fine given coarse granularity. Suggested task slices:
1. Add `TimerEngine.adjustCurrentCycle(bySeconds:)` (pure logic, trivially testable).
2. Update `AppDelegate.updateStatusBarTitle()` → set `button.image` (mode symbol, template) + `button.attributedTitle` (countdown); handle paused compositing.
3. Update `MenuView` to add the 4 adjust buttons with disabled state at clamp.
4. Manual UAT: visual glance test (can user tell sit vs stand from another window?) + persistence test (adjust, quit, relaunch).

---
*Last updated: 2026-04-12 after /gsd-discuss-phase 1*
