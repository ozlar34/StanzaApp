// Stanza Stream Deck plugin: mirrors Stanza's state.json onto a key.
// Plain Node (Stream Deck's bundled runtime), no npm dependencies.
// Protocol: https://docs.elgato.com/streamdeck/sdk/ (SDK v2 WebSocket events).
"use strict";
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { execFile } = require("node:child_process");

const { keySvg } = require("./key-art.js");

const STATE_FILE = path.join(os.homedir(), "Library/Application Support/StandingDeskTimer/state.json");
const STANZA_BUNDLE_ID = "com.oguzooral.StandingDeskTimer";
// 4 Hz so the sitting-overtime glow can breathe; the file is ~100 bytes and
// an image is sent only when it changed (once a second outside that glow).
const POLL_MS = 250;
const PULSE_PERIOD_MS = 1600;
// Stanza rewrites state.json every 10 s while running; older than this = not running.
const STALE_AFTER_S = 30;
// Swift's JSONEncoder writes Date as seconds since 2001-01-01, not since 1970.
const APPLE_EPOCH_OFFSET_S = 978307200;
// Phase lengths, mirrored from TimerEngine.sittingDuration / standingDuration.
const TOTAL_S = { sitting: 1500, standing: 300 };

const arg = (name) => process.argv[process.argv.indexOf(name) + 1];
const ws = new WebSocket(`ws://127.0.0.1:${arg("-port")}`);
const visible = new Map(); // key context -> last { mode, image } sent

const send = (msg) => ws.readyState === WebSocket.OPEN && ws.send(JSON.stringify(msg));
const log = (message) => send({ event: "logMessage", payload: { message: `[stanza] ${message}` } });

/** Returns what to draw. Time left is derived from the last save, not re-read from Stanza. */
function readStanzaState() {
  try {
    const s = JSON.parse(fs.readFileSync(STATE_FILE, "utf8"));
    const ageS = Date.now() / 1000 - (s.savedAt + APPLE_EPOCH_OFFSET_S);
    if (!(ageS < STALE_AFTER_S)) return { mode: "off" };
    const total = TOTAL_S[s.state] ?? TOTAL_S.sitting;
    if (s.wasPaused || !s.isRunning) return { mode: "paused", secondsLeft: s.currentSeconds, total };
    const secondsLeft = s.currentSeconds - Math.floor(ageS);
    const mode = s.state === "standing" ? "standing" : "sitting";
    // Sitting overtime: the key glows until you press it (= switch).
    const pulse = mode === "sitting" && secondsLeft <= 0
      ? 0.5 - 0.5 * Math.cos((2 * Math.PI * (Date.now() % PULSE_PERIOD_MS)) / PULSE_PERIOD_MS)
      : 0;
    return { mode, secondsLeft, total, pulse: Math.round(pulse * 8) / 8 };
  } catch {
    return { mode: "off" }; // missing or half-written file: neutral, retry next poll
  }
}

function refresh(force = false) {
  const view = readStanzaState();
  const image = `data:image/svg+xml;base64,${Buffer.from(keySvg(view)).toString("base64")}`;
  for (const [context, last] of visible) {
    if (force || last.mode !== view.mode) log(`key -> ${view.mode}`);
    if (force || last.image !== image) send({ event: "setImage", context, payload: { image } });
    visible.set(context, { mode: view.mode, image });
  }
}

function onKeyDown(context) {
  const done = (err) => {
    if (err) { log(`key action failed: ${err.message}`); send({ event: "showAlert", context }); }
    setTimeout(refresh, 400); // Stanza saves on mode change; show it right away
  };
  if (readStanzaState().mode === "off") {
    execFile("open", ["-b", STANZA_BUNDLE_ID], done); // not running: launch it
  } else {
    // Distributed notification that Stanza observes; same as its pause/resume hotkey.
    const jxa = 'ObjC.import("Foundation"); $.NSDistributedNotificationCenter.defaultCenter' +
      '.postNotificationNameObjectUserInfoDeliverImmediately("com.oguz.stanza.toggle", $(), $(), true); ""';
    execFile("osascript", ["-l", "JavaScript", "-e", jxa], done);
  }
}

ws.onopen = () => {
  send({ event: arg("-registerEvent"), uuid: arg("-pluginUUID") });
  log(`registered; watching ${STATE_FILE}`);
};
ws.onmessage = ({ data }) => {
  const { event, context } = JSON.parse(data);
  if (event === "willAppear") {
    visible.set(context, {});
    // Keys placed with the old 5-state manifest can be saved on a state that no
    // longer exists, which hides setImage; there is one state now.
    send({ event: "setState", context, payload: { state: 0 } });
    // The digits are part of the image now; clear any title Stream Deck would draw on top.
    send({ event: "setTitle", context, payload: { title: "" } });
    refresh(true);
  }
  else if (event === "willDisappear") visible.delete(context);
  else if (event === "keyDown") onKeyDown(context);
};
ws.onclose = () => process.exit(0); // Stream Deck restarts plugins as needed

setInterval(refresh, POLL_MS);
