// Time helpers for the daily planner. Times are "HH:MM" strings, like the API.
export const toMinutes = (hhmm) => {
  if (!hhmm) return null;
  const [h, m] = hhmm.split(":").map(Number);
  return Number.isNaN(h) ? null : h * 60 + (m || 0);
};
export const toHHMM = (mins) => {
  const m = Math.max(0, Math.min(24 * 60 - 1, Math.round(mins)));
  return `${String(Math.floor(m / 60)).padStart(2, "0")}:${String(m % 60).padStart(2, "0")}`;
};
export const snap = (mins, step = 15) => Math.round(mins / step) * step;

export function formatClock(mins, withPeriod = true) {
  const h = Math.floor(mins / 60) % 24;
  const m = mins % 60;
  const h12 = h % 12 || 12;
  const time = m ? `${h12}:${String(m).padStart(2, "0")}` : `${h12}`;
  return withPeriod ? `${time} ${h < 12 ? "AM" : "PM"}` : time;
}
export const formatRange = (start, minutes) => {
  const end = start + minutes;
  const samePeriod = Math.floor(start / 720) === Math.floor(end / 720);
  return `${formatClock(start, !samePeriod)} to ${formatClock(end)}`;
};
export function formatDuration(mins) {
  const h = Math.floor(mins / 60);
  const m = mins % 60;
  return h && m ? `${h}h ${m}m` : h ? `${h}h` : `${m}m`;
}

// Side-by-side columns for overlapping items. Each item needs start and end (minutes).
// Returns a Map of item -> { lane, lanes }.
export function layoutLanes(items) {
  const sorted = [...items].sort((a, b) => a.start - b.start || b.end - a.end);
  const out = new Map();
  let cluster = [];
  let clusterEnd = -1;
  const flush = () => {
    const laneEnds = [];
    for (const it of cluster) {
      let lane = laneEnds.findIndex((end) => end <= it.start);
      if (lane === -1) lane = laneEnds.length;
      laneEnds[lane] = it.end;
      out.set(it, { lane });
    }
    for (const it of cluster) out.get(it).lanes = laneEnds.length;
    cluster = [];
  };
  for (const it of sorted) {
    if (it.start >= clusterEnd && cluster.length) flush();
    cluster.push(it);
    clusterEnd = Math.max(clusterEnd, it.end);
  }
  if (cluster.length) flush();
  return out;
}

// Class codes used by meeting_days ("M,W,F"), indexed by Date.getDay().
export const DAY_CODES = ["Su", "M", "Tu", "W", "Th", "F", "Sa"];
