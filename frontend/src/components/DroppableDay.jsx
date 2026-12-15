import { useDroppable } from "@dnd-kit/core";
import { format, isToday } from "date-fns";
import DraggableAssignment from "./DraggableAssignment";
import { averageProgress } from "../lib/progress";

export default function DroppableDay({ day, iso, items, classesById, onStatusChange }) {
  const { setNodeRef, isOver } = useDroppable({ id: iso });
  const today = isToday(day);
  const pct = averageProgress(items);

  return (
    <div
      ref={setNodeRef}
      className={`flex min-h-[180px] flex-col rounded-card border transition ${
        isOver ? "border-accent/60 bg-accent/10" : "border-line bg-surface/70"
      }`}
    >
      {/* Arched day header */}
      <div className={`rounded-t-[999px] px-3 pb-2.5 pt-5 text-center ${today ? "bg-accent text-accent-ink" : "bg-wash text-ink"}`}>
        <p className={`text-[11px] font-semibold uppercase tracking-[0.12em] ${today ? "opacity-80" : "text-ink/60"}`}>
          {today ? "Today" : format(day, "EEEE")}
        </p>
        <p className="font-display text-xl leading-tight">{format(day, "MMM d")}</p>
        <p className={`mt-0.5 h-4 text-[11px] font-semibold tabular-nums ${today ? "opacity-80" : "text-ink/60"}`}>
          {items.length > 0 ? `${pct}% done` : ""}
        </p>
      </div>
      <div className="flex flex-1 flex-col gap-2 p-2">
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
