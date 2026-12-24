import test from "node:test";
import assert from "node:assert/strict";
import { tints, toHsl, toRgb } from "../src/lib/backdrop.js";

const hue = (rgb) => toHsl(`#${rgb.map((v) => v.toString(16).padStart(2, "0")).join("")}`)[0];
const light = (rgb) => toHsl(`#${rgb.map((v) => v.toString(16).padStart(2, "0")).join("")}`)[2];

test("colors survive the trip to hue and back", () => {
  for (const [hex, rgb] of [["#2D6E6A", [45, 110, 106]], ["#B04A3C", [176, 74, 60]], ["#FFFFFF", [255, 255, 255]], ["#000000", [0, 0, 0]], ["#7A7A7A", [122, 122, 122]]]) {
    assert.deepEqual(toRgb(toHsl(hex)), rgb);
  }
});

test("one class gives its color and its neighbours", () => {
  const [own, warm, cool] = tints(["#3B7A57"], false);
  const h = toHsl("#3B7A57")[0];
  assert.ok(Math.abs(hue(own) - h) < 2);
  assert.ok(Math.abs(hue(warm) - (h + 38)) < 2);
  assert.ok(Math.abs(hue(cool) - (h - 38)) < 2);
});

test("neighbours wrap around red, and grey stays grey", () => {
  for (const c of tints(["#C02020"], false)) assert.ok(c.every((v) => v >= 0 && v <= 255));
  for (const [r, g, b] of tints(["#777777"], false)) assert.ok(r === g && g === b);
});

test("several classes give one color each, readable on light and dark pages", () => {
  const all = ["#101010", "#FAFAD2", "#2D6E6A", "#B04A3C"];
  assert.equal(tints(all, false).length, 4);
  for (const c of tints(all, false)) assert.ok(light(c) >= 0.35 && light(c) <= 0.56);
  for (const c of tints(all, true)) assert.ok(light(c) >= 0.59 && light(c) <= 0.79);
  assert.deepEqual(tints([], false), []);
});
