import { Hourglass } from "lucide-react";
import { countdown, TONE_STYLE } from "../lib/studyplan";

// "Exam in 4 days" for exams and quizzes; amber at 3 days, red on the last day.
export default function CountdownBadge({ assignment, compact = false }) {
  const c = countdown(assignment);
  if (!c) return null;
  return (
    <span
      className={`inline-flex flex-shrink-0 items-center gap-1 rounded-full font-semibold ${compact ? "h-5 px-1.5 text-[10px]" : "h-6 px-2 text-[11px]"}`}
      style={TONE_STYLE[c.tone]}
      title={c.closes ? `${c.label}; window closes ${c.closes}` : c.label}
    >
      <Hourglass size={compact ? 10 : 11} /> {compact ? c.short : c.label}
    </span>
  );
}
