# AGENTS.md

Brief for coding agents working in this repo. User-facing docs live in `README.md`.

## What this is

Stanza: a native macOS menu-bar timer for sit / move cycles (25 min sit, 5 min move).
The goal it measures is the *clean sit*: get up within 30 minutes, every sit.
SwiftUI + AppKit, Swift Package Manager, no Xcode project, macOS 13+.

## Build and run

- `./build-and-run.sh` builds release, packages `/Applications/Stanza.app`, ad-hoc signs it, kills any running instance, and launches it.
- `swift build -c release` builds only (binary at `.build/release/StandingDeskTimer`).
- There is no test target. Verify changes by building and running the app.

## Layout

- `Sources/StandingDeskTimer/TimerEngine.swift` — timer state machine, today's totals and sits, persistence.
- `AppDelegate.swift` — menu-bar item, panel, hotkey, lock/sleep/idle handling, distributed-notification observer.
- `MenuView.swift`, `StanzaStrip.swift` — panel UI and the per-sit bar strip.
- `BreakAlert.swift` — the centered break card and the screen dim layer.
- `NotificationManager.swift` — notifications and the alarm sound (`alarm.wav`, loaded from the SwiftPM resource bundle).
- `streamdeck-plugin/` — Stream Deck plugin (plain Node.js, no dependencies) that reads `state.json`.
- `Scripts/generate-streamdeck-icons.js` — regenerates the plugin's static key images.

## Constraints

- **`state.json` compatibility.** The app writes `~/Library/Application Support/StandingDeskTimer/state.json`, and the Stream Deck plugin reads it. A new field in `PersistedState` must be optional so older files still decode. Do not rename or remove existing fields (`state`, `currentSeconds`, `isRunning`, `savedAt`, `wasPaused`, …) without updating `plugin.js` in the same change.
- **Toggle notification.** The plugin posts the distributed notification `com.oguz.stanza.toggle`. Keep that name stable.
- **Internal names stay.** The target, binary, and support folder are still named `StandingDeskTimer`. Renaming them breaks saved state and the plugin.
- **Phases never switch on their own.** A phase runs into overtime until the user switches. Keep that behavior.
- **No new permissions.** Idle and video detection use APIs that need no Accessibility or other permission. Keep it that way.
- **Health claims.** The README cites research but makes no health claims. Keep copy in that tone.
