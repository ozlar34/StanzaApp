// Draws one Stanza key as a 144x144 SVG string. Pure: no I/O, no clock.
// Used live by plugin.js (setImage) and by Scripts/generate-streamdeck-icons.js
// for the static manifest images, so both always share one design.
"use strict";

// Glyphs: Lucide icons v1.91.0 (https://lucide.dev), ISC License,
// Copyright (c) Lucide Contributors. 24x24 viewBox, stroke-drawn.
const GLYPH = {
  sitting: '<path d="M19 9V6a2 2 0 0 0-2-2H7a2 2 0 0 0-2 2v3"/>' +
    '<path d="M3 16a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-5a2 2 0 0 0-4 0v1.5a.5.5 0 0 1-.5.5h-9a.5.5 0 0 1-.5-.5V11a2 2 0 0 0-4 0z"/>' +
    '<path d="M5 18v2"/><path d="M19 18v2"/>', // armchair
  standing: '<path d="M12 8v6"/>' +
    '<path d="m16 21-.59-1.27A32.6 32.6 0 0 0 12 14a32.6 32.6 0 0 0-3.41 5.73L8 21"/>' +
    '<path d="M5 6s3.5 2 7 2 7-2 7-2"/><circle cx="12" cy="4" r="1" fill="currentColor"/>', // person-standing
  away: '<path d="M4 16v-2.38C4 11.5 2.97 10.5 3 8c.03-2.72 1.49-6 4.5-6C9.37 2 10 3.8 10 5.5c0 3.11-2 5.66-2 8.68V16a2 2 0 1 1-4 0Z"/>' +
    '<path d="M20 20v-2.38c0-2.12 1.03-3.12 1-5.62-.03-2.72-1.49-6-4.5-6C14.63 6 14 7.8 14 9.5c0 3.11 2 5.66 2 8.68V20a2 2 0 1 0 4 0Z"/>' +
    '<path d="M16 17h4"/><path d="M4 13h4"/>', // footprints
  paused: '<rect x="14" y="3" width="5" height="18" rx="1"/><rect x="5" y="3" width="5" height="18" rx="1"/>', // pause
  call: '<path d="m16 13 5.223 3.482a.5.5 0 0 0 .777-.416V7.87a.5.5 0 0 0-.752-.432L16 10.5"/>' +
    '<rect x="2" y="6" width="14" height="12" rx="2"/>', // video
  check: '<path d="M20 6 9 17l-5-5"/>', // check
  off: '<path d="M12 2v10"/><path d="M18.4 6.6a9 9 0 1 1-12.77.04"/>', // power
};

// The colours of the app: warm at the desk, cool on the night sky of the break
// screen, grey when paused, and the full warm badge when it is time to move.
const WARM = ["#FF8F54", "#ED3D2B"];
const COOL = ["#9EE6FF", "#5C9EFF"];
const GREY = ["#A9ADB8", "#7F8490"];
const LOOK = {
  sitting: { ring: WARM, ground: ["#2A1B22", "#131218"] },
  standing: { ring: WARM, ground: ["#2A1B22", "#131218"] },
  away: { ring: COOL, ground: ["#2A2390", "#0B1038"] },
  paused: { ring: GREY, ground: ["#26272E", "#131318"] },
  off: { ring: GREY, ground: ["#26272E", "#131318"] },
};
const RING_R = 61;
const RING_W = 7;
const CIRC = 2 * Math.PI * RING_R;
const FONT = "'SF Pro Display', -apple-system, 'Helvetica Neue', Arial, sans-serif";

/** One glyph, `size` px wide, centered on (cx, cy). */
function glyph(name, cx, cy, size, color, opacity = 1) {
  const s = size / 24;
  return `<g transform="translate(${cx - size / 2} ${cy - size / 2}) scale(${s})" fill="none" ` +
    `stroke="${color}" color="${color}" stroke-opacity="${opacity}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">` +
    `${GLYPH[name]}</g>`;
}

/** Keep the sign visible even when the key is paused or displayed in grayscale. */
function mmss(sec) {
  const t = Math.abs(sec);
  if (t >= 3600) return Math.floor(t/3600) + ":" +
    String(Math.floor(t/60)%60).padStart(2, "0") + ":" + String(t%60).padStart(2, "0");
  return `${Math.floor(t / 60)}:${String(t % 60).padStart(2, "0")}`;
}

/** The marks and the hand of the app icon. The digits below need the lower half. */
function badge() {
  const at = (mark, r) => {
    const angle = mark / 12 * 2 * Math.PI;
    return `${(72 + r * Math.sin(angle)).toFixed(1)} ${(72 - r * Math.cos(angle)).toFixed(1)}`;
  };
  let marks = "";
  for (let mark = 1; mark < 12; mark++) marks += `M${at(mark, 60)}L${at(mark, 51)}`;
  return `<path d="${marks}" stroke="#FFFFFF" stroke-opacity="0.66" stroke-width="5" stroke-linecap="round"/>` +
    `<path d="M72 13V47" stroke="#FFFFFF" stroke-width="10" stroke-linecap="round"/>`;
}

