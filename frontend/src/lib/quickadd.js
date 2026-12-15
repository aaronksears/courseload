import { addDays, format, parseISO } from "date-fns";

/* Quick add: turn "Bio lab report Thu 11:59" into an assignment.
 *
 * parseQuickAdd(text, classes, today) returns
 *   { title, classId, due_date, due_time, type, points, found }
 * where `found` says which parts came from the text (for the chips).
 * Everything runs in the browser; nothing leaves the app.
 */

const WEEKDAYS = {
  sun: 0, sunday: 0,
  mon: 1, monday: 1,
  tue: 2, tues: 2, tuesday: 2,
  wed: 3, weds: 3, wednesday: 3,
  thu: 4, thur: 4, thurs: 4, thursday: 4,
  fri: 5, friday: 5,
  sat: 6, saturday: 6,
};
const MONTHS = {
  jan: 0, january: 0, feb: 1, february: 1, mar: 2, march: 2, apr: 3, april: 3, may: 4, jun: 5, june: 5,
  jul: 6, july: 6, aug: 7, august: 7, sep: 8, sept: 8, september: 8, oct: 9, october: 9, nov: 10, november: 10,
  dec: 11, december: 11,
};
// Words that set the type. They stay in the title.
const TYPE_WORDS = {
  exam: "exam", midterm: "exam", final: "exam", finals: "exam", test: "exam",
  quiz: "quiz", quizzes: "quiz",
  reading: "reading", read: "reading", chapter: "reading", ch: "reading", chapters: "reading",
  project: "project", essay: "project", paper: "project", presentation: "project",
  study: "study", review: "study",
};
// Little words that only connect a date or time ("due Thu", "by 5pm").
const FILLER = new Set(["due", "on", "by", "at", "@", "before"]);
// Class meeting days as stored by the class form ("M,W,F") or typed ("MWF", "TTh").
const DAY_CODES = { su: 0, m: 1, tu: 2, t: 2, w: 3, th: 4, r: 4, f: 5, sa: 6, s: 6 };

const clean = (w) => w.toLowerCase().replace(/^[^\w@/:]+|[^\w/:]+$/g, "");
const iso = (d) => format(d, "yyyy-MM-dd");
const pad = (n) => String(n).padStart(2, "0");

function nextWeekday(today, dow, weeksAhead = 0) {
  let diff = (dow - today.getDay() + 7) % 7;
  if (diff === 0) diff = 7; // "Thu" on a Thursday means next Thursday
  return addDays(today, diff + 7 * weeksAhead);
}

// A month/day with no year: this year, or next year if it already passed.
function upcoming(today, month, day) {
  let d = new Date(today.getFullYear(), month, day);
  if (d.getMonth() !== month) return null;
  if (d < today) d = new Date(today.getFullYear() + 1, month, day);
  return d;
}

function meetingDays(klass) {
  const raw = (klass?.meeting_days || "").toLowerCase();
  const parts = raw.includes(",") ? raw.split(",") : raw.match(/su|sa|tu|th|m|t|w|r|f|s/g) || [];
  return [...new Set(parts.map((p) => DAY_CODES[p.trim()]).filter((d) => d !== undefined))];
}

function nextClassDay(today, klass) {
  const days = meetingDays(klass);
  if (!days.length) return null;
  for (let i = 1; i <= 7; i++) {
    const d = addDays(today, i);
    if (days.includes(d.getDay())) return d;
  }
  return null;
}

// Hour/minute with an optional am/pm; without one, 1-7 (and 11:59) are read as pm.
function toTime(h, m, mer) {
  h = Number(h);
  m = Number(m || 0);
  if (h > 23 || m > 59) return null;
  if (mer) {
    if (h > 12 || h === 0) return null;
    if (mer.startsWith("p") && h < 12) h += 12;
    if (mer.startsWith("a") && h === 12) h = 0;
  } else if (h >= 1 && h <= 7) h += 12;
  else if (h === 11 && m === 59) h = 23;
  return `${pad(h)}:${pad(m)}`;
}

