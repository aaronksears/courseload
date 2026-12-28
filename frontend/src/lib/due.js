// How due dates read. Tested in tests/due.test.mjs.
import { differenceInCalendarDays, format, parseISO } from "date-fns";

const NEAR = { "-1": "yesterday", 0: "today", 1: "tomorrow" };
const todayISO = () => format(new Date(), "yyyy-MM-dd");

// "Today", "Tomorrow" or "Yesterday", otherwise "Wed, Dec 30". `inside` a sentence: "today".
export function dayName(iso, { today = todayISO(), inside = false } = {}) {
  if (!iso) return "";
  const near = NEAR[differenceInCalendarDays(parseISO(iso), parseISO(today))];
  if (!near) return format(parseISO(iso), "EEE, MMM d");
  return inside ? near : near[0].toUpperCase() + near.slice(1);
}

export const isOverdue = (a, today = todayISO()) => a.status !== "done" && a.due_date < today;

// Your own day for it, when that isn't simply the due date.
export const plannedDay = (a, field) => (field === "preferred_date" && a.preferred_date && a.preferred_date !== a.due_date ? a.preferred_date : null);
