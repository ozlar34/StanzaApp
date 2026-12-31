# Stanza

![License MIT](https://img.shields.io/badge/License-MIT-blue.svg)

Stanza is a native macOS menu bar companion that reminds you to move during desk work. Take a short walk, change position or finish what you're doing. The clock keeps running without a score or a daily target.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="Stanza counting down, offering a break and snooze times, and paused for a meeting">
</picture>

## A working day

- **At your desk** choose Stand up or Sit down (or open **⋯** when the sit / stand rhythm is on, where the panel simplifies to Break and Pause). Adjusting your posture keeps the countdown. Stanza uses your selection and never measures your posture.
- **Sit / stand rhythm** (optional, in **⋯ → Sit / stand rhythm…**) lets you alternate posture across 25-minute sessions — for example, **3 sitting sessions then 1 standing session** (default), or any mix of 1 to 4 sitting and 1 to 4 standing sessions. During the break before a switch, Stanza shows **Stand up next** (or **Sit down next**), with a **Stay sitting / Stay standing** override if you need to skip it. Partial sessions and mid-session idle resets do not advance the cycle; days reset to Sitting 1 at 4 am.
- **Pomodoro long breaks** (optional, in **⋯ → Sit / stand rhythm…**) automatically start a **15-minute long break** at the end of each full cycle (or every 4 completed sessions when the posture rhythm is off), marked with a tomato icon. You can still choose 2′ or 5′ on the break card.
- **After 25 minutes** choose Break or Snooze (5, 10 or 15 min, counted from the moment you click). The card is red, so it stands out. The full card dims the screens behind it; the corner card leaves them as they are.
- **When you're busy** the reminder stays up while you're at your desk. Choose 5, 10 or 15 under **Snooze for** in either view to be asked again in that many minutes. Closing with × silences this interval. The panel then offers the snooze times or Restart 25. A plus sign in the menu bar shows time past zero.
- **On a break** the ring turns blue and counts down five minutes (or 15 for a Pomodoro long break). Choose 2, 5 or 15 minutes under **Break for** to change the length of this break. The time you were already away counts. Return earlier with Back to desk or stay away longer. When the break is over, the next input starts desk time. Closing the card hides it while the clock continues. Choose **⋯ → Show break timer** to bring it back.
- **Started a break by mistake?** For the first 10 seconds of an early break, Undo break restores the original desk or snooze deadline. A pause, lock, restart or relaunch ends the undo window.
- **At lunch** lock the Mac and walk away. A short lock freezes the desk clock. Five minutes away starts a fresh interval when you return (and advances the posture cycle only if the 25-minute session had already finished). A running walk continues across sleep.
- **Without locking**, five minutes of inactivity can also count as a break before a reminder appears. Once visible, the reminder stays up through inactivity. Apps keeping the display awake can suppress this check. Quiet reading can look like an absence. Stanza reads an idle counter and cannot tell whether you exercised.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/card-dark.png">
  <img src="docs/card-light.png" alt="A red reminder with Break and snooze times, a 15-minute Pomodoro long break, a break countdown with Stand up next, and a completed break">
</picture>

## One thing for today

- **Choose** one thing you want to get done today and press Start. It begins a fresh 25 minutes and stays below the clock. **Not today** leaves only the movement timer until tomorrow. Changed your mind? Use **⋯ → Choose one thing for today…**.
- **When 25 minutes are over**, choose Break or Snooze. Your one thing stays on the reminder and keeps its place after a snooze.
- **Check it** with the circle in the panel or on the reminder. Stanza asks what's next, or choose **Enough for today**. The clock keeps running, so checking off small things never postpones your break. Click the check again to undo it.
- **Click its name** to change it without touching the clock, or choose **⋯ → Clear your one thing** to drop it without marking it done.
- **Overnight** an unfinished thing becomes a suggestion for the next day. Days change at 4 am. Stanza keeps no history.

Reminders can appear in screen sharing. Turn off **⋯ → Show your one thing on reminders** to keep the text in the panel.

## Meetings and presentations

Stanza detects live calls in any app without an app list, calendar access, or media permissions. On macOS 14.2 or newer, it checks Core Audio flags for two-way audio (microphone and speaker active in the same app) so dictation and media playback are ignored. On macOS 13 or newer, it also checks CoreMediaIO flags for an active camera.

While a call stays active for about 10 seconds, Stanza freezes the timer and suppresses cards and chimes. Brief camera checks or sound chimes are ignored. After 15 to 20 seconds without the signal it resumes, with a minute of grace before a desk reminder. **Resume now** overrides the current detected call. You can turn detection off in the ⋯ menu (**Pause for calls**).

This is an estimate. Listen-only calls with both microphone and camera off may go undetected, while longer on-camera recordings can trigger a pause. **Cards can appear in screen sharing or recordings.** Before a presentation or when detection isn't available, use **⋯ → Pause for…** and choose 15, 30 or 60 minutes. An indefinite manual pause survives relaunch and stays paused until you resume.

## Controls

Click the menu bar timer or press **⌃⇧⌘S** to toggle the panel. Right-click (or Control-click) the menu bar timer for quick actions without opening the panel. The reminder leaves keyboard focus with your current application. These shortcuts work in the focused panel while not typing, and **⋯** shows the available commands.

| Shortcut | Action |
| --- | --- |
| ⌘1 | Start a break, return to the desk or resume a paused timer |
| ⌘5 | Snooze a due reminder for five minutes |
| ⌘P | Pause |
| ⌘Z | Undo an early break within 10 seconds |
| ⌘. | Dismiss a reminder, or hide or show the break timer |
| Escape | Leave a form or the preview, then close the panel |

**⋯ → Reminder style** lets you choose the card in the middle or a small card in the corner. Style changes apply the next time a card opens.

Open **⋯** for timed pauses, restart, menu bar seconds, sound, login launch and the panel shortcut. Turning off **Show seconds in menu bar** shows whole minutes (`19m`) until the final minute, which keeps the menu bar calmer and saves redraws. Sound defaults to the first reminder only. You can silence it or also chime when a break finishes. Restart resets the current interval and preserves a pause.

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

The key matches Stanza's kitchen-timer colours: red at the desk, a solid red card when a break is due, blue on a break (with a checkmark when done) and grey when paused (with a camera icon during calls). Press to pause or resume during ordinary work, start a break when due or return during a break. A power symbol launches Stanza. The keyboard shortcut always controls the panel independently.

Stanza saves state locally at `~/Library/Application Support/StandingDeskTimer/state.json` every ten seconds and on transitions. The plugin reads the saved deadline about once a second, only while its key is on screen, and uses a 30-second fallback for stale data. For compatibility with older files, the phase named `standing` on disk means away, while `posture` describes desk position. The key uses [Lucide](https://lucide.dev) icons (ISC). Regenerate static icons with `node Scripts/generate-streamdeck-icons.js`.

## Look and cost

Stanza looks like a kitchen timer (chosen by Oguz on 31 December 2026). The panel and the cards are tall, with the time inside a ring. The coloured part of the ring is the time left: red at the desk, blue on a break, grey when paused. A full ring is 25 minutes at the desk or the whole break, and the dial marks match the chosen interval. Above it stands the time of your next break. The snooze and break times use the minute mark (5′) in place of the word. The surface is white or dark grey while you work and red only when it is time to move. The colours live in `Theme.swift`, the dial and buttons in `CalmControls.swift`. The full card sits over a click-through dark veil that fades in and out with it. Nothing moves except the clock, the dial and short fades. Keep it that way: no video and no blur behind buttons.

Stanza listens for macOS microphone and camera hardware changes and only inspects Core Audio processes while a microphone is actually active, so background audio checks cost near zero during normal work. macOS also reports lock, sleep and wake itself. Most of what is left is macOS drawing the seconds in the menu bar, which you can hide in **⋯ → Show seconds in menu bar**.

## Development

Run `swift test` with Xcode selected and `node --test Tests/streamdeck.test.js` for the optional plugin. To render the SwiftUI previews locally, run the following commands.

```sh
mkdir -p .build/previews
STANZA_PREVIEWS="$PWD/.build/previews" swift test --filter AppearanceTests
```

Stanza takes its name from an interval of verse. Built with SwiftUI and Swift Package Manager, with help from Claude Code and Codex.
