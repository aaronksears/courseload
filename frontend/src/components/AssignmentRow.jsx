import { ListChecks, Paperclip } from "lucide-react";
import { useQuickView } from "./QuickView";
import { typeInfo } from "../lib/constants";
import DueText from "./DueText";
import { effectiveProgress } from "../lib/progress";
import StatusButton from "./StatusButton";
import CountdownBadge from "./CountdownBadge";

export default function AssignmentRow({ assignment, klass, onStatusChange, showClass = true, dateField = "due_date" }) {
  const quickView = useQuickView();
  const t = typeInfo(assignment.type);
  const Icon = t.icon;
  const isDone = assignment.status === "done";
  const pct = effectiveProgress(assignment);

  return (
    <div
      data-row
      onClick={(e) => quickView.open(assignment.id, e.currentTarget)}
      className="row-focus group flex cursor-pointer items-center gap-3 rounded-2xl border border-line bg-surface px-4 py-3 lift"
    >
      <StatusButton name={assignment.title} status={assignment.status} onChange={(s) => onStatusChange(assignment.id, s)} />

      <span
        className={`flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-full ${isDone ? "opacity-60" : ""}`}
        style={{ backgroundColor: t.soft, color: t.text }}
      >
        <Icon size={16} strokeWidth={1.8} />
      </span>

      <div className="min-w-0 flex-1">
        {/* The whole row opens it; this is the button the keyboard and screen readers use. */}
        <button type="button" data-row-open className={`block max-w-full truncate text-left text-sm font-semibold outline-none ${isDone ? "text-quiet line-through" : "text-ink"}`}>{assignment.title}</button>
        <div className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-quiet">
          {showClass && klass && (
            <span className="flex items-center gap-1.5 font-medium text-ink/75">
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </span>
          )}
          <DueText assignment={assignment} dateField={dateField} />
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
        <span className="w-8 text-right text-[11px] font-semibold tabular-nums text-quiet">{pct}%</span>
      </div>

      <span
        className="hidden h-6 w-24 flex-shrink-0 items-center justify-center rounded-full px-2 text-[11px] font-semibold uppercase tracking-wide md:inline-flex"
        style={{ backgroundColor: t.soft, color: t.text }}
      >
        {t.label}
      </span>
    </div>
  );
}
