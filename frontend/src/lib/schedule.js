// Working with the days GET /api/schedule returns (backend/app/schedule.py).
import { toMinutes } from "./blocks.js";

export const firstName = (name) => (name || "").trim().split(/\s+/)[0] || "";

// Everything with a time on it, as { key, kind, title, sub, color, start, end, busy } in minutes.
export function timedItems(day) {
  if (!day) return [];
  const items = [
    ...day.meetings.map((m, i) => ({ key: `m${i}`, kind: "class", title: m.title, sub: m.place, color: m.color, start: toMinutes(m.start), end: toMinutes(m.end), busy: true })),
    ...day.events.filter((e) => !e.all_day).map((e) => ({ key: e.key, kind: "event", title: e.title, sub: e.place, color: e.color, start: toMinutes(e.start), end: toMinutes(e.end), busy: e.busy })),
    ...day.blocks.map((b, i) => ({ key: `b${i}`, kind: "block", title: b.title, sub: b.class, color: b.color, start: toMinutes(b.start), end: toMinutes(b.start) + b.minutes, busy: true })),
  ];
  return items.filter((x) => x.start != null).sort((a, b) => a.start - b.start || b.end - a.end);
}

// The stretches between `from` and `to` when nobody has anything on, at least `min` minutes long.
export function freeTimes(days, { from = 8 * 60, to = 22 * 60, min = 30 } = {}) {
  const taken = days.flatMap(timedItems).filter((x) => x.busy).sort((a, b) => a.start - b.start);
  const free = [];
  let at = from;
  for (const x of [...taken, { start: to, end: to }]) {
    const end = Math.min(x.start, to);
    if (end - at >= min) free.push({ start: at, end });
    at = Math.max(at, x.end);
  }
  return free;
}

// For days side by side: events on everyone's calendar are pulled out so they show once, across
// all the columns. One that overlaps something else stays in each column, where there's room for both.
export function splitShared(days) {
  const columns = days.map(timedItems);
  if (columns.length < 2) return { together: [], columns };
  const together = columns[0].filter((x) => x.kind === "event" && columns.every((c) =>
    c.some((y) => y.key === x.key) && !c.some((y) => y.key !== x.key && y.start < x.end && y.end > x.start)));
  const keys = new Set(together.map((x) => x.key));
  return { together, columns: columns.map((c) => c.filter((x) => !keys.has(x.key))) };
}

// The same for lists: events everyone has, then each person's day without them.
export function splitEvents(days) {
  const all = days.map((d) => d.events);
  const together = all.length < 2 ? [] : all[0].filter((e) => all.every((list) => list.some((x) => x.key === e.key)));
  const keys = new Set(together.map((e) => e.key));
  return { together, days: days.map((d) => ({ ...d, events: d.events.filter((e) => !keys.has(e.key)) })) };
}
