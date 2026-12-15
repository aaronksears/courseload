import { format, parseISO } from "date-fns";
import { Repeat } from "lucide-react";
import { REPEAT_OPTIONS, WEEKDAYS, occurrenceDates, pyWeekday, MAX_OCCURRENCES } from "../lib/recurrence";

// "Repeats" section of the new-assignment form. value: { freq, weekdays, until }.
export default function RepeatPicker({ value, onChange, dueDate }) {
  const set = (patch) => onChange({ ...value, ...patch });
  const weekly = value.freq === "weekly" || value.freq === "biweekly";
  const days = value.weekdays.length || !dueDate ? value.weekdays : [pyWeekday(parseISO(dueDate))];
  const dates = value.freq !== "none" ? occurrenceDates(dueDate, value.freq, value.until, days) : [];

  const toggleDay = (i) => {
    const next = days.includes(i) ? days.filter((d) => d !== i) : [...days, i];
    set({ weekdays: next.length ? next.sort() : days });
  };

  return (
    <div className="space-y-3 rounded-2xl border border-line bg-wash/40 p-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <span className="label !mb-0 flex items-center gap-1.5">
          <Repeat size={13} /> Repeats
        </span>
        <div className="segmented">
          {REPEAT_OPTIONS.map((o) => (
            <button type="button" key={o.id} aria-pressed={value.freq === o.id} onClick={() => set({ freq: o.id })}>
              {o.label}
            </button>
          ))}
        </div>
      </div>

      {value.freq !== "none" && (
        <>
          <div className="flex flex-wrap items-end gap-4">
            {weekly && (
              <div>
                <span className="label">On</span>
                <div className="flex gap-1.5">
                  {WEEKDAYS.map((d, i) => (
                    <button
                      type="button"
                      key={d}
                      onClick={() => toggleDay(i)}
                      aria-pressed={days.includes(i)}
                      className={`h-9 w-9 rounded-full text-xs font-semibold transition ${
                        days.includes(i)
                          ? "bg-accent text-accent-ink"
                          : "border border-line bg-surface text-ink/65 hover:border-ink/30 hover:text-ink"
                      }`}
                    >
                      {d}
                    </button>
                  ))}
                </div>
              </div>
            )}
            <div className="min-w-[10rem] flex-1">
              <label className="label">Until</label>
              <input type="date" className="input" value={value.until} min={dueDate} onChange={(e) => set({ until: e.target.value })} />
            </div>
          </div>
          <p className="text-xs text-ink/60">
            {!dueDate || !value.until
              ? "Pick a first due date and an end date."
              : `Makes ${dates.length} assignment${dates.length === 1 ? "" : "s"}, the last due ${format(dates[dates.length - 1], "EEE, MMM d")}${
                  dates.length >= MAX_OCCURRENCES ? " (the most at once)" : ""
                }. Put {n} in the title to number them, like "Reading quiz {n}".`}
          </p>
        </>
      )}
    </div>
  );
}
