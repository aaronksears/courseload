import { useState } from "react";
import { Link } from "react-router-dom";
import { format, parseISO } from "date-fns";
import { CalendarClock, RefreshCw, CalendarPlus } from "lucide-react";
import { useData } from "../context/DataContext";
import { useAppearance } from "../lib/theme";
import { countdown, planNeedsRespread, sessionsOf, takeDay, todayISO, TONE_STYLE } from "../lib/studyplan";
import StatusButton from "./StatusButton";
import StudyPlanModal from "./StudyPlanModal";

// On an exam or quiz page: its countdown, take-it day vs. window, and the study plan.
export default function StudyPlanCard({ exam }) {
  const { allAssignments, changeAssignment, respreadStudyPlan } = useData();
  const { prefs } = useAppearance();
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const sessions = sessionsOf(exam, allAssignments);
  const done = sessions.filter((s) => s.status === "done").length;
  const c = countdown(exam);
  const take = takeDay(exam);
  const today = todayISO();
  const needsRespread = planNeedsRespread(exam, sessions, today);
  const missed = sessions.filter((s) => s.status !== "done" && s.due_date < today).length;

  const respread = async () => {
    setBusy(true);
    try {
      await respreadStudyPlan(exam.id, { skip_weekdays: prefs.showSunday ? [] : [6], today });
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="card p-6">
      <div className="mb-4 flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="font-display text-xl text-ink">Study plan</h2>
          <p className="mt-1 text-sm text-quiet">
            Taking it {format(parseISO(take), "EEE MMM d")}
            {take !== exam.due_date && <> · window closes {format(parseISO(exam.due_date), "EEE MMM d")}</>}
            {exam.window_start && <> · opens {format(parseISO(exam.window_start), "EEE MMM d")}</>}
          </p>
        </div>
        {c && (
          <span className="inline-flex h-7 items-center gap-1.5 rounded-full px-3 text-xs font-semibold" style={TONE_STYLE[c.tone]}>
            <CalendarClock size={13} /> {c.label}
          </span>
        )}
      </div>

      {sessions.length === 0 ? (
        <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-dashed border-line p-4">
          <p className="text-sm text-quiet">Spread review sessions over your lightest days before the test.</p>
          <button onClick={() => setOpen(true)} className="btn-primary"><CalendarPlus size={15} /> Make a study plan</button>
        </div>
      ) : (
        <>
          {needsRespread && (
            <div className="mb-3 flex flex-wrap items-center justify-between gap-2 rounded-xl px-3.5 py-2.5 text-sm" style={TONE_STYLE.warn}>
              <span>
                {missed > 0
                  ? `${missed} missed ${missed === 1 ? "session" : "sessions"}.`
                  : "The test day moved, so some sessions are no longer before it."}
              </span>
              <button onClick={respread} disabled={busy} className="inline-flex items-center gap-1.5 font-semibold underline-offset-2 hover:underline">
                <RefreshCw size={13} className={busy ? "animate-spin" : ""} /> {missed > 0 ? "Reschedule missed sessions" : "Re-spread sessions"}
              </button>
            </div>
          )}
          <p className="mb-2 text-xs font-semibold text-quiet">{done} of {sessions.length} sessions done</p>
          <ul className="space-y-1.5">
            {sessions.map((s) => (
              <li key={s.id} className="flex items-center gap-3 rounded-xl px-1 py-1">
                <StatusButton status={s.status} onChange={(st) => changeAssignment(s.id, { status: st })} size={18} />
                <span className={`w-24 flex-shrink-0 text-sm font-semibold tabular-nums ${s.status !== "done" && s.due_date < today ? "text-danger" : "text-ink"}`}>
                  {format(parseISO(s.scheduled_date || s.due_date), "EEE MMM d")}
                </span>
                <Link to={`/assignments/${s.id}`} className={`min-w-0 flex-1 truncate text-sm hover:underline ${s.status === "done" ? "text-quiet line-through" : "text-ink/80"}`}>
                  {s.title.replace(`${exam.title} · `, "")}
                </Link>
                {s.estimated_minutes && <span className="text-xs tabular-nums text-quiet">{s.estimated_minutes} min</span>}
              </li>
            ))}
          </ul>
          <div className="mt-4 flex flex-wrap gap-2">
            <button onClick={() => setOpen(true)} className="btn-ghost"><CalendarPlus size={15} /> Redo plan</button>
            {!needsRespread && (
              <button onClick={respread} disabled={busy} className="btn-ghost"><RefreshCw size={15} /> Re-spread</button>
            )}
          </div>
        </>
      )}
      <StudyPlanModal open={open} onClose={() => setOpen(false)} exam={exam} hasPlan={sessions.length > 0} />
    </div>
  );
}
