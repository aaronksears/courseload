// A class's lecture schedule: every meeting between the term's first and last
// day of class, skipping days off. Plain functions so `npm test` can check them.

const CODES = { su: 0, m: 1, tu: 2, t: 2, w: 3, th: 4, r: 4, f: 5, sa: 6, s: 6 };

// "M,W,F" (the class form) or typed "MWF" / "TTh" -> [1, 3, 5]
export function meetingWeekdays(meetingDays) {
  const raw = (meetingDays || "").toLowerCase();
  const parts = raw.includes(",") ? raw.split(",") : raw.match(/su|sa|tu|th|m|t|w|r|f|s/g) || [];
  return [...new Set(parts.map((p) => CODES[p.trim()]).filter((d) => d !== undefined))].sort();
}

const parse = (iso) => {
  const [y, m, d] = iso.split("-").map(Number);
  return new Date(y, m - 1, d);
};
const iso = (d) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;

export function dayOffOn(term, date) {
  return (term?.days_off || []).find((d) => date >= d.start && date <= (d.end || d.start)) || null;
}

// [{ date: "2027-01-06", number: 1 }] for each class meeting in the term.
export function lectureDates(klass, term) {
  if (!term?.start_date || !term?.end_date) return [];
  const days = meetingWeekdays(klass?.meeting_days);
  if (!days.length) return [];
  const out = [];
  const end = parse(term.end_date);
  for (let d = parse(term.start_date); d <= end; d.setDate(d.getDate() + 1)) {
    if (!days.includes(d.getDay())) continue;
    const date = iso(d);
    if (dayOffOn(term, date)) continue;
    out.push({ date, number: out.length + 1 });
  }
  return out;
}

// Joins the schedule with the class's recordings and lecture notes (by date). Recordings and
// written notes on a day that isn't a scheduled meeting (a review session, a makeup) are listed too.
// state: "recorded" | "missed" | "today" | "upcoming" | "extra"
export function lectureSchedule(klass, term, recordings, todayIso, notes = [], drawings = []) {
  const drawnOn = new Map(drawings.filter((d) => d.kind === "lecture" && !d.blank).map((d) => [d.date, d]));
  const noteOn = new Map(notes.filter((n) => n.kind === "lecture").map((n) => [n.date, n]));
  const byDate = new Map();
  for (const r of recordings || []) {
    if (!byDate.has(r.date)) byDate.set(r.date, []);
    byDate.get(r.date).push(r);
  }
  const rows = lectureDates(klass, term).map((l) => {
    const recs = byDate.get(l.date) || [];
    byDate.delete(l.date);
    const state = recs.length ? "recorded" : l.date === todayIso ? "today" : l.date < todayIso ? "missed" : "upcoming";
    return { ...l, recordings: recs, state };
  });
  for (const [date, recs] of byDate) rows.push({ date, number: null, recordings: recs, state: "extra" });
  const listed = new Set(rows.map((r) => r.date));
  for (const [date, n] of noteOn) if (n.written && !listed.has(date)) { rows.push({ date, number: null, recordings: [], state: "extra" }); listed.add(date); }
  for (const date of drawnOn.keys()) if (!listed.has(date)) rows.push({ date, number: null, recordings: [], state: "extra" });
  for (const r of rows) { r.note = noteOn.get(r.date) || null; r.drawn = drawnOn.get(r.date) || null; }
  return rows.sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
}

// Default title for a new recording. The class is shown next to titles
// everywhere, so it isn't repeated: "Lecture 15", "Review session", "Recording".
export function recordingTitle(klass, term, date, kind = "lecture") {
  if (kind === "review") return "Review session";
  if (kind !== "lecture") return "Recording";
  const n = klass && date ? lectureDates(klass, term).find((l) => l.date === date)?.number : null;
  return n ? `Lecture ${n}` : "Lecture";
}
