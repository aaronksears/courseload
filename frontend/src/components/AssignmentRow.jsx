import { ListChecks, Paperclip } from "lucide-react";
import { useQuickView } from "./QuickView";
import { typeInfo } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import { effectiveProgress } from "../lib/progress";
import StatusButton from "./StatusButton";
import CountdownBadge from "./CountdownBadge";

export default function AssignmentRow({ assignment, klass, onStatusChange, showClass = true, dateField = "due_date" }) {
  const quickView = useQuickView();
  const t = typeInfo(assignment.type);
  const Icon = t.icon;
  const isDone = assignment.status === "done";
  const dateValue = assignment[dateField] || assignment.due_date;
  const pct = effectiveProgress(assignment);

  return (
    <div
      role="button"
      tabIndex={0}
      onClick={(e) => quickView.open(assignment.id, e.currentTarget)}
      onKeyDown={(e) => {
        if (e.target === e.currentTarget && (e.key === "Enter" || e.key === " ")) {
          e.preventDefault();
          quickView.open(assignment.id, e.currentTarget);
        }
      }}
      className={`sheen group flex cursor-pointer items-center gap-3 rounded-2xl border border-line bg-surface px-4 py-3 transition hover:-translate-y-px hover:shadow-card ${
        isDone ? "opacity-60" : ""
      }`}
    >
      <StatusButton status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} />

      <span
        className="flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full"
        style={{ backgroundColor: t.soft, color: t.color }}
      >
        <Icon size={16} strokeWidth={1.8} />
      </span>

      <div className="min-w-0 flex-1">
        <p className={`truncate text-sm font-semibold text-ink ${isDone ? "line-through" : ""}`}>{assignment.title}</p>
        <div className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-ink/60">
          {showClass && klass && (
            <span className="flex items-center gap-1.5 font-medium text-ink/75">
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </span>
          )}
          <span>{formatPretty(dateValue)}</span>
          {assignment.due_time && <span>{formatTime(assignment.due_time)}</span>}
          {assignment.points && <span>{assignment.points} pts</span>}
          <CountdownBadge assignment={assignment} compact />
          {assignment.subtasks?.length > 0 && (
            <span className="inline-flex items-center gap-1 tabular-nums" title="Checklist items done">
              <ListChecks size={12} /> {assignment.subtasks.filter((s) => s.done).length}/{assignment.subtasks.length}
            </span>
          )}
          {assignment.file_count > 0 && (
            <span className="inline-flex items-center gap-1" title={`${assignment.file_count} attached`}>
              <Paperclip size={12} /> {assignment.file_count}
            </span>
          )}
        </div>
      </div>

      <div className="hidden w-24 flex-shrink-0 items-center gap-2 sm:flex" title={`${pct}% done`}>
        <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-wash">
          <div className="h-full rounded-full" style={{ width: `${pct}%`, backgroundColor: t.color }} />
        </div>
        <span className="w-8 text-right text-[11px] font-semibold tabular-nums text-ink/65">{pct}%</span>
      </div>

      <span
        className="type-chip hidden h-6 w-24 flex-shrink-0 items-center justify-center rounded-full px-2 text-[11px] font-semibold uppercase tracking-wide md:inline-flex"
        style={{ backgroundColor: t.soft, color: t.color }}
      >
        {t.label}
      </span>
    </div>
  );
}
