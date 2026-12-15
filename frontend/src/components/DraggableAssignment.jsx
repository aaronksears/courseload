import { useDraggable } from "@dnd-kit/core";
import { useNavigate } from "react-router-dom";
import { typeInfo } from "../lib/constants";
import { formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";
import { effectiveProgress } from "../lib/progress";

export default function DraggableAssignment({ assignment, klass, onStatusChange }) {
  const navigate = useNavigate();
  // The DragOverlay renders the moving copy, so the original stays put (faded) while dragging.
  const { attributes, listeners, setNodeRef, isDragging } = useDraggable({
    id: assignment.id,
  });
  const t = typeInfo(assignment.type);
  const pct = effectiveProgress(assignment);

  return (
    <div
      ref={setNodeRef}
      {...attributes}
      {...listeners}
      onClick={() => navigate(`/assignments/${assignment.id}`)}
      className={`group cursor-grab touch-none select-none overflow-hidden rounded-xl border bg-white p-2 shadow-sm transition active:cursor-grabbing ${
        isDragging ? "opacity-40" : "hover:shadow-card"
      }`}
    >
      <div className="flex items-center gap-1.5">
        <p
          className={`min-w-0 flex-1 truncate text-xs font-semibold leading-tight text-ink ${
            assignment.status === "done" ? "line-through opacity-50" : ""
          }`}
        >
          {assignment.title}
        </p>
        <StatusButton status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} size={16} />
      </div>
      <div className="mt-1.5 flex flex-wrap items-center gap-1">
        <span
          className="flex-shrink-0 rounded-full px-1.5 py-0.5 text-[9px] font-bold leading-none"
          style={{ backgroundColor: t.soft, color: t.color }}
        >
          {t.label}
        </span>
        {klass && (
          <span
            className="h-1.5 w-1.5 flex-shrink-0 rounded-full"
            style={{ backgroundColor: klass.color }}
            title={klass.name}
          />
        )}
        {assignment.due_time && (
          <span className="flex-shrink-0 text-[10px] leading-none text-ink/35">{formatTime(assignment.due_time)}</span>
        )}
        <span className="ml-auto flex-shrink-0 text-[10px] font-bold leading-none tabular-nums text-ink/50">{pct}%</span>
      </div>
      <div className="mt-1.5 h-1 w-full overflow-hidden rounded-full bg-ink/5">
        <div className="h-full rounded-full transition-all" style={{ width: `${pct}%`, backgroundColor: t.color }} />
      </div>
    </div>
  );
}