function text(words, y, size, opacity = 1) {
  return `<text x="72" y="${y}" text-anchor="middle" font-family="${FONT}" font-size="${size}" ` +
    `font-weight="700" fill="#FFFFFF" fill-opacity="${opacity}">${words}</text>`;
}

/**
 * @param {object} k
 * @param {"sitting"|"standing"|"away"|"paused"|"off"} k.mode
 * @param {number} [k.secondsLeft]  omitted = no digits (static images)
 * @param {number} [k.total]  phase length; ring shows secondsLeft / total
 * @param {number} [k.held]  0 to 1: how far "Hold to skip" is
 */
function keySvg({ mode, phase, meeting, secondsLeft, total, held }) {
  const hasTime = typeof secondsLeft === "number";
  const overtime = hasTime && secondsLeft <= 0;
  const due = (mode === "sitting" || mode === "standing") && overtime;
  const breakDone = mode === "away" && overtime;
  const holding = typeof held === "number";
  const ring = holding ? WARM : LOOK[mode].ring;
  const ground = due ? WARM : LOOK[mode].ground;
  const stops = ([from, to]) => `<stop offset="0" stop-color="${from}"/><stop offset="1" stop-color="${to}"/>`;
  const parts = [
    `<svg xmlns="http://www.w3.org/2000/svg" width="144" height="144" viewBox="0 0 144 144">`,
    `<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">${stops(ground)}</linearGradient>` +
      `<linearGradient id="r" gradientUnits="userSpaceOnUse" x1="20" y1="10" x2="124" y2="134">${stops(ring)}</linearGradient></defs>`,
    `<rect width="144" height="144" fill="url(#g)"/>`,
  ];

  if (due) {
    parts.push(badge());
  } else if (mode !== "off") {
    parts.push(`<circle cx="72" cy="72" r="${RING_R}" fill="none" stroke="#FFFFFF" stroke-opacity="0.13" stroke-width="${RING_W}"/>`);
    // Full ring when there is no time (static image) or in overtime; else the share left.
    const frac = holding ? Math.min(1, Math.max(0, held)) : !hasTime || overtime ? 1 : Math.min(1, Math.max(0, secondsLeft / total));
    const width = holding ? RING_W + 3 : RING_W;
    const opacity = mode === "paused" ? 0.7 : 1;
    if (frac >= 1) {
      parts.push(`<circle cx="72" cy="72" r="${RING_R}" fill="none" stroke="url(#r)" stroke-opacity="${opacity}" stroke-width="${width}"/>`);
    } else if (frac > 0.004) {
      parts.push(`<circle cx="72" cy="72" r="${RING_R}" fill="none" stroke="url(#r)" stroke-opacity="${opacity}" ` +
        `stroke-width="${width}" stroke-linecap="round" stroke-dasharray="${(CIRC * frac).toFixed(2)} ${CIRC.toFixed(2)}" ` +
        `transform="rotate(-90 72 72)"/>`);
    }
  }

  if (!hasTime) {
    parts.push(glyph(mode, 72, 72, 48, GREY[0])); // static image: glyph alone, centered
  } else if (holding) {
    parts.push(text("Keep", 68, 24), text("holding…", 92, 20));
  } else {
    if (breakDone) parts.push(glyph("check", 72, 50, 34, COOL[0]));
    else if (mode === "paused" && meeting) parts.push(glyph("call", 72, 48, 30, GREY[0]));
    else if (mode === "paused" && phase) parts.push(glyph("paused", 55, 48, 24, GREY[0]), glyph(phase, 89, 48, 26, GREY[0]));
    else if (!due) parts.push(glyph(mode, 72, 47, 28, mode === "away" ? COOL[0] : WARM[0]));
    const digits = (secondsLeft < 0 ? "+" : "") + mmss(secondsLeft);
    // Fit the digits inside the ring: ~0.56 em per character.
    const size = Math.min(34, Math.floor((due ? 84 : 100) / (0.56 * digits.length)));
    parts.push(text(digits, due ? 92 : 102, size, mode === "paused" ? 0.7 : 1));
  }
  parts.push("</svg>");
  return parts.join("");
}

/** Transparent white glyph for the action list and category icons. */
function iconSvg(name, size) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">` +
    `${glyph(name, size / 2, size / 2, size, "#FFFFFF")}</svg>`;
}

module.exports = { keySvg, iconSvg };
