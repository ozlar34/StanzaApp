"use strict";

// JSONEncoder stores Date as seconds since 2001-01-01. The app saves every 10 s.
const APPLE_EPOCH = 978307200;
const STALE_AFTER = 30;
const TOTAL = { sitting: 1500, standing: 300 };
const OFF = Object.freeze({ mode: "off" });

function keyState(saved, unixSeconds) {
  if (!saved || (saved.appRunning ?? true) !== true) return OFF;
  if (typeof saved.state !== "string" || !Object.hasOwn(TOTAL, saved.state)) return OFF;
  if (saved.posture != null && !["sitting", "standing"].includes(saved.posture)) return OFF;
  if (typeof saved.isRunning !== "boolean" || typeof (saved.wasPaused ?? false) !== "boolean") return OFF;
  // Match the Swift reader's signed 32-bit range, including overdue timers.
  if (!Number.isInteger(saved.currentSeconds) || saved.currentSeconds < -2147483648 ||
      saved.currentSeconds > 2147483647 || !Number.isFinite(saved.savedAt)) return OFF;

  const now = unixSeconds - APPLE_EPOCH;
  const age = now - saved.savedAt;
  // Allow for sub-millisecond rounding between Swift Date and JavaScript Date.
  if (age < -0.001 || age >= STALE_AFTER) return OFF;

  const total = saved.intervalSeconds ?? TOTAL[saved.state];
  if (!Number.isSafeInteger(total) || total <= 0) return OFF;

  // "standing" was the original disk name for a break. Desk posture is separate.
  const mode = saved.state === "standing" ? "away" :
    saved.posture === "standing" ? "standing" : "sitting";
  if (saved.wasPaused || !saved.isRunning) {
    const paused = { mode: "paused", phase: mode, secondsLeft: saved.currentSeconds, total };
    if (saved.pauseReason === "meeting") paused.meeting = true;
    return paused;
  }
  const deadline = saved.deadline ?? saved.savedAt + saved.currentSeconds;
  if (!Number.isFinite(deadline)) return OFF;
  const secondsLeft = Math.ceil(deadline - now);
  if (!Number.isSafeInteger(secondsLeft)) return OFF;
  const view = { mode, secondsLeft, total };
  // How long "Hold to skip" takes. Versions before January 2027 did not save it.
  if (mode === "away" && Number.isInteger(saved.skipHoldSeconds) && saved.skipHoldSeconds > 0) view.hold = saved.skipHoldSeconds;
  return view;
}

// Look again just after the shown second ends, so the key counts evenly with one
// read a second. A pause or a click then shows within a second.
function nextLook(saved, unixSeconds) {
  const deadline = saved?.deadline;
  if (saved?.isRunning !== true || !Number.isFinite(deadline)) return 1000;
  const left = deadline - (unixSeconds - APPLE_EPOCH);
  return Math.floor((left - Math.floor(left)) * 1000) + 5;
}

module.exports = { keyState, nextLook };
