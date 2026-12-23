import { typeInfo } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";

// Someone's planned or due work as plain lines; it can't be opened or changed.
export default function WorkList({ items }) {
  return (
    <ul className="space-y-1.5">
      {items.map((w, i) => (
        <li key={i} className="flex gap-2.5">
          <span className="mt-1 w-1 flex-shrink-0 self-stretch rounded-full" style={{ backgroundColor: w.color }} />
          <span className="min-w-0">
            <span className="block break-words text-[13px] font-semibold leading-snug text-ink">{w.title}</span>
            <span className="block break-words text-[11px] text-ink/60">
              {w.class} · {typeInfo(w.type).label} · {w.due ? `due${w.due_time ? ` ${formatTime(w.due_time)}` : ""}` : `planned, due ${formatPretty(w.due_date)}`}
            </span>
          </span>
        </li>
      ))}
    </ul>
  );
}
