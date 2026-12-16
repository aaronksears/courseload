// Formatting for Claude costs and token counts. Plain functions for `npm test`.

export function formatCost(usd) {
  if (usd === null || usd === undefined || Number.isNaN(usd)) return "";
  const neg = usd < 0;
  const v = Math.abs(usd);
  let out;
  if (v === 0) out = "$0";
  else if (v < 0.01) out = "<1¢";
  else if (v < 1) out = `${(v * 100).toFixed(v < 0.1 ? 1 : 0).replace(/\.0$/, "")}¢`;
  else out = `$${v.toFixed(2)}`;
  return neg ? `−${out}` : out;
}

export function formatTokens(n) {
  if (!n) return "0";
  if (n < 1000) return String(n);
  if (n < 1_000_000) return `${(n / 1000).toFixed(n < 10_000 ? 1 : 0).replace(/\.0$/, "")}k`;
  return `${(n / 1_000_000).toFixed(2).replace(/0$/, "").replace(/\.0$/, "")}M`;
}

// How many more summaries the remaining credit covers at the average cost so far.
export function summariesLeft(remaining, average) {
  if (remaining === null || remaining === undefined || !average) return null;
  return Math.max(0, Math.floor(remaining / average));
}

// "2027-01" -> "Jan 2027"
export function monthLabel(ym) {
  const [y, m] = ym.split("-").map(Number);
  return new Date(y, m - 1, 1).toLocaleDateString(undefined, { month: "short", year: "numeric" });
}
