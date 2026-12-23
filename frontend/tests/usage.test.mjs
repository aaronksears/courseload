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

import { summaryCost, formatEstimate } from "../src/lib/usage.js";

test("summary cost matches the server's pricing", () => {
  const sonnet = { input: 2, output: 10 };
  const haiku = { input: 0.1, output: 0.5, long_input: 0.5, long_output: 2.5 };
  assert.equal(summaryCost(sonnet, "batch", 28000, 5000), (0.056 + 0.05) / 2);
  assert.equal(summaryCost(sonnet, "standard", 28000, 5000), 0.056 + 0.05);
  assert.ok(Math.abs(summaryCost(haiku, "standard", 200000, 0) - 0.1) < 1e-9);
  // Ten lectures of 20k tokens are ten short prompts, not one long one.
  assert.ok(Math.abs(summaryCost(haiku, "standard", 200000, 0, 10) - 0.02) < 1e-9);
  assert.equal(formatEstimate(0.0027), "0.27¢");
  assert.equal(formatEstimate(0.053), "5.3¢");
});
