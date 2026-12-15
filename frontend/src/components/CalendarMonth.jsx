import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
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

export default function CalendarMonth({ assignments, classesById, dateField = "due_date" }) {
  const [cursor, setCursor] = useState(new Date());
  const navigate = useNavigate();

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
    <div className="card p-5">
      <div className="mb-4 flex items-center justify-between">
        <h3 className="font-display text-base font-bold text-ink">{format(cursor, "MMMM yyyy")}</h3>
        <div className="flex gap-1">
          <button onClick={() => setCursor((c) => addMonths(c, -1))} className="rounded-lg p-1.5 text-ink/50 hover:bg-purple-50">
            <ChevronLeft size={18} />
          </button>
          <button onClick={() => setCursor(new Date())} className="rounded-lg px-2 text-xs font-semibold text-ink/50 hover:bg-purple-50">
            Today
          </button>
          <button onClick={() => setCursor((c) => addMonths(c, 1))} className="rounded-lg p-1.5 text-ink/50 hover:bg-purple-50">
            <ChevronRight size={18} />
          </button>
        </div>
      </div>

      <div className="grid grid-cols-7 gap-1 text-center text-[11px] font-bold uppercase text-ink/35">
        {["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"].map((d) => (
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
                inMonth ? "border-purple-100 bg-white" : "border-transparent bg-purple-50/40"
              } ${isToday(day) ? "ring-2 ring-violet-400" : ""}`}
            >
              <p className={`mb-1 text-[11px] font-bold ${inMonth ? "text-ink/60" : "text-ink/25"}`}>{format(day, "d")}</p>
              <div className="space-y-1">
                {items.slice(0, 3).map((a) => {
                  const t = typeInfo(a.type);
                  const klass = classesById[a.class_id];
                  return (
                    <button
                      key={a.id}
                      onClick={() => navigate(`/assignments/${a.id}`)}
                      title={a.title}
                      className={`block w-full truncate rounded-md px-1.5 py-0.5 text-left text-[10px] font-semibold text-white ${
                        a.status === "done" ? "opacity-40 line-through" : ""
                      }`}
                      style={{ backgroundColor: klass?.color || t.color }}
                    >
                      {a.title}
                    </button>
                  );
                })}
                {items.length > 3 && (
                  <p className="px-1 text-[10px] font-semibold text-ink/35">+{items.length - 3} more</p>
                )}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
}
