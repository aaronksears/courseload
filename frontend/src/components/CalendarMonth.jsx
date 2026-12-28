import { useMemo, useState } from "react";
import { useQuickView } from "./QuickView";
import { ChevronLeft, ChevronRight } from "lucide-react";
import {
  startOfMonth,
  endOfMonth,
  startOfWeek,
  endOfWeek,
  addDays,
  isSameDay,
  toISODate,
} from "../lib/dates";
import { format, isSameMonth, addMonths, isToday } from "date-fns";
import { typeInfo } from "../lib/constants";
import { textOn } from "../lib/palette";

export default function CalendarMonth({ assignments, classesById, dateField = "due_date" }) {
  const [cursor, setCursor] = useState(new Date());
  const quickView = useQuickView();

  const days = useMemo(() => {
    const start = startOfWeek(startOfMonth(cursor));
    const end = endOfWeek(endOfMonth(cursor));
    const arr = [];
    let d = start;
    while (d <= end) {
      arr.push(d);
      d = addDays(d, 1);
    }
    return arr;
  }, [cursor]);

  const byDate = useMemo(() => {
    const map = {};
    for (const a of assignments) {
      const val = a[dateField] || a.due_date;
      if (!val) continue;
      (map[val] ||= []).push(a);
    }
    return map;
  }, [assignments, dateField]);

  return (
    <div className="card p-5 sm:p-6">
      <div className="mb-4 flex items-center justify-between">
        <h3 className="font-display text-xl text-ink">{format(cursor, "MMMM yyyy")}</h3>
        <div className="flex items-center gap-1">
          <button onClick={() => setCursor((c) => addMonths(c, -1))} aria-label="Previous month" className="icon-btn">
            <ChevronLeft size={18} />
          </button>
          <button onClick={() => setCursor(new Date())} className="rounded-full px-3 py-1.5 text-xs font-semibold text-accent transition hover:bg-wash">
            Today
          </button>
          <button onClick={() => setCursor((c) => addMonths(c, 1))} aria-label="Next month" className="icon-btn">
            <ChevronRight size={18} />
          </button>
        </div>
      </div>

      <div className="grid grid-cols-7 gap-1 text-center text-[11px] font-semibold uppercase tracking-[0.1em] text-quiet">
        {["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].map((d) => (
          <div key={d} className="py-1">
            {d}
          </div>
        ))}
      </div>

      <div className="grid grid-cols-7 gap-1">
        {days.map((day) => {
          const iso = toISODate(day);
          const items = byDate[iso] || [];
          const inMonth = isSameMonth(day, cursor);
          return (
            <div
              key={iso}
              className={`min-h-[86px] rounded-xl border p-1.5 text-left transition ${
                inMonth ? "border-line bg-surface" : "border-transparent bg-wash/50"
              }`}
            >
              <p
                className={`mb-1 inline-flex h-6 min-w-6 items-center justify-center rounded-full px-1.5 text-[11px] font-semibold tabular-nums ${
                  isToday(day) ? "bg-accent text-accent-ink" : inMonth ? "text-quiet" : "text-ink/40"
                }`}
              >
                {format(day, "d")}
              </p>
              <div className="space-y-1">
                {items.slice(0, 3).map((a) => {
                  const t = typeInfo(a.type);
                  const klass = classesById[a.class_id];
                  return (
                    <button
                      key={a.id}
                      onClick={(e) => quickView.open(a.id, e.currentTarget)}
                      title={a.title}
                      className={`block w-full truncate rounded-md px-1.5 py-0.5 text-left text-[11px] font-semibold ${
                        a.status === "done" ? "text-quiet line-through" : ""
                      }`}
                      style={a.status === "done" ? { backgroundColor: "rgb(var(--wash))" } : { backgroundColor: klass?.color || t.color, color: textOn(klass?.color || t.color) }}
                    >
                      {a.title}
                    </button>
                  );
                })}
                {items.length > 3 && (
                  <p className="px-1 text-[11px] font-semibold text-quiet">+{items.length - 3} more</p>
                )}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
