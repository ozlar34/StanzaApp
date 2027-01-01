// Stanza Stream Deck plugin: mirrors Stanza's state.json onto a key.
// Plain Node (Stream Deck's bundled runtime), no npm dependencies.
// Protocol: https://docs.elgato.com/streamdeck/sdk/ (SDK v2 WebSocket events).
"use strict";
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { execFile, spawn } = require("node:child_process");

const { keyState, nextLook } = require("./key-state.js");
const { keySvg } = require("./key-art.js");
const { pressAction, holdKey } = require("./key-press.js");

const STATE_FILE = path.join(os.homedir(), "Library/Application Support/StandingDeskTimer/state.json");
const STANZA_BUNDLE_ID = "com.oguzooral.StandingDeskTimer";

const arg = (name) => process.argv[process.argv.indexOf(name) + 1];
const ws = new WebSocket(`ws://127.0.0.1:${arg("-port")}`);
const visible = new Map(); // key context -> last { mode, look } sent
const holds = new Map(); // key context -> function that ends the hold
let timer = null; // runs only while a key is on screen

const send = (msg) => ws.readyState === WebSocket.OPEN && ws.send(JSON.stringify(msg));
const log = (message) => send({ event: "logMessage", payload: { message: `[stanza] ${message}` } });

function readStanzaState(now = Date.now() / 1000) {
  try {
    const saved = JSON.parse(fs.readFileSync(STATE_FILE, "utf8"));
    return { view: keyState(saved, now), saved };
  } catch {
    return { view: { mode: "off" } };
  }
}

function refresh() {
  clearTimeout(timer);
  if (!visible.size) return;
  const now = Date.now() / 1000; // one time for both, or a second could be skipped
  const { view, saved } = readStanzaState(now);
  timer = setTimeout(refresh, nextLook(saved, now));
  const look = JSON.stringify(view);
  let image;
  for (const [context, last] of visible) {
    if (holds.has(context)) continue; // the hold draws this key
    if (last.mode !== view.mode) log(`key -> ${view.mode}`);
    if (last.look !== look) {
      image ??= `data:image/svg+xml;base64,${Buffer.from(keySvg(view)).toString("base64")}`;
      send({ event: "setImage", context, payload: { image } });
    }
    visible.set(context, { mode: view.mode, look });
  }
}

// Distributed notifications that Stanza observes, independent of the panel shortcut.
const POST = 'ObjC.import("Foundation"); ObjC.import("unistd"); const post = (name) => ' +
  '$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately("com.oguz.stanza." + name, $(), $(), true); ';

function onKeyDown(context) {
  const done = (err) => {
    if (err) { log(`key action failed: ${err.message}`); send({ event: "showAlert", context }); }
    setTimeout(refresh, 400); // Stanza saves on mode change; show it right away
  };
  const { view } = readStanzaState();
  const action = pressAction(view);
  if (action === "open") execFile("open", ["-b", STANZA_BUNDLE_ID], done); // not running: launch it
  else if (action === "toggle") execFile("osascript", ["-l", "JavaScript", "-e", POST + 'post("toggle"); ""'], done);
  else {
    holds.get(context)?.();
    const seconds = view.hold;
    holds.set(context, holdKey({
      seconds,
      // Repeats while the key is down. It also stops by itself when this plugin
      // is gone, and Stanza takes silence for letting go.
      start() {
        const child = spawn("osascript", ["-l", "JavaScript", "-e", POST +
          `const parent = $.getppid(); for (let i = 0; i < ${Math.ceil((seconds ?? 3) * 5) + 10} && $.getppid() === parent; i++) { post("hold"); delay(0.2); } ""`],
          { stdio: "ignore" });
        child.on("error", done);
        return () => {
          child.kill();
          execFile("osascript", ["-l", "JavaScript", "-e", POST + 'post("release"); ""'], () => {});
        };
      },
      draw(part) {
        if (part === null) {
          holds.delete(context);
          if (visible.has(context)) visible.set(context, {});
          return refresh();
        }
        const image = `data:image/svg+xml;base64,${Buffer.from(keySvg({ ...view, held: part })).toString("base64")}`;
        send({ event: "setImage", context, payload: { image } });
      },
    }));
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
    refresh();
  }
  else if (event === "willDisappear") {
    visible.delete(context);
    holds.get(context)?.(); // a key that leaves the screen can no longer be let go
    refresh();
  }
  else if (event === "keyDown") onKeyDown(context);
  else if (event === "keyUp") holds.get(context)?.();
};
ws.onclose = () => process.exit(0); // Stream Deck restarts plugins as needed
