![StanzaApp — menu-bar timer for sit / stand desk cycles](docs/banner.png)

# StanzaApp

![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)

A native macOS menu-bar timer for sit/stand desk cycles. SwiftUI + Swift Package Manager, no Xcode project, no Developer account required.

Named **Stanza** — a timed interval, like a stanza of verse.

Built with [Claude Code](https://claude.ai/code).

![Menu bar and popover](docs/menubar.png)

Work sitting or standing, take five minutes away when you can, and Stanza reminds you again in 25 minutes.

## How it works

- **At the desk, 25 minutes.** Pick **Sitting** or **Standing**; switching never touches the timer.
- **Away, 5 minutes.** Press **Take a break** and leave the desk. Once the time is up, your first key press or mouse move starts the next 25 minutes.
- **One clock.** The menu bar, panel, card and Stream Deck key show the same time: what is left, then `+` the time past zero. Nothing switches while you work, so a meeting can run long; take the break after it.
- It keeps the 25/5 rhythm of Pomodoro and leaves out the sets, long breaks and scores.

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

## Usage

- **Menu bar:** a sitting, standing or walking figure and the time. The time turns amber when a break is due; a pause glyph shows when paused.
- **Click it** for the panel: the Sitting | Standing switch, the time, Pause and **Take a break** / **Back to desk**. When a break is due, **+5 min** reminds you again in five minutes. The **⋯** menu holds Restart timer, Pause and Quit.
- **Hotkey** `⌃⇧⌘S`: takes a due break, comes back from a break, otherwise pauses or resumes.

## Stream Deck Key (optional)

`streamdeck-plugin/com.oguz.stanza.sdPlugin` is a small Stream Deck plugin. Its key shows Stanza's live mode, a ring with the share of the phase left, and the time left (`MM:SS`). A press toggles pause/resume.

| Key | Meaning |
|-----|---------|
| Armchair or standing figure, indigo ring | At the desk; the ring empties as the time runs |
| The same figure, full amber ring, `+MM:SS` | A break is due; press to take it |
| Footprints, amber ring | Away; press when you are back |
| Pause bars, grey ring, dimmed digits | Paused |
| Power symbol, no ring | Stanza not running (no fresh `state.json`); press to launch it |

How it works:
- The plugin reads `state.json` 4 times a second and draws the key as an SVG image (`key-art.js`), sent with `setImage`; an image is sent only when it changed. Stanza writes it every 10 seconds, and on every change you make. A file older than 30 seconds means Stanza is not running.
- The countdown is derived from the last save (`currentSeconds` minus the seconds since `savedAt`), so Stanza does not need to write the file every second.
- A key press posts the distributed notification `com.oguz.stanza.toggle`. Stanza observes it and does what the global hotkey does (take a due break, come back from a break, otherwise pause or resume). This needs no Accessibility permission.
- Plain Node.js (Stream Deck's bundled runtime), no npm dependencies, no build step.

Install (Stream Deck 6.5+):
```bash
ln -s "$PWD/streamdeck-plugin/com.oguz.stanza.sdPlugin" \
  ~/Library/Application\ Support/com.elgato.StreamDeck/Plugins/
```
Restart Stream Deck, then drag **Stanza → Sit/Stand Status** onto a key. Regenerate the static images (shown until the plugin connects) with `node Scripts/generate-streamdeck-icons.js`. Icons: [Lucide](https://lucide.dev) (ISC).

## When time runs out

- **Break due:** one soft chime, and a card fades in at the center of the screen with **Take a break** and **Remind in 5 min**. It leaves by itself after 20 seconds (later if the pointer is on it) and does not come back for that break; the menu bar counts on in amber.
- **On a break:** the card stays with the countdown while the sun sets. The X hides it; the break goes on in the menu bar.
- **Break over:** the same chime; the card turns to twilight and waits for you.

The card never takes keyboard focus, shows over full-screen apps, and is left out of screen sharing. Panel and card follow the system's light or dark mode, and Reduce Motion keeps the sun still.

## State Persistence

Timer state is saved to:
```
~/Library/Application Support/StandingDeskTimer/state.json
```

When you reopen the app, it carries on from the saved state, unless you paused it yourself. In this file `"state": "standing"` means away on a break, the name older versions used; sitting or standing at the desk is `posture`.

**Leaving without telling Stanza:**
- Locked or asleep for under 5 minutes: desk time freezes and goes on. 5 minutes or more counts as a break, so a fresh 25 minutes starts. A running break goes on by the wall clock.
- Not locked, no keyboard or mouse input for 5 minutes: counts as a break too, without a card or sound. While a video plays (any app that keeps the display awake), this check is skipped. It needs no extra permission.
- A timer you paused yourself stays paused.

## Known Limitations

- Requires macOS 13+
- No duration customization UI yet (edit the constants in `TimerEngine.swift`)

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
