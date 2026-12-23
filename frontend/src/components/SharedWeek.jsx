import { format, isToday, parseISO } from "date-fns";
import { formatRange, toMinutes } from "../lib/blocks";
import { firstName, splitEvents } from "../lib/schedule";
import { useSchedules } from "../lib/useSchedule";
import DayEvents from "./DayEvents";
import WorkList from "./WorkList";

const range = (a, b) => formatRange(toMinutes(a), toMinutes(b) - toMinutes(a));

function PersonDay({ day }) {
  if (!day.meetings.length && !day.events.length && !day.work.length) return <p className="text-xs text-ink/50">Nothing on</p>;
  return (
    <div className="space-y-2.5">
      {day.meetings.length > 0 && (
        <ul className="space-y-1.5">
          {day.meetings.map((m, i) => (
            <li key={i} className="rounded-xl border border-dashed px-2.5 py-1.5" style={{ borderColor: `color-mix(in srgb, ${m.color} 55%, transparent)` }}>
              <span className="block break-words text-[13px] font-semibold leading-snug text-ink">{m.title}</span>
              <span className="block break-words text-[11px] text-ink/60">{range(m.start, m.end)}{m.place ? ` · ${m.place}` : ""}</span>
            </li>
          ))}
        </ul>
      )}
      <DayEvents events={day.events} />
      {day.work.length > 0 && <WorkList items={day.work} />}
    </div>
  );
}

// Someone else's week, or everyone's together. Nothing here can be changed.
export default function SharedWeek({ isos, ids }) {
  const { data, error } = useSchedules({ ids, view: "week", start: isos[0], end: isos[isos.length - 1] });
  if (error && !data) return <p className="alert-error">{error}</p>;
  if (!data) return <p className="py-16 text-center text-sm text-ink/55">Loading...</p>;
  const many = data.length > 1;
  const names = data.map((s, i) => (many && i === 0 ? "You" : firstName(s.person.name)));

  return (
    <div className="space-y-5">
      {error && <p className="alert-error">{error}</p>}
      {data.map((s) => !s.shares.week && (
        <p key={s.person.id} className="rounded-xl bg-wash/70 px-4 py-3 text-sm text-ink/70">
          {s.shares.classes ? `${firstName(s.person.name)} shares only class times for this view.` : `${firstName(s.person.name)} doesn't share their week.`}
        </p>
      ))}
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
        {isos.map((iso, d) => {
          const { together, days } = splitEvents(data.map((s) => s.days[d]));
          const date = parseISO(iso);
          return (
            <section key={iso} className={`rounded-card border bg-surface/80 p-4 ${isToday(date) ? "border-accent" : "border-line"}`}>
              <h2 className="mb-3 flex items-baseline justify-between gap-2">
                <span className={`text-[11px] font-semibold uppercase tracking-[0.1em] ${isToday(date) ? "text-accent" : "text-ink/60"}`}>{isToday(date) ? "Today" : format(date, "EEEE")}</span>
                <span className="font-display text-xl leading-tight text-ink">{format(date, "MMM d")}</span>
              </h2>
              <div className="space-y-4">
                {together.length > 0 && <div><h3 className="mb-1.5 text-xs font-semibold text-ink/70">{data.length > 2 ? "Everyone" : "Both"}</h3><DayEvents events={together} /></div>}
                {days.map((day, i) => (
                  <div key={data[i].person.id}>
                    {many && <h3 className="mb-1.5 text-xs font-semibold text-ink/70">{names[i]}</h3>}
                    <PersonDay day={day} />
                  </div>
                ))}
              </div>
            </section>
          );
        })}
      </div>
      {data.map((s, i) => (!many || i > 0) && s.classes.length > 0 && (
        <section key={s.person.id} className="card p-5 sm:p-6">
          <h2 className="mb-3 font-display text-xl text-ink">{names[i]}'s classes</h2>
          <ul className="divide-y divide-line">
            {s.classes.map((c, n) => (
              <li key={n} className="flex items-center gap-3 py-2.5">
                <span className="h-9 w-1.5 flex-shrink-0 rounded-full" style={{ backgroundColor: c.color }} />
                <span className="min-w-0">
                  <span className="block break-words text-sm font-semibold text-ink">{c.name}</span>
                  <span className="block break-words text-xs text-ink/60">
                    {[c.days.split(",").filter(Boolean).join(" "), c.start && c.end && range(c.start, c.end), c.place].filter(Boolean).join(" · ") || "No meeting time"}
                  </span>
                </span>
              </li>
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}
