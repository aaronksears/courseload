// Where you are in a term: week numbers, the next day off, finals. Plain
// functions on ISO dates ("2027-01-06") so `npm test` can check them.
import { dayOffOn } from "./lectures.js";

const SEASON_ORDER = { winter: 0, spring: 1, summer: 2, fall: 3 };
// Newest semester first: "Fall 2027", "Summer 2027", ... ; anything unparseable goes last.
export function termSortKey(term) {
  const m = /(winter|spring|summer|fall)\D*(\d{4})/i.exec(term || "");
  return m ? Number(m[2]) * 10 + SEASON_ORDER[m[1].toLowerCase()] : -1;
}

const ms = (iso) => Date.UTC(+iso.slice(0, 4), +iso.slice(5, 7) - 1, +iso.slice(8, 10));
export const daysBetween = (a, b) => Math.round((ms(b) - ms(a)) / 864e5);
const addDaysIso = (iso, n) => new Date(ms(iso) + n * 864e5).toISOString().slice(0, 10);
const weekday = (iso) => new Date(ms(iso)).getUTCDay();

export const hasDates = (t) => Boolean(t?.start_date && t?.end_date);
// The last day anything happens in the term: finals if set, else the last day of class.
export const termLastDay = (t) => (t?.finals_end && t.finals_end > (t.end_date || "") ? t.finals_end : t?.end_date || null);

// Which term the dashboard shows. The semester picker wins when it names one;
// otherwise the term in session, then the next to start, then the latest to end,
// then the newest by name. Terms whose classes are all archived are skipped.
export function pickTerm(terms, today, semesterFilter = "current") {
  const list = terms || [];
  if (semesterFilter.startsWith("term:")) {
    const name = semesterFilter.slice(5);
    return list.find((t) => t.name === name) || null;
  }
  const live = list.filter((t) => !t.archived);
  const dated = live.filter(hasDates);
  const now = dated.filter((t) => t.start_date <= today && today <= termLastDay(t));
  if (now.length) return now.sort((a, b) => b.start_date.localeCompare(a.start_date))[0];
  const next = dated.filter((t) => t.start_date > today);
  if (next.length) return next.sort((a, b) => a.start_date.localeCompare(b.start_date))[0];
  const undated = live.filter((t) => !hasDates(t) && t.classes > 0);
  if (undated.length) return undated.sort((a, b) => termSortKey(b.name) - termSortKey(a.name))[0];
  if (dated.length) return dated.sort((a, b) => termLastDay(b).localeCompare(termLastDay(a)))[0];
  return live[0] || null;
}

// The next day off on or after `today` (inside the term), with how far away it is.
export function nextDayOff(term, today) {
  const d = (term?.days_off || [])
    .filter((x) => (x.end || x.start) >= today)
    .sort((a, b) => a.start.localeCompare(b.start))[0];
  if (!d) return null;
  return { ...d, end: d.end || d.start, in: Math.max(0, daysBetween(today, d.start)) };
}

// Weeks count calendar weeks (Sunday to Saturday), so a term that starts on a
// Wednesday is in week 2 the following Sunday.
function weekOf(term, iso) {
  const anchor = addDaysIso(term.start_date, -weekday(term.start_date));
  return Math.floor(daysBetween(anchor, iso) / 7) + 1;
}

export function termStatus(term, today) {
  if (!hasDates(term)) return { phase: "nodates" };
  const last = termLastDay(term);
  const span = Math.max(1, daysBetween(term.start_date, last) + 1);
  const frac = (iso) => Math.min(1, Math.max(0, daysBetween(term.start_date, iso) / span));
  const out = {
    weeks: weekOf(term, term.end_date),
    startsIn: daysBetween(today, term.start_date),
    classesEndIn: daysBetween(today, term.end_date),
    finalsIn: term.finals_start ? daysBetween(today, term.finals_start) : null,
    endsIn: daysBetween(today, last),
    nextOff: nextDayOff(term, today),
    // Fractions along the bar from the first day to the last.
    progress: today < term.start_date ? 0 : today > last ? 1 : (daysBetween(term.start_date, today) + 0.5) / span,
    segments: [
      ...(term.days_off || [])
        .filter((d) => d.start <= last && (d.end || d.start) >= term.start_date)
        .map((d) => ({ kind: "off", label: d.label, from: frac(d.start), to: frac(addDaysIso(d.end || d.start, 1)) })),
      ...(term.finals_start ? [{ kind: "finals", label: "Finals", from: frac(term.finals_start), to: 1 }] : []),
    ],
  };
  if (today < term.start_date) return { ...out, phase: "before" };
  if (today > last) return { ...out, phase: "after" };
  if (term.finals_start && today >= term.finals_start && today <= term.finals_end) return { ...out, phase: "finals" };
  if (today > term.end_date) return { ...out, phase: "between" }; // reading days before finals
  const off = dayOffOn(term, today);
  return { ...out, phase: off ? "dayoff" : "class", todayOff: off, week: weekOf(term, today) };
}

// "today", "tomorrow", "in 5 days", "in 3 weeks"
export function inDays(n) {
  if (n === 0) return "today";
  if (n === 1) return "tomorrow";
  if (n < 0) return n === -1 ? "yesterday" : `${-n} days ago`;
  if (n < 21) return `in ${n} days`;
  return `in ${Math.round(n / 7)} weeks`;
}
