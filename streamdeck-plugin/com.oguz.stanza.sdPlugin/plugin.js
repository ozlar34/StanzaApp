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
// 4 Hz keeps the seconds even; the file is ~200 bytes and an image is sent
// only when it changed (once a second).
const POLL_MS = 250;
// Stanza rewrites state.json every 10 s while running; older than this = not running.
const STALE_AFTER_S = 30;
// Swift's JSONEncoder writes Date as seconds since 2001-01-01, not since 1970.
const APPLE_EPOCH_OFFSET_S = 978307200;
// On disk "sitting" = at the desk and "standing" = away on a break (the names
// older versions wrote); how you work at the desk is the separate `posture`.
// Lengths for a file without `intervalSeconds`, mirrored from TimerEngine.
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
    if (s.appRunning === false || !(ageS < STALE_AFTER_S)) return { mode: "off" };
    const total = s.intervalSeconds ?? TOTAL_S[s.state] ?? TOTAL_S.sitting;
    const mode = s.state === "standing" ? "away" : s.posture === "standing" ? "standing" : "sitting";
    if (s.wasPaused || !s.isRunning) return { mode: "paused", phase: mode, secondsLeft: s.currentSeconds, total };
    const secondsLeft = typeof s.deadline === "number"
      ? Math.ceil(s.deadline + APPLE_EPOCH_OFFSET_S - Date.now() / 1000)
      : s.currentSeconds - Math.floor(ageS);
    return { mode, secondsLeft, total };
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
    // Distributed notification that Stanza observes; contextual action independent of panel shortcut.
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
