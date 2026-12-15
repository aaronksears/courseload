import { ASSIGNMENT_TYPES } from "./constants";

const TYPE_ORDER = Object.keys(ASSIGNMENT_TYPES); // homework, reading, exam, quiz, project, other
const STATUS_ORDER = { not_started: 0, in_progress: 1, done: 2 };

export const SORT_OPTIONS = [
  { key: "due_date", label: "Due date" },
  { key: "type", label: "Type" },
  { key: "title", label: "Name (A–Z)" },
  { key: "status", label: "Status" },
  { key: "points", label: "Points" },
];

function pointsValue(a) {
  const n = parseFloat(a.points);
  return Number.isNaN(n) ? 0 : n;
}

function compare(a, b, key) {
  switch (key) {
    case "type":
      return (
        TYPE_ORDER.indexOf(a.type) - TYPE_ORDER.indexOf(b.type) ||
        a.due_date.localeCompare(b.due_date)
      );
    case "title":
      return a.title.localeCompare(b.title);
    case "status":
      return (
        (STATUS_ORDER[a.status] ?? 0) - (STATUS_ORDER[b.status] ?? 0) ||
        a.due_date.localeCompare(b.due_date)
      );
    case "points":
      return pointsValue(a) - pointsValue(b) || a.due_date.localeCompare(b.due_date);
    case "due_date":
    default:
      return a.due_date.localeCompare(b.due_date) || (a.due_time || "").localeCompare(b.due_time || "");
  }
}

export function sortAssignments(list, key, dir = "asc") {
  const sorted = [...list].sort((a, b) => compare(a, b, key));
  return dir === "desc" ? sorted.reverse() : sorted;
}
