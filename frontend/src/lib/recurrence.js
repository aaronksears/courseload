import { addDays, addMonths, differenceInCalendarDays, getDaysInMonth, parseISO } from "date-fns";

// Mirrors backend/app/recurrence.py so the form can preview a series before saving.
// Weekdays are 0 = Monday ... 6 = Sunday, like Python.
export const MAX_OCCURRENCES = 150;
export const REPEAT_OPTIONS = [
  { id: "none", label: "Once" },
  { id: "daily", label: "Daily" },
  { id: "weekly", label: "Weekly" },
  { id: "biweekly", label: "Every 2 weeks" },
  { id: "monthly", label: "Monthly" },
];
export const WEEKDAYS = ["M", "Tu", "W", "Th", "F", "Sa", "Su"];

export const pyWeekday = (date) => (date.getDay() + 6) % 7;

export function occurrenceDates(startIso, freq, untilIso, weekdays = []) {
  if (!startIso || !untilIso) return [];
  const start = parseISO(startIso);
  const until = parseISO(untilIso);
  if (until < start) return [start];
  const out = [];
  if (freq === "daily") {
    for (let d = start; d <= until && out.length < MAX_OCCURRENCES; d = addDays(d, 1)) out.push(d);
  } else if (freq === "monthly") {
    for (let i = 0; out.length < MAX_OCCURRENCES; i++) {
      const m = addMonths(new Date(start.getFullYear(), start.getMonth(), 1), i);
      const d = new Date(m.getFullYear(), m.getMonth(), Math.min(start.getDate(), getDaysInMonth(m)));
      if (d > until) break;
      out.push(d);
    }
  } else {
    const days = new Set(weekdays.length ? weekdays : [pyWeekday(start)]);
    const step = freq === "biweekly" ? 2 : 1;
    const week0 = addDays(start, -pyWeekday(start));
    for (let d = start; d <= until && out.length < MAX_OCCURRENCES; d = addDays(d, 1)) {
      const weekIndex = Math.floor(differenceInCalendarDays(d, week0) / 7);
      if (days.has(pyWeekday(d)) && weekIndex % step === 0) out.push(d);
    }
  }
  return out.length ? out : [start];
}
