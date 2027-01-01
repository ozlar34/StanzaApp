"use strict";

// What a press of the key means. A running break needs the same hold as
// "Hold to skip" on the break screen, so a short press then only shows the hint.
const HOLD_SECONDS = 3; // unless the settings of Stanza say something else
const FRAME_MS = 100;

function pressAction(view) {
  if (view.mode === "off") return "open";
  if (view.mode === "away" && view.secondsLeft > 0) return "hold";
  return "toggle";
}

/**
 * One press on a running break. Stanza itself counts the seconds and ends
 * the break; this only reports the press and its end, and draws the ring.
 * @param {object} io  seconds: how long the hold takes; start(): tell Stanza the key is down, until the returned
 *   function is called; draw(part): show 0 to 1, or null for the normal key.
 */
function holdKey({ start, draw, seconds = HOLD_SECONDS, now = Date.now, every = setInterval, stop = clearInterval }) {
  const began = now();
  let release = start();
  const timer = every(() => {
    const part = (now() - began) / (seconds * 1000);
    draw(Math.min(1, part));
    // A little longer than needed: Stanza hears the press later than the key does.
    if (part >= 1.25) end();
  }, FRAME_MS);
  draw(0);
  function end() {
    if (!release) return;
    stop(timer);
    release();
    release = null;
    draw(null);
  }
  return end;
}

module.exports = { pressAction, holdKey };
