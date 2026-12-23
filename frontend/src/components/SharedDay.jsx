import { isToday, parseISO } from "date-fns";
import { formatClock, formatRange, layoutLanes } from "../lib/blocks";
import { firstName, freeTimes, splitEvents, splitShared } from "../lib/schedule";
import { useSchedules } from "../lib/useSchedule";
import DayEvents from "./DayEvents";
import WorkList from "./WorkList";

const PX = 1; // one minute

function Item({ x, dayStart, left, width }) {
  const height = Math.max(20, (x.end - x.start) * PX - 2);
  const color = x.color || "rgb(var(--accent))";
  const striped = x.kind === "class";
  return (
    <div
      className={`absolute overflow-hidden rounded-xl border px-2 ${height < 34 ? "py-0" : "py-1"} ${striped ? "border-dashed" : ""}`}
      style={{
        top: (x.start - dayStart) * PX, height, left: `calc(${left}% + 2px)`, width: `calc(${width}% - 4px)`,
        borderColor: `color-mix(in srgb, ${color} 50%, transparent)`,
        borderLeft: x.kind === "block" ? `4px solid ${color}` : undefined,
        background: striped
          ? `repeating-linear-gradient(135deg, color-mix(in srgb, ${color} 12%, rgb(var(--surface))) 0 6px, rgb(var(--surface)) 6px 12px)`
          : `color-mix(in srgb, ${color} ${x.kind === "event" ? 9 : 16}%, rgb(var(--surface)))`,
      }}
      title={`${x.title}, ${formatRange(x.start, x.end - x.start)}${x.sub ? `, ${x.sub}` : ""}`}
    >
      <p className="truncate text-[12px] font-semibold leading-[18px] text-ink">{x.title}</p>
      {height > 38 && <p className="truncate text-[11px] leading-4 text-ink/60">{formatRange(x.start, x.end - x.start)}</p>}
      {height > 56 && x.sub && <p className="truncate text-[11px] leading-4 text-ink/60">{x.sub}</p>}
    </div>
  );
}

