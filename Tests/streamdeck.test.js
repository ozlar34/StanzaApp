const test = require("node:test");
const assert = require("node:assert/strict");
const { keySvg } = require("../streamdeck-plugin/com.oguz.stanza.sdPlugin/key-art.js");
const { keyState, nextLook } = require("../streamdeck-plugin/com.oguz.stanza.sdPlugin/key-state.js");

const now = 1893456000;
const appleNow = now - 978307200;
const state = {
  state: "sitting", posture: "standing", currentSeconds: 100,
  savedAt: appleNow - 5, isRunning: true
};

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

test("time format and kitchen-timer colours", () => {
  const doneSvg = keySvg({ mode: "away", secondsLeft: -3723, total: 300 });
  assert.match(doneSvg, />\+1:02:03</);
  assert.match(doneSvg, /#5B8DEF/);
  assert.match(doneSvg, /M20 6 9 17l-5-5/);

  const dueSvg = keySvg({ mode: "sitting", secondsLeft: -120, total: 1500 });
  assert.match(dueSvg, />\+02:00</);
  assert.match(dueSvg, /fill="#C7331C"/);

  const deskSvg = keySvg({ mode: "sitting", secondsLeft: 120, total: 1500 });
  assert.match(deskSvg, />02:00</);
  assert.match(deskSvg, /#EE4F35/);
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
  assert.match(keySvg(view), /fill="#C7331C"/);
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
