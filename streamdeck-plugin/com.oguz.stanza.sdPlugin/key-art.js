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
  paused: '<rect x="14" y="3" width="5" height="18" rx="1"/><rect x="5" y="3" width="5" height="18" rx="1"/>', // pause
  off: '<path d="M12 2v10"/><path d="M18.4 6.6a9 9 0 1 1-12.77.04"/>', // power
};

// The app's palette: indigo = sitting, amber = up. Brightened for a dark key.
const COLOR = { sitting: "#7F86FF", standing: "#FFA23A", paused: "#9AA0AA", off: "#5C616B" };
const BG = "#0B0C10";
const RING_R = 64;
const RING_W = 8;
const CIRC = 2 * Math.PI * RING_R;
const FONT = "'SF Pro Rounded', 'SF Pro Display', -apple-system, 'Helvetica Neue', Arial, sans-serif";

/** One glyph, `size` px wide, centered on (cx, cy). */
function glyph(name, cx, cy, size, color) {
  const s = size / 24;
  return `<g transform="translate(${cx - size / 2} ${cy - size / 2}) scale(${s})" fill="none" ` +
    `stroke="${color}" color="${color}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">` +
    `${GLYPH[name]}</g>`;
}

/** Negative seconds = overtime: "+MM:SS". */
function mmss(sec) {
  const t = Math.abs(sec);
  return `${sec < 0 ? "+" : ""}${String(Math.floor(t / 60)).padStart(2, "0")}:${String(t % 60).padStart(2, "0")}`;
}

/**
 * @param {object} k
 * @param {"sitting"|"standing"|"paused"|"off"} k.mode  paused: k.under is the paused phase
 * @param {number} [k.secondsLeft]  omitted = no digits (static images)
 * @param {number} [k.total]  phase length; ring shows secondsLeft / total
 * @param {number} [k.pulse]  0..1, only for sitting overtime: drives the glow
 */
function keySvg({ mode, secondsLeft, total, pulse = 0 }) {
  const hasTime = typeof secondsLeft === "number";
  const overtime = hasTime && secondsLeft <= 0;
  // Sitting overtime turns amber and shows the standing figure: "stand up now".
  const sitOver = mode === "sitting" && overtime;
  const tint = sitOver ? COLOR.standing : COLOR[mode];
  const icon = sitOver ? "standing" : mode;

  const glowOpacity = sitOver ? 0.30 + 0.40 * pulse : mode === "off" ? 0 : 0.22;
  const parts = [
    `<svg xmlns="http://www.w3.org/2000/svg" width="144" height="144" viewBox="0 0 144 144">`,
    `<defs><radialGradient id="g" cx="50%" cy="40%" r="62%">` +
      `<stop offset="0" stop-color="${tint}" stop-opacity="${glowOpacity.toFixed(3)}"/>` +
      `<stop offset="1" stop-color="${tint}" stop-opacity="0"/></radialGradient></defs>`,
    `<rect width="144" height="144" fill="${BG}"/>`,
    `<rect width="144" height="144" fill="url(#g)"/>`,
  ];

  if (mode !== "off") {
    parts.push(`<circle cx="72" cy="72" r="${RING_R}" fill="none" stroke="#FFFFFF" stroke-opacity="0.09" stroke-width="${RING_W}"/>`);
    // Full ring when there is no time (static image) or in overtime; else the share left.
    const frac = !hasTime || overtime ? 1 : Math.min(1, Math.max(0, secondsLeft / total));
    const ringOpacity = sitOver ? 0.55 + 0.45 * pulse : mode === "paused" ? 0.6 : 1;
    if (frac >= 1) {
      parts.push(`<circle cx="72" cy="72" r="${RING_R}" fill="none" stroke="${tint}" stroke-opacity="${ringOpacity.toFixed(3)}" stroke-width="${RING_W}"/>`);
    } else if (frac > 0.004) {
      parts.push(`<circle cx="72" cy="72" r="${RING_R}" fill="none" stroke="${tint}" stroke-opacity="${ringOpacity}" ` +
        `stroke-width="${RING_W}" stroke-linecap="round" stroke-dasharray="${(CIRC * frac).toFixed(2)} ${CIRC.toFixed(2)}" ` +
        `transform="rotate(-90 72 72)"/>`);
    }
  }

  if (!hasTime) {
    parts.push(glyph(icon, 72, 72, 48, tint)); // static image: glyph alone, centered
  } else {
    parts.push(glyph(icon, 72, 49, 30, tint));
    const text = mmss(secondsLeft);
    // Fit the digits inside the ring: ~0.56 em per character.
    const size = Math.min(34, Math.floor(100 / (0.56 * text.length)));
    const inkOpacity = mode === "paused" ? 0.6 : 1;
    parts.push(`<text x="72" y="103" text-anchor="middle" font-family="${FONT}" font-size="${size}" ` +
      `font-weight="700" fill="#FFFFFF" fill-opacity="${inkOpacity}">${text}</text>`);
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
