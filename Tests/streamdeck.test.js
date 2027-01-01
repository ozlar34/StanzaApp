const test = require("node:test");
const assert = require("node:assert/strict");
const { keySvg } = require("../streamdeck-plugin/com.oguz.stanza.sdPlugin/key-art.js");
const { keyState, nextLook } = require("../streamdeck-plugin/com.oguz.stanza.sdPlugin/key-state.js");
const { pressAction, holdKey } = require("../streamdeck-plugin/com.oguz.stanza.sdPlugin/key-press.js");

const now = 1893456000;
const appleNow = now - 978307200;
const state = {
  state: "sitting", posture: "standing", currentSeconds: 100,
  savedAt: appleNow - 5, isRunning: true
};

/** The hand of the badge: only the key that asks you to move has it. */
const BADGE = /M72 13V47/;

function read(changes = {}) {
  return keyState({ ...state, ...changes }, now);
}

test("deadline wins over the legacy estimate", () => {
  assert.equal(read().secondsLeft, 95);
  assert.equal(read({ deadline: appleNow + 42.25 }).secondsLeft, 43);
});

test("app quit and stale state show a launch key", () => {
  assert.equal(read({ appRunning: false }).mode, "off");
  assert.equal(read({ savedAt: appleNow - 30 }).mode, "off");
  assert.equal(read({ savedAt: appleNow - 29.99 }).mode, "standing");
});

test("pause retains posture, meeting shows camera, and away is distinct", () => {
  const paused = read({ wasPaused: true });
  assert.equal(paused.phase, "standing");
  assert.equal(paused.secondsLeft, 100);
  assert.equal(paused.meeting, undefined);
  assert.equal(read({ state: "standing" }).mode, "away");
  assert.equal(keySvg(paused).match(/<g transform=/g).length, 2);

  const inCall = read({ wasPaused: true, pauseReason: "meeting" });
  assert.equal(inCall.meeting, true);
  assert.equal(keySvg(inCall).match(/<g transform=/g).length, 1);
  assert.match(keySvg(inCall), /width="14" height="12"/);
});

