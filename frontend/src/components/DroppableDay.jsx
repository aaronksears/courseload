import { useDroppable } from "@dnd-kit/core";
import { Link } from "react-router-dom";
import { format, isToday } from "date-fns";
import DraggableAssignment from "./DraggableAssignment";
import DayEvents from "./DayEvents";
import { DayTodos, MOUSE_DRAG } from "./Todos";
import { averageProgress } from "../lib/progress";

// The arch is the top of the tile itself (no box behind it), and the body below
// shares its width and border so the two read as one shape.
export default function DroppableDay({ day, iso, items, events, classesById, onStatusChange }) {
  const { setNodeRef, isOver } = useDroppable({ id: iso });
  const today = isToday(day);
  const pct = averageProgress(items);

  const archColor = today ? "bg-accent text-accent-ink border-accent" : isOver ? "bg-accent/15 text-ink border-accent/60" : "bg-wash text-ink border-line";
  const bodyColor = isOver ? "border-accent/60 bg-accent/10" : "border-line bg-surface/70";

  return (
    <div ref={setNodeRef} className="flex min-h-[200px] flex-col">
      <div className={`flex flex-col items-center rounded-t-[999px] border border-b-0 px-3 pb-3 pt-6 text-center transition ${archColor}`}>
        <p className={`text-[11px] font-semibold uppercase leading-none tracking-[0.12em] ${today ? "opacity-80" : "text-ink/60"}`}>
          {today ? "Today" : format(day, "EEEE")}
        </p>
        <Link to={`/day?d=${iso}`} title="Plan this day's hours" className="mt-1.5 font-display text-xl leading-none decoration-2 underline-offset-4 hover:underline">
          {format(day, "MMM d")}
        </Link>
        <p className={`mt-1.5 h-3 text-[11px] font-semibold leading-none tabular-nums ${today ? "opacity-80" : "text-ink/60"}`}>
          {items.length > 0 ? `${pct}% done` : ""}
        </p>
      </div>
      <div className={`flex flex-1 flex-col gap-2 rounded-b-card border p-2 transition ${bodyColor}`}>
        <DayEvents events={events} />
        <DayTodos iso={iso} handle={MOUSE_DRAG} />
        {items.map((a) => (
          <DraggableAssignment key={a.id} assignment={a} klass={classesById[a.class_id]} onStatusChange={onStatusChange} />
        ))}
        {items.length === 0 && (
          <p className="flex flex-1 items-center justify-center rounded-xl border border-dashed border-line py-6 text-xs text-ink/45">
            Drop here
          </p>
        )}
      </div>
    </div>
  );
}
