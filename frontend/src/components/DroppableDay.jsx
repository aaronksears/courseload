import { useDroppable } from "@dnd-kit/core";
import { format, isToday } from "date-fns";
import DraggableAssignment from "./DraggableAssignment";
import { averageProgress } from "../lib/progress";

export default function DroppableDay({ day, iso, items, classesById, onStatusChange }) {
  const { setNodeRef, isOver } = useDroppable({ id: iso });

  return (
    <div
      ref={setNodeRef}
      className={`flex min-h-[130px] flex-col gap-1.5 rounded-2xl border p-2 transition ${
        isOver ? "border-violet-400 bg-violet-50" : "border-purple-100 bg-white/70"
      } ${isToday(day) ? "ring-2 ring-violet-300" : ""}`}
    >
      <div className="flex items-end justify-between gap-2 px-1">
        <div>
          <p className="text-[11px] font-bold uppercase text-ink/40">{format(day, "EEE")}</p>
          <p className="font-display text-sm font-bold text-ink">{format(day, "MMM d")}</p>
        </div>
        {items.length > 0 && (
          <span className="text-[11px] font-bold tabular-nums text-ink/50" title="Average progress for this day">
            {averageProgress(items)}%
          </span>
        )}
      </div>
      <div className="flex flex-1 flex-col gap-1.5">
        {items.map((a) => (
          <DraggableAssignment key={a.id} assignment={a} klass={classesById[a.class_id]} onStatusChange={onStatusChange} />
        ))}
        {items.length === 0 && <p className="px-1 py-2 text-center text-[11px] text-ink/25">Drop here</p>}
      </div>
    </div>
  );
}
