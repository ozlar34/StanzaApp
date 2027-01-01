# Stanza

![License MIT](https://img.shields.io/badge/License-MIT-blue.svg)

Stanza is a native macOS menu bar companion that reminds you to move during desk work. Take a short walk, change position or finish what you're doing. The clock keeps running without a score or a daily target.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="The glass panel counting down at the desk, asking you to move, and on a break with Hold to skip">
</picture>

## A working day

- **At your desk** the ring shows the time that is left. Choose **Start break** or **Pause**. Stand up or sit down through **⋯** or a right-click on the clock in the menu bar. That keeps the countdown. Stanza uses your selection and never measures your posture.
- **Sit / stand rhythm** (optional, in **Settings → Sit and stand**) lets you alternate posture across 25-minute sessions: **3 sitting sessions then 1 standing session** (default), or any mix of 1 to 4 sitting and 1 to 4 standing sessions. During the break before a switch, Stanza shows **Stand up next** (or **Sit down next**), with **Stay sitting** or **Stay standing** beside it if you need to skip it. Partial sessions and mid-session idle resets do not advance the cycle; days reset to Sitting 1 at 4 am.
- **Pomodoro long breaks** (optional, on the same page) automatically start a **15-minute long break** at the end of each full cycle (or every 4 completed sessions when the posture rhythm is off), marked with a tomato icon. You can still choose 2′ or 5′ during the break.
- **After 25 minutes** a small glass card comes down at the top of the screen. Choose **Start break** or a snooze of 5′, 10′ or 15′, counted from the moment you click. The card stays while you are at your desk and never takes the keyboard. Move the pointer over it for the ×, which silences this interval. The panel then offers the snooze times or **Restart 25**. A plus sign in the menu bar shows time past zero.
- **On a break** every screen turns into the break screen: one cue, the time that is left and nothing else to read. The cue changes once a minute: a short walk, a look far away, some water. Choose 2′, 5′ or 15′ at the bottom to change the length of this break. The time you were already away counts. When the break is over, the next input starts desk time.
- **Need to go back earlier?** Hold **Hold to skip** for three seconds, or hold Escape. Letting go early changes nothing. There is no quicker way: the panel and the Stream Deck key ask for the same three seconds, and the menus and ⌘1 do not offer a way back while the break runs. A call, a pause or a locked screen still clears the break screen at once, and the break goes on after it.
- **Started a break by mistake?** For the first 10 seconds of an early break, **Undo break** (⌘Z) restores the original desk or snooze deadline. A pause, lock, restart or relaunch ends the undo window.
- **At lunch** lock the Mac and walk away. A short lock freezes the desk clock. Five minutes away starts a fresh interval when you return (and advances the posture cycle only if the 25-minute session had already finished). A running walk continues across sleep.
- **Without locking**, five minutes of inactivity can also count as a break before a reminder appears. Once visible, the reminder stays up through inactivity. Apps keeping the display awake can suppress this check. Quiet reading can look like an absence. Stanza reads an idle counter and cannot tell whether you exercised.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/card-dark.png">
  <img src="docs/card-light.png" alt="The break screen with a cue and the time left, the glass reminder with Start break and snooze times, and the small card for the corner">
</picture>

## One thing for today

- **Choose** one thing you want to get done today and press Start. It begins a fresh 25 minutes and stays below the clock. **Not today** leaves only the movement timer until tomorrow. Changed your mind? Use **⋯ → Choose one thing for today…**.
- **When 25 minutes are over**, your one thing stands on the reminder and keeps its place after a snooze. On the break screen it says what comes after.
- **Check it** with the circle in the panel or on the reminder. Stanza asks what's next, or choose **Enough for today**. The clock keeps running, so checking off small things never postpones your break. Click the check again to undo it.
- **Click its name** to change it without touching the clock, or choose **⋯ → Clear your one thing** to drop it without marking it done.
- **Overnight** an unfinished thing becomes a suggestion for the next day. Days change at 4 am. Stanza keeps no history.

Reminders can appear in screen sharing. Turn off **Settings → Reminders → Show your one thing on reminders** to keep the text in the panel.

## Meetings and presentations

Stanza detects live calls in any app without an app list, calendar access, or media permissions. On macOS 14.2 or newer, it checks Core Audio flags for two-way audio (microphone and speaker active in the same app) so dictation and media playback are ignored. On macOS 13 or newer, it also checks CoreMediaIO flags for an active camera.

While a call stays active for about 10 seconds, Stanza freezes the timer, clears the break screen and suppresses cards and chimes. Brief camera checks or sound chimes are ignored. After 15 to 20 seconds without the signal it resumes, with a minute of grace before a desk reminder. **Resume now** overrides the current detected call. You can turn detection off in **Settings → Calls**.

This is an estimate. Listen-only calls with both microphone and camera off may go undetected, while longer on-camera recordings can trigger a pause. **Cards can appear in screen sharing or recordings.** Before a presentation or when detection isn't available, use **⋯ → Pause for…** and choose 15, 30 or 60 minutes. An indefinite manual pause survives relaunch and stays paused until you resume.

## Controls

Click the clock in the menu bar or press **⌃⇧⌘S** to toggle the panel. Right-click (or Control-click) it for quick actions without opening the panel. The ring beside the clock empties with the time. It shows a hand when it is time to move, a dot on a break, a check when the break is over, two bars when paused and a camera during a call.

The reminder leaves keyboard focus with your current application. The break screen takes the keyboard, so nothing you type lands in an app you cannot see, and gives it back after the break. The shortcuts below work in the focused panel while not typing.

| Shortcut | Action |
| --- | --- |
| ⌘1 | Start a break, or go on after a pause or a finished break |
| ⌘5 | Snooze a due reminder for five minutes |
| ⌘P | Pause |
| ⌘Z | Undo an early break within 10 seconds (also on the break screen) |
| ⌘. | Close the reminder |
| ⌘, | Open Settings |
| Escape | Leave a form, then close the panel. On the break screen: hold for three seconds to skip |

**⋯** has what you need now and then: stand up or sit down, timed pauses, restart and your one thing. **Settings** has what you set once:

| Page | What it holds |
| --- | --- |
| General | Open at login, seconds in the menu bar |
| Reminders | Reminder style, sound, your one thing on reminders |
| Sit and stand | The sit / stand rhythm and long breaks |
| Calls | Pause for calls |
| Keyboard | The panel shortcut and a list of all keys |

**Reminder style** lets you choose between the whole screen and a small card in the corner. With the small card no screen is covered, and the break needs the same hold to skip. Style changes apply the next time a card opens. Turning off **Show seconds in the menu bar** shows whole minutes (`19m`) until the final minute, which keeps the menu bar calmer and saves redraws. Sound defaults to the first reminder only. You can turn it off or also chime when a break finishes. Restart resets the current interval and preserves a pause.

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

The key has the look of the app: a warm ring at the desk, the full orange badge when a break is due, a blue ring on a night sky during a break (with a checkmark when done) and grey when paused (with a camera icon during calls). Press to pause or resume during ordinary work, or to start a break when due. During a break, hold it for three seconds to skip: the ring fills while you hold. A power symbol launches Stanza. The keyboard shortcut always controls the panel independently.

Stanza saves state locally at `~/Library/Application Support/StandingDeskTimer/state.json` every ten seconds and on transitions. The plugin reads the saved deadline about once a second, only while its key is on screen, and uses a 30-second fallback for stale data. For compatibility with older files, the phase named `standing` on disk means away, while `posture` describes desk position. The key uses [Lucide](https://lucide.dev) icons (ISC). Regenerate static icons with `node Scripts/generate-streamdeck-icons.js`.

## Look and cost

Stanza is glass over your desktop, with its own colours only where they say something (chosen by Oguz on 1 January 2027). Warm orange is the desk and the one main button, cool blue is the break, grey is a pause. The sign of Stanza is an orange tile with the marks of a kitchen timer and its hand at the top. The same tile is the app icon, the badge of the reminder and the Stream Deck key that asks you to move.

- **The large dial lives in the panel only.** The reminder is a small card with one line, and the break screen is a title, a line and the time.
- **The break screen** has its own night colours, so a wallpaper can never turn them grey. Its gradient is drawn once and stands still. The words grow with the screen.
- **When in doubt: fewer things, a bigger title, more air.**
- **Nothing moves all the time** except the clock: short fades, the change of the cue once a minute and the fill of the hold button. Reduce Motion, Reduce Transparency and Increase Contrast are respected.
- **Glass needs macOS 26** and the soft gradient macOS 15. Older systems get a blur with a light edge and a still picture of the same gradient.

The colours and the glass live in `Theme.swift`, the ring and the buttons in `CalmControls.swift`, the cards in `Cards.swift`, the break in `BreakScreen.swift` and the hold in `BreakHold.swift`. `swift Scripts/make-icon.swift Scripts/AppIcon.icns Sources/StandingDeskTimer/icon.png` draws the icon.

If Stanza itself ever hangs during a break, a guard beside it ends the app after about ten seconds and opens it again without covering the screens.

Stanza listens for macOS microphone and camera hardware changes and only inspects Core Audio processes while a microphone is actually active, so background audio checks cost near zero during normal work. macOS also reports lock, sleep and wake itself. Most of what is left is macOS drawing the seconds in the menu bar, which you can hide in **Settings → General**. In a five-minute measurement on an Apple M4 with the screen locked, Stanza used 1.3% of one processor core at the desk, 1.4% with the reminder on screen and 1.6% on a break.

## Development

Run `swift test` with Xcode selected and `node --test Tests/streamdeck.test.js` for the optional plugin. To render the SwiftUI previews locally, run the following commands. The blur of the glass is missing there, because macOS only draws it in a window on the screen.

```sh
mkdir -p .build/previews
STANZA_PREVIEWS="$PWD/.build/previews" swift test --filter AppearanceTests
```

Set `STANZA_TEST_DIR` to a folder to run a second copy for tests. It keeps its state, settings and messages there and never touches those of the installed app. `STANZA_PLAIN_LOOK=1` draws the look for older systems.

```sh
mkdir -p .build/test-copy
STANZA_TEST_DIR="$PWD/.build/test-copy" .build/Stanza.app/Contents/MacOS/StandingDeskTimer
```

Stanza takes its name from an interval of verse. Built with SwiftUI and Swift Package Manager, with help from Claude Code and Codex.
