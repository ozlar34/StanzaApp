![StanzaApp — menu-bar timer for sit / stand desk cycles](docs/banner.png)

# StanzaApp

![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)

A native macOS menu-bar timer for sit/stand desk cycles. SwiftUI + Swift Package Manager, no Xcode project, no Developer account required.

Named **Stanza** — a timed interval, like a stanza of verse.

Built with [Claude Code](https://claude.ai/code).

![Menu bar and popover](docs/menubar.png)

Cycles between sitting (25 min) and a short move break (5 min: walk away from the desk) with native notifications and a custom alarm sound. Glanceable mode from the menu bar, popover for controls, state persists across restarts.

## The goal: clean stanzas

Stanza asks one thing: **get up within 30 minutes, every sit.** A sit that ends in a real break by the 30-minute mark is *clean*. The popover and the break card lead with today's score ("5 of 6 clean today") and a strip with one bar per sit; bars under the dashed 30-minute line are clean, bars above it are too long.

- The alert comes at 25 min; up to 30 min still counts as clean, so finishing a sentence or one short snooze does not spoil the sit.
- A break is real once you were away from the keyboard and mouse for 3 minutes of the move phase (a playing video does not count as away), or away / locked for 5+ minutes at any time. Pressing "Move now" and typing on does not end the sit.
- Why move, not stand: in lab trials light walking breaks lower post-meal blood sugar clearly more than standing breaks, and breaks every 20-30 minutes work best. Long standing has its own risks (vein problems past about 2 h a day). These are mostly small, short lab studies, so Stanza makes no health claims.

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

- **Menu bar icon:** An SF Symbol indicating the active mode (sitting figure / walking figure) followed by the countdown (`MM:SS`). When paused, the mode icon dims and a pause glyph appears next to it, so you can still tell which mode you were in.
- **Click icon:** Opens the popover: today's clean-sit score and strip, the time with a caption that says what keeps this sit clean, and the controls
- **Move now / Back to desk:** Switch phase
- **Pause / Resume, Restart:** The two small buttons beside it
- **Adjust time:** Click the countdown in the popover and type a new time. The change persists across app restart.
- **Quit:** Close the app (state is saved)

## Stream Deck Key (optional)

`streamdeck-plugin/com.oguz.stanza.sdPlugin` is a small Stream Deck plugin. Its key shows Stanza's live mode, a ring with the share of the phase left, and the time left (`MM:SS`). A press toggles pause/resume.

| Key | Meaning |
|-----|---------|
| Armchair, indigo ring | Sitting, timer running; the ring empties as the phase runs |
| Standing figure, amber ring | Up, timer running — press when you sit down to switch |
| Pause bars, grey ring, dimmed digits | Timer paused |
| Power symbol, no ring | Stanza not running (no fresh `state.json`) — press to launch it |
| Standing figure, full amber ring, glowing, `+MM:SS` | Sitting time is up (overtime) — stand, then press to switch |
| Standing figure, full amber ring, `+MM:SS` | Up phase running long (allowed; no glow) |

How it works:
- The plugin reads `state.json` 4 times a second (so the overtime glow can pulse) and draws the key as an SVG image (`key-art.js`), sent with `setImage`; an image is sent only when it changed. Stanza writes it every 10 seconds, on every mode change, and when you reset or type a new time. A file older than 30 seconds means Stanza is not running.
- The countdown is derived from the last save (`currentSeconds` minus the seconds since `savedAt`), so Stanza does not need to write the file every second.
- A key press posts the distributed notification `com.oguz.stanza.toggle`. Stanza observes it and does what the global hotkey does (switch in sitting overtime and in the up phase, otherwise pause or resume). This needs no Accessibility permission.
- Plain Node.js (Stream Deck's bundled runtime), no npm dependencies, no build step.

Install (Stream Deck 6.5+):
```bash
ln -s "$PWD/streamdeck-plugin/com.oguz.stanza.sdPlugin" \
  ~/Library/Application\ Support/com.elgato.StreamDeck/Plugins/
```
Restart Stream Deck, then drag **Stanza → Sit/Stand Status** onto a key. Regenerate the static images (shown until the plugin connects) with `node Scripts/generate-streamdeck-icons.js`. Icons: [Lucide](https://lucide.dev) (ISC).

## Timer Cycles

| Phase | Duration |
|-------|----------|
| Sitting | 25 minutes |
| Move (walk away from the desk) | 5 minutes |

The split follows the research on breaking up sitting: frequent short breaks with light movement beat long static standing.

When a phase ends:
- Sitting: a notification and the alarm sound fire. Up: one soft chime, no notification
- When sitting ends, a card also appears in the middle of the screen (the one under the pointer): **Move now** switches, **Snooze** opens 5 / 10 / 15 min choices for more sitting. The ring shows how long you are past your break; one line says whether moving now keeps the sit clean. The card never takes keyboard focus, shows over full-screen apps, and is left out of screen sharing. Behind it, every screen dims (40%, deepening to 60% over 10 minutes of overtime); the dim layer lets clicks and typing pass through to your apps. It closes by itself when you snooze or pause
- After **Move now** the card turns into a "Keep moving" card in place, and the screens stay dimmed (flat 38%) so you can walk away: the ring fills while you are away from the keyboard and shows the time until the break counts. Once it counts, the card turns indigo ("Break counted") with **Back to desk** as the main button. **Hide** removes card and dim until the next phase. The card follows the timer state, so after a short screen sleep or lock it comes back
- Sitting overtime turns the menu bar time amber; after 10 minutes of sitting overtime the alert (sound, notification, card) fires one more time
- The phase does **not** switch on its own. The timer counts on as overtime (`+01:23`), so only time you really moved counts as moving
- The menu bar panel shows the state, the time, one caption, **Pause** and the main button (**Move now** / **Back to desk**), then today's clean score and sit bars (filled = clean, hollow = too long). The **⋯** menu holds Restart this timer, Reset today (asks first) and Quit
- Confirm the switch by clicking the "Time to move" notification, the main button in the panel, or the hotkey / Stream Deck key (during sitting overtime and the whole up phase a press means "switch"; otherwise it pauses or resumes)
- The up phase can run past 5 minutes, e.g. through a short meeting; switch back when you sit

## State Persistence

Timer state is saved to:
```
~/Library/Application Support/StandingDeskTimer/state.json
```

When you reopen the app, it resumes from the saved state and keeps running, unless you paused it yourself. It pauses when the screen locks or the Mac sleeps and resumes on unlock; after 5+ minutes away it starts a fresh sitting phase.

**Away without locking** (e.g. breakfast): in the sitting phase, after 5 minutes with no keyboard or mouse input, Stanza pauses and takes those 5 minutes back from today's totals. Your first input after that starts a fresh sitting phase. While a video plays (any app that keeps the display awake: Safari, Chrome, QuickTime, IINA), the idle check is skipped, so watching hands-off does not count as away. It reads the idle time and the display-sleep flag (`PreventUserIdleDisplaySleep`) from macOS, so it needs no extra permission.

## Known Limitations

- Requires macOS 13+
- No duration customization UI yet (edit `TimerEngine.swift` constants to change durations — per-cycle adjust is available via the popover ±1/±5 buttons, but the base 25/5 defaults remain in code)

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
