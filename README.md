# Stanza

![License MIT](https://img.shields.io/badge/License-MIT-blue.svg)

Stanza is a native macOS menu bar companion that reminds you to move during desk work. Take a short walk, change position or finish what you're doing. The clock keeps running without a score or a daily target.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="Stanza counting down, offering a walk or a change of position, and paused for Teams">
</picture>

## A working day

- **At your desk** choose Sitting or Standing. Adjusting your posture before a reminder keeps the countdown. Stanza uses your selection and never measures your posture.
- **After 25 minutes** choose Take a walk, Stand instead or Sit down. Changing position when a reminder is due starts a fresh 25 minutes. Snooze (5, 10 or 15 min) counts from the moment you click. While the card is up, the screens behind it dim.
- **When you're busy** the reminder stays up while you're at your desk. Click Snooze, then choose 5, 10 or 15 minutes. Choose Cancel to return to the movement options, or close the reminder with × to dismiss it for that interval. Amber time in the menu bar shows how long you've gone past zero.
- **On a walk** the meadow keeps moving as the timer counts down five minutes. Reduce Motion keeps the scene still. Return earlier with Back to desk or stay away longer. After five minutes, the next input starts desk time. Closing the card during a walk hides it while the clock continues.
- **At lunch** lock the Mac and walk away. A short lock freezes the desk clock. Five minutes away starts a fresh interval when you return. A running walk continues across sleep.
- **Without locking**, five minutes of inactivity can also count as a break before a reminder appears. Once visible, the reminder stays up through inactivity. Apps keeping the display awake can suppress this check. Quiet reading can look like an absence. Stanza reads an idle counter and cannot tell whether you exercised.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/card-dark.png">
  <img src="docs/card-light.png" alt="Wildflower Meadow showing sitting and standing reminders, a break countdown and a completed break">
</picture>

## Meetings and presentations

On macOS 14.2 or newer, Stanza checks for active audio input from the Microsoft Teams desktop app. It reads Core Audio activity flags and process identifiers locally. It never records audio or accesses your calendar. Opening Teams alone does not pause the clock.

While a call is detected, Stanza freezes the timer and suppresses cards and chimes. After 15 seconds without the signal it resumes, with a minute of grace before a desk reminder. **Resume now** overrides the current detected call. You can turn detection off in the ⋯ menu.

This is an estimate. Device tests can trigger a pause. Browser calls, muted calls and listen-only meetings may go undetected. **Cards can appear in screen sharing or recordings.** Before a presentation or when detection isn't available, use **⋯ → Pause for…** and choose 15, 30 or 60 minutes. An indefinite manual pause survives relaunch and stays paused until you resume.

## Controls

Click the menu bar timer or press **⌃⇧⌘S** to toggle the panel. Escape closes it. The card leaves keyboard focus with your current application. In the panel, choose **Break** to start five minutes away. Use **⌘1** to start a break or return, **⌘2** to change position when due and **⌘5** to be reminded in five minutes.

Open **⋯** for timed pauses, restart, dismiss or hide, sound, login launch, the panel shortcut, and a compact corner card. Sound defaults to the first reminder only. You can silence it or also chime when a walk finishes. Restart resets the current interval and preserves a pause.

## Install

Requires macOS 13 or later and Swift 5.9 or later. Install Xcode Command Line Tools with `xcode-select --install` if needed.

```sh
git clone https://github.com/ozlar34/StanzaApp.git
cd StanzaApp
./build-and-run.sh
```

The script builds a release binary, replaces the existing app in `/Applications/Stanza.app`, signs it locally and relaunches it. For a build without installation, use `swift build -c release`.

## Optional Stream Deck key

Requires Stream Deck 7.1 or later with Node.js 24 support. From the project root, link the plugin and restart Stream Deck, then add **Stanza → Movement Timer**.

```sh
ln -s "$PWD/streamdeck-plugin/com.oguz.stanza.sdPlugin" \
  ~/Library/Application\ Support/com.elgato.StreamDeck/Plugins/
```

The key shows posture in indigo, a due reminder or walk in amber, a completed walk in blue and a pause in grey. Press to pause or resume during ordinary work, take a walk when due or return during a break. A power symbol launches Stanza. The keyboard shortcut always controls the panel independently.

Stanza saves state locally at `~/Library/Application Support/StandingDeskTimer/state.json` every ten seconds and on transitions. The plugin reads the saved deadline four times a second and uses a 30-second fallback for stale data. For compatibility with older files, the phase named `standing` on disk means away, while `posture` describes desk position. The key uses [Lucide](https://lucide.dev) icons (ISC). Regenerate static icons with `node Scripts/generate-streamdeck-icons.js`.

## Development

Run `swift test` with Xcode selected and `node --test Tests/streamdeck.test.js` for the optional plugin. To render the SwiftUI previews locally, run the following commands.

```sh
mkdir -p .build/previews
STANZA_PREVIEWS="$PWD/.build/previews" swift test --filter AppearanceTests
```

Stanza takes its name from an interval of verse. Built with SwiftUI and Swift Package Manager, with help from Claude Code and Codex.
