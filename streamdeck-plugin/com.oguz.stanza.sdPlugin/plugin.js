// Stanza Stream Deck plugin: mirrors Stanza's state.json onto a key.
// Plain Node (Stream Deck's bundled runtime), no npm dependencies.
// Protocol: https://docs.elgato.com/streamdeck/sdk/ (SDK v2 WebSocket events).
"use strict";
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { execFile } = require("node:child_process");

const STATE_FILE = path.join(os.homedir(), "Library/Application Support/StandingDeskTimer/state.json");
const STANZA_BUNDLE_ID = "com.oguzooral.StandingDeskTimer";
const POLL_MS = 1000; // also the countdown tick; the file is ~100 bytes
// Stanza rewrites state.json every 10 s while running; older than this = not running.
const STALE_AFTER_S = 30;
// Swift's JSONEncoder writes Date as seconds since 2001-01-01, not since 1970.
const APPLE_EPOCH_OFFSET_S = 978307200;
const STATE = { sitting: 0, standing: 1, paused: 2, off: 3, overtime: 4 }; // indexes into manifest States

const arg = (name) => process.argv[process.argv.indexOf(name) + 1];
const ws = new WebSocket(`ws://127.0.0.1:${arg("-port")}`);
const visible = new Map(); // key context -> last { state, title } sent

const send = (msg) => ws.readyState === WebSocket.OPEN && ws.send(JSON.stringify(msg));
const log = (message) => send({ event: "logMessage", payload: { message: `[stanza] ${message}` } });

// Negative = overtime (the phase ran out, the user has not switched yet): "+MM:SS".
const mmss = (sec) => {
  const t = Math.abs(sec);
  return `${sec < 0 ? "+" : ""}${String(Math.floor(t / 60)).padStart(2, "0")}:${String(t % 60).padStart(2, "0")}`;
};

/** Returns { state, title } for the key. Time left is derived from the last save, not re-read from Stanza. */
function readStanzaState() {
  try {
    const s = JSON.parse(fs.readFileSync(STATE_FILE, "utf8"));
    const ageS = Date.now() / 1000 - (s.savedAt + APPLE_EPOCH_OFFSET_S);
    if (!(ageS < STALE_AFTER_S)) return { state: STATE.off, title: "" };
    if (s.wasPaused || !s.isRunning) return { state: STATE.paused, title: mmss(s.currentSeconds) };
    const left = s.currentSeconds - Math.floor(ageS);
    if (s.state === "standing") return { state: STATE.standing, title: mmss(left) };
    // Sitting overtime: alternate the bright "stand up" image with the sitting
    // one each second, so the key pulses until you press it (= switch).
    const pulse = left <= 0 && Math.floor(Date.now() / 1000) % 2 === 0;
    return { state: pulse ? STATE.overtime : STATE.sitting, title: mmss(left) };
  } catch {
    return { state: STATE.off, title: "" }; // missing or half-written file: neutral, retry next poll
  }
}

function refresh(force = false) {
  const { state, title } = readStanzaState();
  for (const [context, last] of visible) {
    if (force || last.state !== state) {
      // The overtime pulse flips the state every second; don't log each flip.
      const pulseFlip = [state, last.state].every((s) => s === STATE.sitting || s === STATE.overtime);
      if (!pulseFlip) log(`key -> ${Object.keys(STATE)[state]} ${title}`);
      send({ event: "setState", context, payload: { state } });
    }
    if (force || last.title !== title) send({ event: "setTitle", context, payload: { title } });
    visible.set(context, { state, title });
  }
}

function onKeyDown(context) {
  const done = (err) => {
    if (err) { log(`key action failed: ${err.message}`); send({ event: "showAlert", context }); }
    setTimeout(refresh, 400); // Stanza saves on mode change; show it right away
  };
  if (readStanzaState().state === STATE.off) {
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
  if (event === "willAppear") { visible.set(context, {}); refresh(true); }
  else if (event === "willDisappear") visible.delete(context);
  else if (event === "keyDown") onKeyDown(context);
};
ws.onclose = () => process.exit(0); // Stream Deck restarts plugins as needed

setInterval(refresh, POLL_MS);
