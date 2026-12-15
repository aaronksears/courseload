import { useDraggable } from "@dnd-kit/core";
import { useNavigate } from "react-router-dom";
import { typeInfo } from "../lib/constants";
import { formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";
import { effectiveProgress } from "../lib/progress";

// The whole card is the drag handle. A short press-and-move (4px) starts a drag,
// a plain click opens the assignment, and text can't be selected by accident.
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
      className={`sheen group cursor-grab touch-none select-none rounded-xl border border-line bg-surface px-2.5 py-2 transition active:cursor-grabbing ${
        isDragging ? "opacity-35" : "hover:-translate-y-px hover:shadow-card"
      } ${overlay ? "rotate-2 shadow-lift" : ""}`}
    >
      <div className="flex items-start gap-2">
        <StatusButton status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} size={16} />
        <p className={`min-w-0 flex-1 text-[13px] font-semibold leading-snug text-ink line-clamp-2 ${done ? "line-through opacity-55" : ""}`}>
          {assignment.title}
        </p>
      </div>
      <div className="mt-1.5 flex flex-wrap items-center gap-x-1.5 gap-y-1 pl-6">
        <span
          className="type-chip flex-shrink-0 rounded-full px-1.5 py-0.5 text-[10px] font-semibold uppercase leading-none tracking-wide"
          style={{ backgroundColor: t.soft, color: t.color }}
        >
          {t.label}
        </span>
        {klass && <span className="h-2 w-2 flex-shrink-0 rounded-full" style={{ backgroundColor: klass.color }} title={klass.name} />}
        {assignment.due_time && (
          <span className="whitespace-nowrap text-[11px] leading-none text-ink/60">{formatTime(assignment.due_time)}</span>
        )}
      </div>
      <div className="mt-2 flex items-center gap-2 pl-6">
        <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-wash">
          <div className="h-full rounded-full transition-all" style={{ width: `${pct}%`, backgroundColor: t.color }} />
        </div>
        <span className="w-8 flex-shrink-0 text-right text-[11px] font-semibold tabular-nums leading-none text-ink/70">{pct}%</span>
      </div>
    </div>
  );
}
