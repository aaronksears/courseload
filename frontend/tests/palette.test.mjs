import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PRESET_PALETTES, SOFT, TYPE_COLORS, contrast, hexToRgb, mix, paletteVars, textOn } from "../src/lib/palette.js";

const rgb = (s) => s.split(" ").map(Number);
// Awkward custom ones: low contrast, colorful text, mid gray.
const custom = [
  { paper: "#FFFFFF", surface: "#FFFFFF", ink: "#5A5A5A", accent: "#FFD000", bloom: "#00FFAA" },
  { paper: "#E8D8FF", surface: "#FFF7D6", ink: "#3A1060", accent: "#FF0080", bloom: "#0080FF" },
  { paper: "#000000", surface: "#101010", ink: "#C8C8C8", accent: "#00FF00", bloom: "#FF00FF" },
].map((colors, i) => ({ id: `custom ${i}`, colors }));

test("secondary text, type labels and warnings are readable in every palette", () => {
  for (const { id, colors } of [...PRESET_PALETTES, ...custom]) {
    const v = paletteVars(colors);
    const surface = rgb(v["--surface"]);
    const check = (name, on) => assert.ok(contrast(rgb(v[name]), on) >= 4.5, `${id} ${name}: ${contrast(rgb(v[name]), on).toFixed(2)}`);
    for (const ground of ["--paper", "--surface", "--wash"]) check("--quiet", rgb(v[ground]));
    for (const [type, hex] of Object.entries(TYPE_COLORS)) {
      check(`--type-${type}`, surface);
      check(`--type-${type}`, mix(surface, hexToRgb(hex), SOFT));
    }
    check("--danger", mix(surface, rgb(v["--danger"]), 0.12));
  }
});

test("the default colors in index.css match the default palette", () => {
  const css = readFileSync(new URL("../src/index.css", import.meta.url), "utf8");
  const v = paletteVars(PRESET_PALETTES[0].colors);
  for (const name of ["--quiet", ...Object.keys(TYPE_COLORS).map((t) => `--type-${t}`)]) assert.ok(css.includes(`${name}: ${v[name]};`), `${name}: ${v[name]};`);
});

test("text on a class color is the easier of white and black to read", () => {
  assert.equal(textOn("#C4952F"), "#1C1C1C");
  assert.equal(textOn("#2D6E6A"), "#FFFFFF");
});