test("time format and the colours of the app", () => {
  const doneSvg = keySvg({ mode: "away", secondsLeft: -3723, total: 300 });
  assert.match(doneSvg, />\+1:02:03</);
  assert.match(doneSvg, /#9EE6FF/);
  assert.match(doneSvg, /M20 6 9 17l-5-5/);

  const dueSvg = keySvg({ mode: "sitting", secondsLeft: -120, total: 1500 });
  assert.match(dueSvg, />\+2:00</);
  assert.match(dueSvg, BADGE);

  const deskSvg = keySvg({ mode: "sitting", secondsLeft: 120, total: 1500 });
  assert.match(deskSvg, />2:00</);
  assert.match(deskSvg, /#FF8F54/);
  assert.doesNotMatch(deskSvg, BADGE);
  assert.doesNotMatch(keySvg({ mode: "paused", phase: "sitting", secondsLeft: 120, total: 1500 }), /#FF8F54/);
});

test("the ring shows the part that is left", () => {
  const part = (view) => {
    const dash = keySvg(view).match(/stroke-dasharray="([\d.]+) ([\d.]+)"/);
    return dash ? Math.round(dash[1] / dash[2] * 100) / 100 : 1;
  };
  assert.equal(part({ mode: "sitting", secondsLeft: 750, total: 1500 }), 0.5);
  assert.equal(part({ mode: "away", secondsLeft: 300, total: 300 }), 1);
  assert.equal(part({ mode: "away", secondsLeft: 300, total: 300, held: 0.25 }), 0.25);
});

test("every state draws a key", () => {
  for (const mode of ["sitting", "standing", "away", "paused", "off"]) {
    for (const secondsLeft of [undefined, 90000, 1500, 1, 0, -1, -4754]) {
      const svg = keySvg({ mode, phase: "sitting", secondsLeft, total: 1500 });
      assert.match(svg, /^<svg .*<\/svg>$/);
      assert.doesNotMatch(svg, /NaN|undefined|Infinity/);
    }
  }
});

test("a press never ends a running break", () => {
  assert.equal(pressAction({ mode: "away", secondsLeft: 300 }), "hold");
  assert.equal(pressAction({ mode: "away", secondsLeft: 1 }), "hold");
  assert.equal(pressAction({ mode: "away", secondsLeft: 0 }), "toggle");
  assert.equal(pressAction({ mode: "sitting", secondsLeft: 10 }), "toggle");
  assert.equal(pressAction({ mode: "paused", phase: "away", secondsLeft: 100 }), "toggle");
  assert.equal(pressAction({ mode: "off" }), "open");
});

/** A hold with a clock that only moves when the test says so. */
function hold(seconds) {
  const log = [], parts = [];
  let time = 0, frame;
  const end = holdKey({
    seconds,
    start() { log.push("down"); return () => log.push("up"); },
    draw: (part) => parts.push(part),
    now: () => time,
    every: (run) => { frame = run; return 1; },
    stop: () => { frame = undefined; },
  });
  return { log, parts, end, wait(ms) { for (let t = 0; t < ms; t += 100) { time += 100; frame?.(); } }, running: () => frame !== undefined };
}

test("hold: letting go after one second stops it and shows the clock again", () => {
  const key = hold();
  assert.deepEqual(key.log, ["down"]);
  key.wait(1000);
  assert.equal(key.parts.at(-1).toFixed(2), "0.33");
  key.end();
  assert.deepEqual(key.log, ["down", "up"]);
  assert.equal(key.parts.at(-1), null);
  assert.equal(key.running(), false);
  key.end(); // A second key-up changes nothing.
  assert.deepEqual(key.log, ["down", "up"]);
});

test("hold: the ring is full after three seconds, and a lost key-up ends by itself", () => {
  const key = hold();
  key.wait(2900);
  assert.ok(key.parts.at(-1) < 1);
  key.wait(100);
  assert.equal(key.parts.at(-1), 1);
  assert.deepEqual(key.log, ["down"]);
  key.wait(5000);
  assert.deepEqual(key.log, ["down", "up"]);
  assert.equal(key.running(), false);
});

test("hold: the ring follows the time chosen in the settings", () => {
  const view = (skipHoldSeconds) => keyState({ ...state, state: "standing", deadline: appleNow + 100, skipHoldSeconds }, now);
  assert.equal(view(5).hold, 5);
  assert.equal("hold" in view(undefined), false);
  assert.equal("hold" in view("long"), false);
  const key = hold(5);
  key.wait(2500);
  assert.equal(key.parts.at(-1), 0.5);
});

test("bad or future-dated saves show the launch key", () => {
  for (const change of [
    { savedAt: appleNow + 3600 }, { savedAt: "yesterday" }, { state: "unknown" },
    { state: ["standing"] }, { posture: "unknown" }, { wasPaused: "false" }, { appRunning: "false" },
    { currentSeconds: 2 ** 31 }, { currentSeconds: -(2 ** 31) - 1 },
    { currentSeconds: null }, { deadline: "soon" }, { intervalSeconds: 0 }, { isRunning: "yes" }
  ]) {
    assert.equal(read(change).mode, "off", JSON.stringify(change));
  }
});

test("legacy saves without optional flags or posture still work", () => {
  const legacy = { currentSeconds: 96, isRunning: true, savedAt: appleNow - 12 };
  assert.deepEqual(keyState({ ...legacy, state: "standing" }, now),
    { mode: "away", secondsLeft: 84, total: 300 });
  assert.deepEqual(keyState({ ...legacy, state: "sitting" }, now),
    { mode: "sitting", secondsLeft: 84, total: 1500 });
});

test("a deadline at zero agrees with the due key", () => {
  const view = read({ deadline: appleNow });
  assert.equal(view.secondsLeft, 0);
  assert.match(keySvg(view), BADGE);
});

test("the key looks again when the shown second ends", () => {
  const look = (deadline, changes = {}) => nextLook({ ...state, deadline: appleNow + deadline, ...changes }, now);
  assert.equal(look(42.25), 255);
  assert.equal(look(42), 5);
  assert.equal(look(-3.5), 505);
  assert.equal(look(42.25, { isRunning: false }), 1000);
  assert.equal(nextLook(undefined, now), 1000);
  // Just after a change, the next look is a second away.
  assert.equal(look(41.995), 1000);
});
