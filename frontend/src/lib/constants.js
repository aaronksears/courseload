import { BookOpen, PenLine, FlaskConical, GraduationCap, HelpCircle, ClipboardList, Brain } from "lucide-react";

// Fixed color-coding per assignment type, used across every view so a
// "reading" always looks like a reading no matter which class it belongs to.
// `soft` is the same color at low opacity so it works on light and dark themes.
const soft = (hex) => `${hex}24`;

export const ASSIGNMENT_TYPES = {
  homework: { label: "Homework", color: "#6B7F3A", soft: soft("#6B7F3A"), icon: PenLine },
  reading: { label: "Reading", color: "#4F7088", soft: soft("#4F7088"), icon: BookOpen },
  exam: { label: "Exam", color: "#B04A3C", soft: soft("#B04A3C"), icon: GraduationCap },
  quiz: { label: "Quiz", color: "#B47F1C", soft: soft("#B47F1C"), icon: ClipboardList },
  project: { label: "Project", color: "#85608F", soft: soft("#85608F"), icon: FlaskConical },
  study: { label: "Study", color: "#2D6E6A", soft: soft("#2D6E6A"), icon: Brain },
  other: { label: "Other", color: "#7A746A", soft: soft("#7A746A"), icon: HelpCircle },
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
