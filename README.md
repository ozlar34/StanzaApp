![StanzaApp — menu-bar timer for sit / stand desk cycles](docs/banner.png)

# StanzaApp

![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)

A native macOS menu-bar timer for sit/stand desk cycles. SwiftUI + Swift Package Manager, no Xcode project, no Developer account required.

Named **Stanza** — a timed interval, like a stanza of verse.

Built with [Claude Code](https://claude.ai/code).

![Menu bar and popover](docs/menubar.png)

Cycles between sitting (30 min) and standing (15 min) with native notifications and a custom alarm sound. Glanceable mode from the menu bar, popover for controls, state persists across restarts.

## Requirements

- macOS 13 (Ventura) or newer
- Xcode Command Line Tools (`xcode-select --install`)
- Apple Silicon or Intel Mac

## Installation

```bash
git clone https://github.com/ozlar34/StanzaApp.git
cd StanzaApp
./build-and-run.sh
```

The script will:
1. Build in Release mode via `swift build -c release`
2. Package as a minimal `.app` bundle at `/Applications/Stanza.app`
3. Ad-hoc code sign (works without a paid Developer account)
4. Launch the app

On first launch, macOS will ask for notification permission. Allow it to receive alerts when cycles complete.

## Usage

- **Menu bar icon:** An SF Symbol indicating the active mode (sitting figure / standing figure) followed by the countdown (`MM:SS`). When paused, the mode icon dims and a pause glyph appears next to it, so you can still tell which mode you were in.
- **Click icon:** Opens popover with controls
- **Start:** Begin the 30-minute sitting cycle
- **Pause:** Freeze the current countdown
- **Switch Now:** Manually advance to the next cycle
- **Adjust time:** Four buttons (−5, −1, +1, +5 minutes) nudge the current cycle's remaining time without advancing phases. Subtract is clamped at 1 second; add has no upper limit. Adjustments persist across app restart.
- **Quit:** Close the app (state is saved)

## Stream Deck Key (optional)

`streamdeck-plugin/com.oguz.stanza.sdPlugin` is a small Stream Deck plugin. Its key shows Stanza's live mode with the time left (`MM:SS`) and toggles pause/resume when pressed.

| Key image | Meaning |
|-----------|---------|
| Seated figure (indigo) | Sitting, timer running |
| Standing figure (amber) | Standing, timer running |
| Pause bars (grey) | Timer paused |
| Dim circle | Stanza not running (no fresh `state.json`) — press to launch it |

How it works:
- The plugin reads `state.json` every second. Stanza writes it every 10 seconds, on every mode change, and when you reset or type a new time. A file older than 30 seconds means Stanza is not running.
- The countdown is derived from the last save (`currentSeconds` minus the seconds since `savedAt`), so Stanza does not need to write the file every second.
- A key press posts the distributed notification `com.oguz.stanza.toggle`. Stanza observes it and pauses or resumes, like the global hotkey. This needs no Accessibility permission.
- Plain Node.js (Stream Deck's bundled runtime), no npm dependencies, no build step.

Install (Stream Deck 6.5+):
```bash
ln -s "$PWD/streamdeck-plugin/com.oguz.stanza.sdPlugin" \
  ~/Library/Application\ Support/com.elgato.StreamDeck/Plugins/
```
Restart Stream Deck, then drag **Stanza → Sit/Stand Status** onto a key. Regenerate the key images with `swift Scripts/generate-streamdeck-icons.swift`.

## Timer Cycles

| Phase | Duration |
|-------|----------|
| Sitting | 30 minutes |
| Standing | 15 minutes |

When a cycle ends:
- Native macOS notification fires ("Time to stand up!" / "Time to sit down.")
- System alert sound plays (3 beeps)
- Timer automatically starts the next cycle

## State Persistence

Timer state is saved to:
```
~/Library/Application Support/StandingDeskTimer/state.json
```

When you reopen the app, it resumes from the saved state (adjusting for time elapsed while closed). The timer starts paused — press **Start** to resume.

## Known Limitations

- Requires macOS 13+
- No duration customization UI yet (edit `TimerEngine.swift` constants to change durations — per-cycle adjust is available via the popover ±1/±5 buttons, but the base 30/15 defaults remain in code)

## Future Ideas

- Settings popover: adjust sit/stand durations
- Smart desk API integration (auto-detect desk position)
- Custom alarm sound support

## Build Only (no launch)

```bash
cd StanzaApp
swift build -c release
```

Binary at: `.build/release/StandingDeskTimer`
