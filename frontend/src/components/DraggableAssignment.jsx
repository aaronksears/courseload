import { useDraggable } from "@dnd-kit/core";
import { useNavigate } from "react-router-dom";
import { typeInfo } from "../lib/constants";
import { formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";

export default function DraggableAssignment({ assignment, klass, onStatusChange }) {
  const navigate = useNavigate();
  const { attributes, listeners, setNodeRef, transform, isDragging } = useDraggable({
    id: assignment.id,
  });
  const t = typeInfo(assignment.type);

  const style = transform
    ? { transform: `translate3d(${transform.x}px, ${transform.y}px, 0)`, zIndex: 50 }
    : undefined;

  return (
    <div
      ref={setNodeRef}
      style={style}
      onClick={() => navigate(`/assignments/${assignment.id}`)}
      className={`group cursor-pointer overflow-hidden rounded-xl border bg-white p-2 shadow-sm transition ${
        isDragging ? "opacity-40" : "hover:shadow-card"
      }`}
    >
      <div className="flex items-center gap-1.5">
        <span
          {...attributes}
          {...listeners}
          onClick={(e) => e.stopPropagation()}
          className="flex-shrink-0 cursor-grab touch-none text-[11px] leading-none text-ink/20 active:cursor-grabbing"
          title="Drag to move"
        >
          ⠿
        </span>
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
      </div>
    </div>
  );
}