// Someone else's day, or everyone's side by side. Nothing here can be changed.
export default function SharedDay({ iso, ids }) {
  const { data, error } = useSchedules({ ids, view: "day", start: iso, end: iso });
  if (error && !data) return <p className="alert-error">{error}</p>;
  if (!data) return <p className="py-16 text-center text-sm text-ink/55">Loading...</p>;

  const days = data.map((s) => s.days[0]);
  const many = data.length > 1;
  const limited = data.filter((s) => !s.shares.day);
  const { together, columns } = splitShared(days);
  // All-day events everyone has go across the top once.
  const allDay = splitEvents(days.map((d) => ({ ...d, events: d.events.filter((e) => e.all_day) })));
  const all = [...together, ...columns.flat()];
  const dayStart = Math.min(8 * 60, ...all.map((x) => Math.floor(x.start / 60) * 60));
  const dayEnd = Math.min(24 * 60, Math.max(22 * 60, ...all.map((x) => Math.ceil(x.end / 60) * 60)));
  const now = new Date();
  const nowMin = isToday(parseISO(iso)) ? now.getHours() * 60 + now.getMinutes() : null;
  // Only when everyone shares their whole day: someone's hidden plans would look like free time.
  const free = many && !limited.length ? freeTimes(days).filter((f) => nowMin == null || f.end > nowMin) : [];
  const hours = [];
  for (let h = dayStart / 60; h < dayEnd / 60; h++) hours.push(h);

  return (
    <div className="space-y-5">
      {error && <p className="alert-error">{error}</p>}
      {limited.map((s) => (
        <p key={s.person.id} className="rounded-xl bg-wash/70 px-4 py-3 text-sm text-ink/70">
          {s.shares.classes ? `${firstName(s.person.name)} shares only class times for this view.` : `${firstName(s.person.name)} doesn't share their day.`}
          {many && " Times you're both free can't be shown."}
        </p>
      ))}
      {many && !limited.length && (
        <div className="card p-5">
          <h2 className="font-display text-xl text-ink">{data.length > 2 ? "Everyone's free" : "Both free"}</h2>
          {free.length ? (
            <ul className="mt-2 flex flex-wrap gap-2">
              {free.map((f) => <li key={f.start} className="rounded-full bg-success/15 px-3 py-1.5 text-sm font-semibold text-ink">{formatRange(f.start, f.end - f.start)}</li>)}
            </ul>
          ) : (
            <p className="mt-1 text-sm text-ink/60">{nowMin == null ? "No shared free time of 30 minutes or more" : "No more shared free time today"} between 8 AM and 10 PM.</p>
          )}
        </div>
      )}

      <section className="card p-3 sm:p-4">
        {(many || days.some((d) => d.events.some((e) => e.all_day))) && (
          <div className="mb-3 pl-12">
            <DayEvents events={allDay.together} className="mb-2 px-1" />
            <div className="flex">
            {data.map((s, i) => (
              <div key={s.person.id} className="min-w-0 flex-1 space-y-2 px-1">
                {many && <h2 className="truncate text-center text-sm font-semibold text-ink">{i === 0 ? "You" : firstName(s.person.name)}</h2>}
                <DayEvents events={allDay.days[i].events} />
              </div>
            ))}
            </div>
          </div>
        )}
        <div className="flex pt-2">
          <div className="w-12 flex-shrink-0 select-none" aria-hidden="true">
            {hours.map((h) => (
              <div key={h} className="relative" style={{ height: 60 * PX }}>
                <span className="absolute -top-2 right-2 text-[11px] font-semibold tabular-nums text-ink/55">{formatClock(h * 60)}</span>
              </div>
            ))}
          </div>
          <div
            className="relative flex-1 rounded-xl border border-line bg-surface/60"
            style={{ height: (dayEnd - dayStart) * PX, backgroundImage: "linear-gradient(rgb(var(--line) / 0.8) 1px, transparent 1px)", backgroundSize: `100% ${60 * PX}px` }}
          >
            {free.map((f) => (
              <div key={f.start} className="absolute inset-x-0 bg-success/10" style={{ top: (f.start - dayStart) * PX, height: (f.end - f.start) * PX }} />
            ))}
            {nowMin != null && nowMin >= dayStart && nowMin <= dayEnd && (
              <div className="pointer-events-none absolute inset-x-0 h-0.5 bg-bloom" style={{ top: (nowMin - dayStart) * PX }} />
            )}
            {columns.map((items, i) => {
              const lanes = layoutLanes(items);
              const w = 100 / columns.length;
              return (
                <div key={data[i].person.id} role="list" aria-label={i === 0 && many ? "You" : data[i].person.name}>
                  {i > 0 && <span className="absolute inset-y-0 w-px bg-line" style={{ left: `${w * i}%` }} />}
                  {items.map((x) => {
                    const { lane, lanes: n } = lanes.get(x);
                    return <Item key={x.key} x={x} dayStart={dayStart} left={w * i + (w * lane) / n} width={w / n} />;
                  })}
                </div>
              );
            })}
            {together.map((x) => <Item key={x.key} x={x} dayStart={dayStart} left={0} width={100} />)}
          </div>
        </div>
      </section>

      <div className={many ? "grid gap-5 md:grid-cols-2" : ""}>
        {data.map((s, i) => s.shares.day && (
          <section key={s.person.id} className="card p-5">
            <h2 className="mb-3 font-display text-xl text-ink">{many && i === 0 ? "Your work" : `${firstName(s.person.name)}'s work`}</h2>
            {days[i].work.length ? <WorkList items={days[i].work} /> : <p className="text-sm text-ink/55">Nothing left to do for this day.</p>}
          </section>
        ))}
      </div>
    </div>
  );
}
