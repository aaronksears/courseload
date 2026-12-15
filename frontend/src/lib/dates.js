import {
  format,
  parseISO,
  startOfWeek,
  endOfWeek,
  addDays,
  addWeeks,
  isSameDay,
  isWithinInterval,
  startOfMonth,
  endOfMonth,
  startOfDay,
} from "date-fns";

export function toISODate(date) {
  return format(date, "yyyy-MM-dd");
}

export function parseDate(iso) {
  if (!iso) return null;
  return parseISO(iso);
}

export function formatPretty(iso) {
  if (!iso) return "";
  return format(parseISO(iso), "EEE, MMM d");
}

export function formatTime(hhmm) {
  if (!hhmm) return "";
  const [h, m] = hhmm.split(":").map(Number);
  if (Number.isNaN(h)) return hhmm;
  const d = new Date();
  d.setHours(h, m || 0);
  return format(d, "h:mm a");
}

export {
  startOfWeek,
  endOfWeek,
  addDays,
  addWeeks,
  isSameDay,
  isWithinInterval,
  startOfMonth,
  endOfMonth,
  startOfDay,
};
