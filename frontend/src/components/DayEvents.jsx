import { CalendarDays, MapPin } from "lucide-react";
import { formatClock, formatRange, toMinutes } from "../lib/blocks";
import { useMyEvents } from "../lib/useSchedule";
import { toISODate } from "../lib/dates";

export const eventTime = (e) => (e.all_day ? "All day" : e.end === e.start ? formatClock(toMinutes(e.start)) : formatRange(toMinutes(e.start), toMinutes(e.end) - toMinutes(e.start)));

// Calendar events as a short list: a color bar, the title, the time and place.
export default function DayEvents({ events, className = "" }) {
  if (!events?.length) return null;
  return (
    <ul aria-label="Calendar events" className={`space-y-1.5 ${className}`}>
      {events.map((e) => (
        <li key={e.key} className="flex gap-2 rounded-xl bg-wash/60 px-2.5 py-1.5" title={e.calendar}>
          <span className="w-1 flex-shrink-0 rounded-full" style={{ backgroundColor: e.color }} />
          <span className="min-w-0">
            <span className="block break-words text-[13px] font-semibold leading-snug text-ink">{e.title}</span>
            <span className="block break-words text-[11px] text-ink/60">{eventTime(e)}{e.place ? ` · ${e.place}` : ""}</span>
          </span>
        </li>
      ))}
    </ul>
  );
}

// An event on a timeline. Solid edge and no stripes, so it doesn't look like a class or your own block.
export function TimelineEvent({ event, geo }) {
  return (
    <div
      className="pointer-events-none absolute z-0 select-none overflow-hidden rounded-xl border px-2.5 py-1"
      style={{
        top: geo.top, height: geo.height, left: `calc(${geo.left}% + 2px)`, width: `calc(${geo.width}% - 4px)`,
        borderColor: `color-mix(in srgb, ${event.color} 45%, transparent)`,
        backgroundColor: `color-mix(in srgb, ${event.color} 9%, rgb(var(--surface)))`,
      }}
    >
      <p className="flex items-center gap-1.5 truncate text-[12px] font-semibold text-ink/85">
        <CalendarDays size={12} className="flex-shrink-0" style={{ color: event.color }} /> <span className="truncate">{event.title}</span>
      </p>
      {geo.height > 36 && (
        <p className="flex items-center gap-1 truncate text-[11px] text-ink/60">
          {event.place ? <><MapPin size={10} className="flex-shrink-0" /> <span className="truncate">{event.place}</span></> : eventTime(event)}
        </p>
      )}
    </div>
  );
}

// Home: what's on your calendar today. Nothing shows on a day without events.
export function TodayEvents() {
  const today = toISODate(new Date());
  const events = useMyEvents(today)[today];
  if (!events?.length) return null;
  return (
    <section className="card sheen p-5 sm:p-6">
      <h2 className="mb-3 font-display text-2xl text-ink">On your calendar today</h2>
      <DayEvents events={events} />
    </section>
  );
}
