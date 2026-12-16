import { useState } from "react";
import { format, isToday, parseISO } from "date-fns";
import { ChevronLeft, ChevronRight, RotateCcw, Check } from "lucide-react";
import Sheet from "./Sheet";
import { useData } from "../context/DataContext";
import { useAppearance } from "../lib/theme";
import { addDays, addWeeks, startOfWeek, toISODate, formatPretty } from "../lib/dates";

export const plannedDate = (a) => a.scheduled_date || a.preferred_date || a.due_date;

// The touch stand-in for dragging a card to another day in the weekly planner:
// pick a day of the week (flip weeks with the arrows), send it back to its due
// date, or pick any date.
export default function MoveSheet({ assignment, onClose }) {
  const { assignments, updateAssignment } = useData();
  const { prefs } = useAppearance();
  const current = assignment ? plannedDate(assignment) : null;
  const [cursor, setCursor] = useState(() => (current ? parseISO(current) : new Date()));

  const weekStart = startOfWeek(cursor);
  const days = Array.from({ length: 7 }, (_, i) => addDays(weekStart, i)).slice(prefs.showSunday ? 0 : 1);
  const count = (iso) => assignments.filter((a) => plannedDate(a) === iso).length;

  const move = (iso) => {
    if (iso && iso !== current) updateAssignment(assignment.id, { scheduled_date: iso });
    onClose();
  };

  return (
    <Sheet open={!!assignment} onClose={onClose} title={assignment ? `Move ${assignment.title}` : ""}>
      {assignment && (
        <div className="space-y-4">
          <div className="flex items-center justify-between">
            <button type="button" onClick={() => setCursor((c) => addWeeks(c, -1))} aria-label="Previous week" className="inline-flex h-11 w-11 items-center justify-center rounded-full border border-line active:bg-wash">
              <ChevronLeft size={20} />
            </button>
            <span className="text-sm font-semibold text-ink">
              {format(days[0], "MMM d")} to {format(days[days.length - 1], "MMM d")}
            </span>
            <button type="button" onClick={() => setCursor((c) => addWeeks(c, 1))} aria-label="Next week" className="inline-flex h-11 w-11 items-center justify-center rounded-full border border-line active:bg-wash">
              <ChevronRight size={20} />
            </button>
          </div>

          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
            {days.map((d) => {
              const iso = toISODate(d);
              const on = iso === current;
              const n = count(iso);
              return (
                <button
                  key={iso}
                  type="button"
                  onClick={() => move(iso)}
                  className={`flex h-[4.5rem] flex-col items-start justify-center rounded-2xl border px-4 text-left transition active:scale-[0.98] ${
                    on ? "border-accent bg-accent text-accent-ink" : "border-line bg-surface text-ink active:bg-wash"
                  }`}
                >
                  <span className={`text-[11px] font-semibold uppercase tracking-[0.1em] ${on ? "opacity-80" : "text-ink/55"}`}>
                    {isToday(d) ? "Today" : format(d, "EEEE")}
                  </span>
                  <span className="flex w-full items-center justify-between">
                    <span className="font-display text-lg leading-tight">{format(d, "MMM d")}</span>
                    {on ? <Check size={16} /> : n > 0 && <span className="text-xs font-semibold tabular-nums text-ink/50">{n}</span>}
                  </span>
                </button>
              );
            })}
          </div>

          <div className="space-y-2 border-t border-line pt-4">
            {current !== assignment.due_date && (
              <button type="button" onClick={() => move(assignment.due_date)} className="btn-ghost h-12 w-full justify-start">
                <RotateCcw size={16} /> Back to its due date, {formatPretty(assignment.due_date)}
              </button>
            )}
            <label className="flex h-12 items-center justify-between gap-3 rounded-full border border-line bg-surface px-5 text-sm font-semibold text-ink/80">
              Another date
              <input
                type="date"
                className="bg-transparent text-right text-ink outline-none"
                value={current || ""}
                onChange={(e) => e.target.value && move(e.target.value)}
              />
            </label>
          </div>
        </div>
      )}
    </Sheet>
  );
}
