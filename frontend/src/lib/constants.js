import { BookOpen, PenLine, FlaskConical, GraduationCap, HelpCircle, ClipboardList } from "lucide-react";

// Fixed color-coding per assignment type, used across every view so a
// "reading" always looks like a reading no matter which class it belongs to.
export const ASSIGNMENT_TYPES = {
  homework: { label: "Homework", color: "#22c55e", soft: "#ecfdf3", icon: PenLine },
  reading: { label: "Reading", color: "#3b82f6", soft: "#eff6ff", icon: BookOpen },
  exam: { label: "Exam", color: "#ef4444", soft: "#fef2f2", icon: GraduationCap },
  quiz: { label: "Quiz", color: "#f59e0b", soft: "#fffbeb", icon: ClipboardList },
  project: { label: "Project", color: "#a855f7", soft: "#faf5ff", icon: FlaskConical },
  other: { label: "Other", color: "#64748b", soft: "#f8fafc", icon: HelpCircle },
};

export const STATUS = {
  not_started: { label: "Not started", color: "#94a3b8" },
  in_progress: { label: "In progress", color: "#f59e0b" },
  done: { label: "Done", color: "#22c55e" },
};

export const CLASS_COLOR_PALETTE = [
  "#6366f1", "#ec4899", "#14b8a6", "#f97316", "#8b5cf6",
  "#0ea5e9", "#f43f5e", "#84cc16", "#eab308", "#06b6d4",
];

export function typeInfo(type) {
  return ASSIGNMENT_TYPES[type] || ASSIGNMENT_TYPES.other;
}
