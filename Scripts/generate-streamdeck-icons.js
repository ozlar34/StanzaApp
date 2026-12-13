#!/usr/bin/env node
// Writes the Stream Deck plugin's static images from the same drawing code the
// plugin uses live (key-art.js). The key image only shows until the plugin
// connects and starts sending live images, so it is the neutral "off" look.
// Run from the repo root: node Scripts/generate-streamdeck-icons.js
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const { keySvg, iconSvg } = require("../streamdeck-plugin/com.oguz.stanza.sdPlugin/key-art.js");

const outDir = path.join(__dirname, "../streamdeck-plugin/com.oguz.stanza.sdPlugin/imgs");
const files = {
  "key.svg": keySvg({ mode: "off" }),
  "action.svg": iconSvg("standing", 20), // action list icon
  "plugin.svg": iconSvg("standing", 28), // plugin + category icon
};
for (const [name, svg] of Object.entries(files)) fs.writeFileSync(path.join(outDir, name), svg + "\n");
console.log(`Wrote ${Object.keys(files).join(", ")} to ${outDir}`);
