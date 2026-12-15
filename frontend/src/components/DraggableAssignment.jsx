import { useDraggable } from "@dnd-kit/core";
import { useNavigate } from "react-router-dom";
import { typeInfo } from "../lib/constants";
import { formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";
import { effectiveProgress } from "../lib/progress";

// The whole card is the drag handle. A short press-and-move (4px) starts a drag,
// a plain click opens the assignment, and text can't be selected by accident.
// Every row starts at the same left edge; the status circle sits at the top right.
export default function DraggableAssignment({ assignment, klass, onStatusChange, overlay = false }) {
  const navigate = useNavigate();
  // The DragOverlay renders the moving copy, so the original stays put (faded) while dragging.
  const { attributes, listeners, setNodeRef, isDragging } = useDraggable({ id: assignment.id, disabled: overlay });
  const t = typeInfo(assignment.type);
  const pct = effectiveProgress(assignment);
  const done = assignment.status === "done";

  return (
    <div
      ref={overlay ? undefined : setNodeRef}
      {...(overlay ? {} : attributes)}
      {...(overlay ? {} : listeners)}
      onClick={() => navigate(`/assignments/${assignment.id}`)}
      className={`sheen group flex cursor-grab touch-none select-none flex-col gap-2 rounded-xl border border-line bg-surface p-3 transition active:cursor-grabbing ${
        isDragging ? "opacity-35" : "hover:-translate-y-px hover:shadow-card"
      } ${overlay ? "rotate-2 shadow-lift" : ""}`}
    >
      <div className="flex items-start justify-between gap-2">
        <p className={`min-w-0 text-[13px] font-semibold leading-[18px] text-ink line-clamp-2 ${done ? "line-through opacity-55" : ""}`}>
          {assignment.title}
        </p>
        <span className="flex h-[18px] items-center">
          <StatusButton status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} size={16} />
        </span>
      </div>

      <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
        <span
          className="type-chip inline-flex h-5 items-center rounded-full px-2 text-[10px] font-semibold uppercase tracking-wide"
          style={{ backgroundColor: t.soft, color: t.color }}
        >
          {t.label}
        </span>
        {klass && <span className="h-2 w-2 flex-shrink-0 rounded-full" style={{ backgroundColor: klass.color }} title={klass.name} />}
        {assignment.due_time && (
          <span className="whitespace-nowrap text-[11px] text-ink/60">{formatTime(assignment.due_time)}</span>
        )}
      </div>

      <div className="flex items-center gap-2">
        <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-wash">
          <div className="h-full rounded-full transition-all" style={{ width: `${pct}%`, backgroundColor: t.color }} />
        </div>
        <span className="w-8 text-right text-[11px] font-semibold tabular-nums leading-none text-ink/70">{pct}%</span>
      </div>
    </div>
  );
}