// Try to read a date at token i. Returns { date, len } or null.
function readDate(tokens, i, today, ctx) {
  const w = tokens[i];
  const next = tokens[i + 1];
  if (w === "today" || w === "tonight" || w === "tn") return { date: today, len: 1 };
  if (w === "tomorrow" || w === "tmrw" || w === "tmr" || w === "tomorow") return { date: addDays(today, 1), len: 1 };
  if (w in WEEKDAYS) return { date: nextWeekday(today, WEEKDAYS[w]), len: 1 };
  if (w === "next" && next in WEEKDAYS) return { date: nextWeekday(today, WEEKDAYS[next], 1), len: 2 };
  if (w === "next" && (next === "class" || next === "lecture")) return { nextClass: true, len: 2 };
  if (w === "next" && next === "week") return { date: addDays(today, 7), len: 2 };
  if (w === "in" && next) {
    const n = next === "a" || next === "one" ? 1 : Number(next);
    const unit = tokens[i + 2] || "";
    if (n > 0 && n < 400 && /^days?$/.test(unit)) return { date: addDays(today, n), len: 3 };
    if (n > 0 && n < 60 && /^weeks?$/.test(unit)) return { date: addDays(today, 7 * n), len: 3 };
  }
  // 12/18, 12-18, 12/18/26, 12/18/2026
  let m = /^(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2}|\d{4}))?$/.exec(w);
  if (m) {
    const month = Number(m[1]) - 1;
    const day = Number(m[2]);
    if (m[3]) {
      const year = m[3].length === 2 ? 2000 + Number(m[3]) : Number(m[3]);
      const d = new Date(year, month, day);
      return d.getMonth() === month ? { date: d, len: 1 } : null;
    }
    const d = upcoming(today, month, day);
    return d ? { date: d, len: 1 } : null;
  }
  // Dec 18, December 18th
  if (w in MONTHS && next && (m = /^(\d{1,2})(st|nd|rd|th)?$/.exec(next))) {
    const d = upcoming(today, MONTHS[w], Number(m[1]));
    return d ? { date: d, len: 2 } : null;
  }
  // 18 Dec, 18th of December
  if ((m = /^(\d{1,2})(st|nd|rd|th)?$/.exec(w))) {
    const off = next === "of" ? 1 : 0;
    const mon = tokens[i + 1 + off];
    if (mon in MONTHS) {
      const d = upcoming(today, MONTHS[mon], Number(m[1]));
      return d ? { date: d, len: 2 + off } : null;
    }
  }
  void ctx;
  return null;
}

// Try to read a time at token i. Returns { time, len } or null.
function readTime(tokens, i, prev) {
  const w = tokens[i];
  const next = tokens[i + 1] || "";
  if (w === "noon") return { time: "12:00", len: 1 };
  if (w === "midnight" || w === "eod") return { time: "23:59", len: 1 };
  let m = /^(\d{1,2}):(\d{2})(am|pm|a|p)?$/.exec(w);
  if (m) {
    if (!m[3] && /^(am|pm|a\.?m\.?|p\.?m\.?)$/.test(next)) return toTime(m[1], m[2], next[0]) && { time: toTime(m[1], m[2], next[0]), len: 2 };
    const t = toTime(m[1], m[2], m[3]);
    return t ? { time: t, len: 1 } : null;
  }
  m = /^(\d{1,2})(am|pm|a|p)$/.exec(w);
  if (m) {
    const t = toTime(m[1], 0, m[2]);
    return t ? { time: t, len: 1 } : null;
  }
  m = /^(\d{1,2})$/.exec(w);
  if (m && /^(am|pm)$/.test(next)) {
    const t = toTime(m[1], 0, next);
    return t ? { time: t, len: 2 } : null;
  }
  // "at 5" / "by 9" / "@5": a bare hour after one of those words
  if (m && (prev === "at" || prev === "by" || prev === "@")) {
    const t = toTime(m[1], 0, null);
    return t ? { time: t, len: 1 } : null;
  }
  if ((m = /^@(\d{1,2})(?::(\d{2}))?(am|pm|a|p)?$/.exec(w))) {
    const t = toTime(m[1], m[2], m[3]);
    return t ? { time: t, len: 1 } : null;
  }
  return null;
}

// Names a class answers to, strongest first: [alias (lowercase, words joined by spaces), strength].
function classAliases(c) {
  const out = [];
  const add = (a, s) => {
    a = (a || "").toLowerCase().replace(/[^\w\s]/g, " ").replace(/\s+/g, " ").trim();
    if (a) out.push([a, s]);
  };
  (c.nicknames || "").split(",").forEach((n) => add(n, 5));
  add(c.name, 4);
  if (c.class_number) {
    add(c.class_number, 4);
    add(c.class_number.replace(/\s+/g, ""), 4); // "bio100"
  }
  const words = (c.name || "").toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
  if (words.length > 1) {
    add(words.filter((w) => !["of", "and", "the", "to", "in", "for", "a"].includes(w)).map((w) => w[0]).join(""), 2);
  }
  // Department code of a class number, e.g. "bio" from "BIO 100"
  const dept = /^([a-z]+)\s*\d/i.exec(c.class_number || "");
  if (dept) add(dept[1], 3);
  return out;
}

function prefixStrength(span, name) {
  if (span.some((t) => t.length < 3 || t in TYPE_WORDS || t in WEEKDAYS)) return 0;
  const words = (name || "").toLowerCase().split(/[^a-z0-9]+/).filter(Boolean);
  for (let start = 0; start + span.length <= words.length; start++) {
    if (span.every((t, k) => words[start + k].startsWith(t))) {
      if (span.length > 1) return 3;
      return words[start] === span[0] ? 2 : 1;
    }
  }
  return 0;
}

