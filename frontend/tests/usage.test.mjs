import test from "node:test";
import assert from "node:assert/strict";
import { formatCost, formatTokens, summariesLeft } from "../src/lib/usage.js";

test("costs read as cents under a dollar", () => {
  assert.equal(formatCost(0.035), "3.5¢");
  assert.equal(formatCost(0.12), "12¢");
  assert.equal(formatCost(0.004), "<1¢");
  assert.equal(formatCost(4.85), "$4.85");
  assert.equal(formatCost(0), "$0");
  assert.equal(formatCost(-0.5), "−50¢");
  assert.equal(formatCost(null), "");
});

test("tokens are shortened", () => {
  assert.equal(formatTokens(950), "950");
  assert.equal(formatTokens(1500), "1.5k");
  assert.equal(formatTokens(23000), "23k");
  assert.equal(formatTokens(1_250_000), "1.25M");
});

test("summaries left from credit", () => {
  assert.equal(summariesLeft(4.85, 0.035), 138);
  assert.equal(summariesLeft(null, 0.03), null);
  assert.equal(summariesLeft(-1, 0.03), 0);
});
