import { BookOpen, PenLine, FlaskConical, GraduationCap, HelpCircle, ClipboardList, Brain } from "lucide-react";
import { TYPE_COLORS } from "./palette.js";

// Fixed color-coding per assignment type, used across every view so a
// "reading" always looks like a reading no matter which class it belongs to.
// `soft` is the same color at low opacity so it works on light and dark themes.
// `text` is the same color made readable on the current palette.
const look = (type) => ({ color: TYPE_COLORS[type], soft: `${TYPE_COLORS[type]}24`, text: `rgb(var(--type-${type}))` });

export const ASSIGNMENT_TYPES = {
  homework: { label: "Homework", ...look("homework"), icon: PenLine },
  reading: { label: "Reading", ...look("reading"), icon: BookOpen },
  exam: { label: "Exam", ...look("exam"), icon: GraduationCap },
  quiz: { label: "Quiz", ...look("quiz"), icon: ClipboardList },
  project: { label: "Project", ...look("project"), icon: FlaskConical },
  study: { label: "Study", ...look("study"), icon: Brain },
  other: { label: "Other", ...look("other"), icon: HelpCircle },
};

export const STATUS = {
  not_started: { label: "Not started", color: "#9A9384" },
  in_progress: { label: "In progress", color: "#C28A2B" },
  done: { label: "Done", color: "#5F7A3A" },
};

// Earthy class colors: clay, olive, rose, teal, mustard, plum, slate, moss, rust, sand.
export const CLASS_COLOR_PALETTE = [
  "#B5603E", "#6B7F3A", "#C98E82", "#2D6E6A", "#C4952F",
  "#85608F", "#4F7088", "#8A9A5B", "#9C4A2F", "#B39B72",
];

export function typeInfo(type) {
  return ASSIGNMENT_TYPES[type] || ASSIGNMENT_TYPES.other;
}

// App name shown in the header, login screens and browser tab.
export const APP_NAME = "CourseLoad";
