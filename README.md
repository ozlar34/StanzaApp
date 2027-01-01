# Stanza

![License MIT](https://img.shields.io/badge/License-MIT-blue.svg)

Stanza is a native macOS menu bar companion that reminds you to move during desk work. Take a short walk, change position or finish what you're doing. The clock keeps running without a score or a daily target.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" alt="The glass panel counting down at the desk, asking you to move, and on a break with Hold to skip">
</picture>

## A working day

- **At your desk** the ring counts down 50 minutes and says what it counts to. Choose **Start break** or **Pause**. Stand up or sit down through **⋯** or a right-click on the clock in the menu bar. That keeps the countdown. Stanza uses your selection and never measures your posture.
- **One minute before the break** a small card comes down: **Break coming up**. A thin orange line on it runs out with the minute. Finish your thought, or choose **Start now**. When the minute is over, the break starts by itself. The × only hides the card. The card never takes the keyboard.
- **Not now?** Hold 5′, 10′ or 15′ for two seconds to snooze. A click does nothing. You can do this on the card, in the panel, and in the first minute of a break that came by itself.
- **On a break** the screen you used last turns into the break screen: the time that is left, very large, over a line that runs out, and one suggestion. You can read it from across the room. Your other screens show only the same dark sky. The next break brings the next suggestion: a short walk, a look far away, some water. Change the **Length** at the bottom for this break only. When the break is over, the next input starts desk time.
- **Need to go back earlier?** Hold **Hold to skip** for three seconds, or hold Escape. Letting go early changes nothing. There is no quicker way: the panel and the Stream Deck key ask for the same hold, and the menus and ⌘1 do not offer a way back while the break runs. A call, a pause or a locked screen still clears the break screen at once, and the break goes on after it.
- **Started a break by mistake?** For the first 10 seconds of an early break, **Undo break** (⌘Z) restores the original desk or snooze deadline. A pause, lock, restart or relaunch ends the undo window.
- **Sit / stand rhythm** (optional, in **Settings → Sit and stand**) changes your position at every break, or after 1 to 4 sessions of each. During the break before a change, Stanza shows **Stand up next** (or **Sit down next**), with **Stay sitting** or **Stay standing** beside it. After the break a small card says it again, for one minute. A session counts when four fifths of it are done, so a break that starts a little early still counts. Days start with sitting at 4 am.
- **Long breaks** (optional, in **Settings → Work and breaks**) make every 2nd, 3rd, 4th or 6th break longer, marked with a tomato icon.
- **At lunch** lock the Mac and walk away. A short lock freezes the desk clock. Five minutes away starts a fresh interval when you return. A running break continues across sleep.
- **Without locking**, five minutes of inactivity also count as a break. If you come back earlier and the time is over, you still get the full warning. Apps keeping the display awake can suppress this check. After 30 minutes without any input no break covers the screen, so a film or a Mac without a person is left alone. Stanza reads an idle counter and cannot tell whether you exercised.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/card-dark.png">
  <img src="docs/card-light.png" alt="The break screen with the time left over a line that runs out and one suggestion, the card that says a break is coming, and the small card for the corner">
</picture>

## Meetings and presentations

Stanza detects live calls in any app without an app list, calendar access, or media permissions. On macOS 14.2 or newer, it checks Core Audio flags for two-way audio (microphone and speaker active in the same app) so dictation and media playback are ignored. On macOS 13 or newer, it also checks CoreMediaIO flags for an active camera.

While a call stays active for about 10 seconds, Stanza freezes the timer, clears the break screen and suppresses cards and chimes. Brief camera checks or sound chimes are ignored. After 15 to 20 seconds without the signal it resumes, with a minute of grace before the next card. **Resume now** overrides the current detected call. You can turn detection off in **Settings → Calls**.

This is an estimate. Listen-only calls with both microphone and camera off may go undetected, while longer on-camera recordings can trigger a pause. **Cards can appear in screen sharing or recordings.** Before a presentation or when detection isn't available, use **⋯ → Pause for…** and choose 15, 30 or 60 minutes. An indefinite manual pause survives relaunch and stays paused until you resume.

## Controls

Click the clock in the menu bar or press **⌃⇧⌘S** to toggle the panel. Right-click (or Control-click) it for quick actions without opening the panel. The ring beside the clock empties with the time. It shows a hand when it is time to move, a dot on a break, a check when the break is over, two bars when paused and a camera during a call.

The reminder leaves keyboard focus with your current application. The break screen takes the keyboard, so nothing you type lands in an app you cannot see, and gives it back after the break. The shortcuts below work in the focused panel.

| Shortcut | Action |
| --- | --- |
| ⌘1 | Start a break, or go on after a pause or a finished break |
| ⌘5 | Hold for two seconds to snooze |
| ⌘P | Pause |
| ⌘Z | Undo an early break within 10 seconds (also on the break screen) |
| ⌘. | Hide the card |
| ⌘, | Open Settings |
| Escape | Close the panel. On the break screen: hold for three seconds to skip |

**⋯** has what you need now and then: stand up or sit down, timed pauses and restart. **Settings** has what you set once:

| Page | What it holds |
| --- | --- |
| General | Open at login, seconds in the menu bar |
| Work and breaks | Minutes of work and of a break, long breaks, whether breaks start by themselves, when time away counts |
| Before a break | How early the card comes, the snooze times, how long to hold, the sound |
| Break screen | Whole screen or a small card in the corner, what your other screens show, how long to hold to skip, your own suggestions |
| Sit and stand | The sit / stand rhythm and the card after a change |
| Calls | Pause for calls, and pause now |
| Keyboard | The panel shortcut and a list of all keys |

Every setting has a good default, so you need none of them. With the small card no screen is covered, and the break needs the same hold to skip. If breaks do not start by themselves, the card stays and asks you to move until you answer. New times count from now on and keep the work you already did. Your other screens can show the sky of the break, black, a dimmed desktop, the whole break or nothing. Turning off **Show seconds in the menu bar** shows whole minutes (`19m`) until the final minute, which keeps the menu bar calmer and saves redraws. **Restart timer** resets the current interval and preserves a pause.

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

The key has the look of the app: a warm ring at the desk, the full orange badge when a break is due, a blue ring on the dark sky of the break (with a checkmark when done) and grey when paused (with a camera icon during calls). Press to pause or resume during ordinary work, or to start a break when the card is up. During a break, hold it to skip, as long as you chose in the settings: the ring fills while you hold. A power symbol launches Stanza. The keyboard shortcut always controls the panel independently.

Stanza saves state locally at `~/Library/Application Support/StandingDeskTimer/state.json` every ten seconds and on transitions. The plugin reads the saved deadline about once a second, only while its key is on screen, and uses a 30-second fallback for stale data. For compatibility with older files, the phase named `standing` on disk means away, while `posture` describes desk position. The key uses [Lucide](https://lucide.dev) icons (ISC). Regenerate static icons with `node Scripts/generate-streamdeck-icons.js`.

## Look and cost

Stanza is glass over your desktop, with its own colours only where they say something. Oguz chose the break screen and the cards on 1 January 2027 (the design "Meridian & Dusk"). Warm orange is the desk and the one main button, cool blue is the break, grey is a pause. The sign of Stanza is an orange tile with the marks of a kitchen timer and its hand at the top. The same tile is the app icon, the badge of the reminder and the Stream Deck key that asks you to move.

- **The large dial lives in the panel only.** The break screen is the time, a line with one mark for each minute, and one suggestion. Its buttons are in one dock at the foot, or in two rows on a narrow screen.
- **A card has two parts:** the words above, a tray with the buttons below, and a thin line between them that runs out with the time.
- **The break screen** has its own dark sky, so a wallpaper can never turn it grey: cool for a break, warm for a long one, a little lighter when it is over. Its light rises once each time the break screen appears, then it stands still. The words grow with the screen, up to a size that still looks right on a large one.
- **When in doubt: fewer things, a bigger title, more air.**
- **Nothing moves all the time** except the clock: short fades, the fill of a button you hold, and one entrance of about two seconds when a break covers the screen (the light, the time, the line, the words, the buttons). Reduce Motion, Reduce Transparency and Increase Contrast are respected.
- **Glass needs macOS 26.** Older systems get a blur with a light edge. The cards are nearly solid, so their words are readable over any window.

The colours and the glass live in `Theme.swift`, the ring and the buttons in `CalmControls.swift`, the cards in `Cards.swift`, the break in `BreakScreen.swift`, the hold in `BreakHold.swift` and every time you can choose in `TimerSettings.swift`. `swift Scripts/make-icon.swift Scripts/AppIcon.icns` draws the icon.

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
