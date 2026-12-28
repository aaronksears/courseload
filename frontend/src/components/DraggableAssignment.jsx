import { useDraggable } from "@dnd-kit/core";
import { ListChecks, Paperclip } from "lucide-react";
import { useQuickView } from "./QuickView";
import { typeInfo } from "../lib/constants";
import { formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";
import CountdownBadge from "./CountdownBadge";
import { effectiveProgress } from "../lib/progress";

// The whole card is the drag handle. A short press-and-move (4px) starts a drag,
// a plain click opens the assignment, and text can't be selected by accident.
// Every row starts at the same left edge; the status circle sits at the top right.
export default function DraggableAssignment({ assignment, klass, onStatusChange, overlay = false }) {
  const quickView = useQuickView();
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
      onClick={(e) => !overlay && quickView.open(assignment.id, e.currentTarget)}
      className={`group flex cursor-grab touch-none select-none flex-col gap-2 rounded-xl border border-line bg-surface p-3 active:cursor-grabbing ${
        isDragging ? "opacity-35" : overlay ? "" : "lift !cursor-grab active:!cursor-grabbing"
      } ${overlay ? "rotate-2 shadow-lift" : ""}`}
    >
      <div className="flex items-start justify-between gap-2">
        <p className={`min-w-0 text-[13px] font-semibold leading-[18px] line-clamp-2 ${done ? "text-quiet line-through" : "text-ink"}`}>
          {assignment.title}
        </p>
        <span className="flex h-[18px] items-center">
          <StatusButton name={assignment.title} status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} size={16} />
        </span>
      </div>

      <div className="flex flex-wrap items-center gap-x-2 gap-y-1">
        <span
          className="inline-flex h-5 items-center rounded-full px-2 text-[11px] font-semibold uppercase tracking-wide"
          style={{ backgroundColor: t.soft, color: t.text }}
        >
          {t.label}
        </span>
        <CountdownBadge assignment={assignment} compact />
        {klass && <span className="h-2 w-2 flex-shrink-0 rounded-full" style={{ backgroundColor: klass.color }} title={klass.name} />}
        {assignment.due_time && (
          <span className="whitespace-nowrap text-[11px] text-quiet">{formatTime(assignment.due_time)}</span>
        )}
        {assignment.subtasks?.length > 0 && (
          <span className="inline-flex items-center gap-0.5 text-[11px] tabular-nums text-quiet" title="Checklist items done">
            <ListChecks size={11} /> {assignment.subtasks.filter((s) => s.done).length}/{assignment.subtasks.length}
          </span>
        )}
        {assignment.file_count > 0 && (
          <span className="inline-flex items-center gap-0.5 text-[11px] text-quiet" title={`${assignment.file_count} attached`}>
            <Paperclip size={11} /> {assignment.file_count}
          </span>
        )}
      </div>

      <div className="flex items-center gap-2">
        <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-wash">
          <div className="h-full rounded-full transition-all" style={{ width: `${pct}%`, backgroundColor: t.color }} />
        </div>
        <span className="w-8 text-right text-[11px] font-semibold tabular-nums leading-none text-quiet">{pct}%</span>
      </div>
    </div>
  );
}
