# Stanza

![License MIT](https://img.shields.io/badge/License-MIT-blue.svg)

Stanza is a native macOS menu bar companion that reminds you to move during desk work. Take a short walk, change position or finish what you're doing. The clock keeps running without a score or a daily target.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="Stanza counting down, offering a break or a change of position, and paused for a meeting">
</picture>

## A working day

- **At your desk** choose Stand up or Sit down. Adjusting your posture before a reminder keeps the countdown. Stanza uses your selection and never measures your posture.
- **After 25 minutes** choose Break, Stand instead or Sit instead. Changing position when a reminder is due starts a fresh 25 minutes. Snooze (5, 10 or 15 min) counts from the moment you click. The card is red, so it stands out. The screens behind it stay as they are.
- **When you're busy** the reminder stays up while you're at your desk. Choose 5, 10 or 15 under **Snooze for** in either view to be asked again in that many minutes. Closing with × silences this interval. The panel then offers the snooze times or Restart 25. A plus sign in the menu bar shows time past zero.
- **On a break** the ring turns blue and counts down five minutes. Choose 2, 5 or 15 minutes under **Break for** to change the length of this break. The time you were already away counts. Return earlier with Back to desk or stay away longer. When the break is over, the next input starts desk time. Closing the card hides it while the clock continues. Choose **⋯ → Show break timer** to bring it back.
- **Started a break by mistake?** For the first 10 seconds of an early break, Undo break restores the original desk or snooze deadline. A pause, lock, restart or relaunch ends the undo window.
- **At lunch** lock the Mac and walk away. A short lock freezes the desk clock. Five minutes away starts a fresh interval when you return. A running walk continues across sleep.
- **Without locking**, five minutes of inactivity can also count as a break before a reminder appears. Once visible, the reminder stays up through inactivity. Apps keeping the display awake can suppress this check. Quiet reading can look like an absence. Stanza reads an idle counter and cannot tell whether you exercised.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/card-dark.png">
  <img src="docs/card-light.png" alt="A red reminder with Break, Stand instead and snooze times, a break countdown in a blue ring and a completed break">
</picture>

## One thing for today

- **Choose** one thing you want to get done today and press Start. It begins a fresh 25 minutes and stays below the clock. **Not today** leaves only the movement timer until tomorrow. Changed your mind? Use **⋯ → Choose one thing for today…**.
- **When 25 minutes are over**, choose Break, change position or Snooze. Your one thing stays on the reminder and keeps its place after a snooze.
- **Check it** with the circle in the panel or on the reminder. Stanza asks what's next, or choose **Enough for today**. The clock keeps running, so checking off small things never postpones your break. Click the check again to undo it.
- **Click its name** to change it without touching the clock.
- **Overnight** an unfinished thing becomes a suggestion for the next day. Days change at 4 am. Stanza keeps no history.

Reminders can appear in screen sharing. Turn off **⋯ → Show your one thing on reminders** to keep the text in the panel.

## Meetings and presentations

On macOS 14.2 or newer, Stanza checks for active audio input from the Microsoft Teams desktop app. It reads Core Audio activity flags and process identifiers locally. It never records audio or accesses your calendar. Opening Teams alone does not pause the clock.

While a call is detected, Stanza freezes the timer and suppresses cards and chimes. It can take five seconds to notice a call, but Stanza looks again right before a reminder. After 15 to 20 seconds without the signal it resumes, with a minute of grace before a desk reminder. **Resume now** overrides the current detected call. You can turn detection off in the ⋯ menu.

This is an estimate. Device tests can trigger a pause. Browser calls, muted calls and listen-only meetings may go undetected. **Cards can appear in screen sharing or recordings.** Before a presentation or when detection isn't available, use **⋯ → Pause for…** and choose 15, 30 or 60 minutes. An indefinite manual pause survives relaunch and stays paused until you resume.

## Controls

Click the menu bar timer or press **⌃⇧⌘S** to toggle the panel. The reminder leaves keyboard focus with your current application. These shortcuts work in the focused panel, and **⋯** shows the available commands.

| Shortcut | Action |
| --- | --- |
| ⌘1 | Start a break, return to the desk or resume a paused timer |
| ⌘2 | Change position when due and start 25 minutes |
| ⌘5 | Snooze a due reminder for five minutes |
| ⌘P | Pause |
| ⌘Z | Undo an early break within 10 seconds |
| ⌘. | Dismiss a reminder, or hide or show the break timer |
| Escape | Leave a form or the preview, then close the panel |

**⋯ → Reminder style** lets you choose the card in the middle or a small card in the corner. Style changes apply the next time a card opens.

Open **⋯** for timed pauses, restart, sound, login launch and the panel shortcut. Sound defaults to the first reminder only. You can silence it or also chime when a break finishes. Restart resets the current interval and preserves a pause.

## Install

Requires macOS 13 or later and Swift 5.9 or later. Install Xcode Command Line Tools with `xcode-select --install` if needed.

```sh
git clone https://github.com/ozlar34/StanzaApp.git
cd StanzaApp
./build-and-run.sh
```

The script builds, locally signs and verifies the app before replacing `/Applications/Stanza.app` and relaunching it. Use `./build-and-run.sh --build-only` to create the signed bundle at `.build/Stanza.app` without installing or launching it. For the release binary alone, run `swift build -c release`.

## Optional Stream Deck key

Requires Stream Deck 7.1 or later with Node.js 24 support. From the project root, link the plugin and restart Stream Deck, then add **Stanza → Movement Timer**.

```sh
ln -s "$PWD/streamdeck-plugin/com.oguz.stanza.sdPlugin" \
  ~/Library/Application\ Support/com.elgato.StreamDeck/Plugins/
```

The key shows posture in indigo, a due reminder or walk in amber, a completed walk in blue and a pause in grey. Press to pause or resume during ordinary work, start a break when due or return during a break. A power symbol launches Stanza. The keyboard shortcut always controls the panel independently.

Stanza saves state locally at `~/Library/Application Support/StandingDeskTimer/state.json` every ten seconds and on transitions. The plugin reads the saved deadline about once a second, only while its key is on screen, and uses a 30-second fallback for stale data. For compatibility with older files, the phase named `standing` on disk means away, while `posture` describes desk position. The key uses [Lucide](https://lucide.dev) icons (ISC). Regenerate static icons with `node Scripts/generate-streamdeck-icons.js`.

## Look and cost

Stanza looks like a kitchen timer (chosen by Oguz on 31 December 2026). The panel and the cards are tall, with the time inside a ring. The coloured part of the ring is the time left: red at the desk, blue on a break, grey when paused. A full ring is 25 minutes at the desk or the whole break. Above it stands the time of your next break. Small dials beside the snooze and break times stand for minutes, so the word is not needed. The surface is white or dark grey while you work and red only when it is time to move. The colours live in `Theme.swift`, the dial and buttons in `CalmControls.swift`. Nothing moves except the clock, the dial and short fades. Keep it that way: no video, no blur behind buttons, no window over the whole screen.

Stanza checks the system (Teams call, lock, display) every five seconds, and once more right before a reminder. macOS also reports lock, sleep and wake itself. In a sample of 31 December 2026, asking Core Audio about every process took 95% of the timer work and kept the sound service of macOS busy, so Stanza asks only while Teams is open. It remembers whether Teams is open until macOS reports that an app started or ended. Most of what is left is macOS drawing the seconds in the menu bar.

## Development

Run `swift test` with Xcode selected and `node --test Tests/streamdeck.test.js` for the optional plugin. To render the SwiftUI previews locally, run the following commands.

```sh
mkdir -p .build/previews
STANZA_PREVIEWS="$PWD/.build/previews" swift test --filter AppearanceTests
```

Stanza takes its name from an interval of verse. Built with SwiftUI and Swift Package Manager, with help from Claude Code and Codex.
