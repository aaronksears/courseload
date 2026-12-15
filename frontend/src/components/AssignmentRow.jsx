import { useNavigate } from "react-router-dom";
import { typeInfo } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";

export default function AssignmentRow({ assignment, klass, onStatusChange, showClass = true, dateField = "due_date" }) {
  const navigate = useNavigate();
  const t = typeInfo(assignment.type);
  const Icon = t.icon;
  const isDone = assignment.status === "done";
  const dateValue = assignment[dateField] || assignment.due_date;

  return (
    <div
      onClick={() => navigate(`/assignments/${assignment.id}`)}
      className={`group flex cursor-pointer items-center gap-3 rounded-2xl border border-purple-100/70 bg-white px-4 py-3 transition hover:-translate-y-0.5 hover:shadow-card ${
        isDone ? "opacity-60" : ""
      }`}
    >
      <StatusButton status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} />

      <span
        className="flex h-8 w-8 flex-shrink-0 items-center justify-center rounded-xl"
        style={{ backgroundColor: t.soft, color: t.color }}
      >
        <Icon size={16} />
      </span>

      <div className="min-w-0 flex-1">
        <p className={`truncate text-sm font-semibold text-ink ${isDone ? "line-through" : ""}`}>{assignment.title}</p>
        <div className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-ink/45">
          {showClass && klass && (
            <span className="flex items-center gap-1 font-medium" style={{ color: klass.color }}>
              <span className="h-1.5 w-1.5 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </span>
          )}
          <span>{formatPretty(dateValue)}</span>
          {assignment.due_time && <span>· {formatTime(assignment.due_time)}</span>}
          {assignment.points && <span>· {assignment.points} pts</span>}
        </div>
      </div>

      <span
        className="hidden flex-shrink-0 rounded-full px-2.5 py-1 text-[11px] font-bold sm:inline-block"
        style={{ backgroundColor: t.soft, color: t.color }}
      >
        {t.label}
      </span>
    </div>
  );
}