function matchClass(tokens, used, classes) {
  let best = null;
  for (let i = 0; i < tokens.length; i++) {
    if (used[i]) continue;
    for (let len = Math.min(4, tokens.length - i); len >= 1; len--) {
      if (tokens.slice(i, i + len).some((_, k) => used[i + k])) continue;
      const span = tokens.slice(i, i + len).join(" ");
      const hits = [];
      for (const c of classes) {
        let strength = 0;
        for (const [alias, s] of classAliases(c)) {
          if (alias === span) strength = Math.max(strength, s);
        }
        // Words of the class name, whole or started: "chem" for "Organic Chemistry",
        // "english comp" for "English Composition".
        if (!strength) strength = prefixStrength(tokens.slice(i, i + len), c.name);
        if (strength) hits.push({ c, strength });
      }
      if (!hits.length) continue;
      const top = Math.max(...hits.map((h) => h.strength));
      const winners = hits.filter((h) => h.strength === top);
      if (winners.length !== 1) continue; // ambiguous: let the user pick
      const cand = { classId: winners[0].c.id, i, len, score: top * 10 + len };
      if (!best || cand.score > best.score) best = cand;
    }
  }
  return best;
}

export function parseQuickAdd(text, classes, todayDate = new Date()) {
  const today = new Date(todayDate.getFullYear(), todayDate.getMonth(), todayDate.getDate());
  const raw = text.trim().split(/\s+/).filter(Boolean);
  const tokens = raw.map(clean);
  const used = raw.map(() => false);
  const found = {};
  let date = null;
  let nextClass = false;
  let time = null;
  let points = "";

  for (let i = 0; i < tokens.length; i++) {
    if (used[i]) continue;
    if (!date && !nextClass) {
      const d = readDate(tokens, i, today);
      if (d) {
        if (d.nextClass) nextClass = true;
        else date = d.date;
        for (let k = 0; k < d.len; k++) used[i + k] = true;
        if (i > 0 && FILLER.has(tokens[i - 1])) used[i - 1] = true;
        continue;
      }
    }
    if (!time) {
      const t = readTime(tokens, i, tokens[i - 1]);
      if (t) {
        time = t.time;
        for (let k = 0; k < t.len; k++) used[i + k] = true;
        if (i > 0 && FILLER.has(tokens[i - 1])) used[i - 1] = true;
        continue;
      }
    }
    if (!points) {
      let m = /^(\d+(?:\.\d+)?)(pts?|points?)$/.exec(tokens[i]);
      if (m) {
        points = m[1];
        used[i] = true;
        continue;
      }
      m = /^\d+(?:\.\d+)?$/.exec(tokens[i]);
      if (m && /^(pts?|points?)$/.test(tokens[i + 1] || "")) {
        points = tokens[i];
        used[i] = used[i + 1] = true;
        continue;
      }
    }
  }

  const cm = matchClass(tokens, used, classes);
  let classId = null;
  if (cm) {
    classId = cm.classId;
    for (let k = 0; k < cm.len; k++) used[cm.i + k] = true;
    found.class = true;
  }
  if (nextClass) {
    const klass = classes.find((c) => c.id === classId);
    const d = klass && nextClassDay(today, klass);
    if (d) date = d;
    else {
      // No schedule to go on: leave "next class" in the title so nothing is lost.
      tokens.forEach((t, i) => {
        if (used[i] && (t === "next" || t === "class" || t === "lecture") && !(cm && i >= cm.i && i < cm.i + cm.len)) used[i] = false;
      });
    }
  }

  let type = "homework";
  for (const t of tokens) {
    if (t in TYPE_WORDS) {
      type = TYPE_WORDS[t];
      found.type = true;
      break;
    }
  }

  // The title is whatever is left, without dangling connector words.
  let words = raw.filter((_, i) => !used[i]);
  const dangling = (w) => FILLER.has(clean(w)) || ["for", "in", "-", "–"].includes(clean(w) || w);
  while (words.length && dangling(words[words.length - 1])) words.pop();
  while (words.length && dangling(words[0])) words.shift();
  words = words.filter((w) => clean(w) !== "-" && w !== "-");
  let title = words.join(" ").replace(/\s+([,.;:!?])/g, "$1").trim();
  if (title) title = title[0].toUpperCase() + title.slice(1);

  if (date) found.date = true;
  if (time) found.time = true;
  if (points) found.points = true;

  return {
    title,
    classId,
    due_date: date ? iso(date) : "",
    due_time: time || "23:59", // nothing typed: due at 11:59 pm
    type,
    points,
    found,
  };
}

export const prettyDate = (isoDate) => (isoDate ? format(parseISO(isoDate), "EEE MMM d") : "");
