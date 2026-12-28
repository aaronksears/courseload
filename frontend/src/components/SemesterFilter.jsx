import { Archive, ChevronDown, GraduationCap } from "lucide-react";
import { useData } from "../context/DataContext";

// Picks which semester the dashboard, planner and calendar show.
// "Current" hides archived classes; past semesters stay one click away.
export default function SemesterFilter() {
  const { allClasses, terms, semesterFilter, setSemesterFilter, archiveSemester } = useData();
  const hasArchived = allClasses.some((c) => c.archived);
  const selectedTerm = semesterFilter.startsWith("term:") ? semesterFilter.slice(5) : null;
  const canArchiveTerm = selectedTerm && allClasses.some((c) => c.term === selectedTerm && !c.archived);

  if (allClasses.length === 0) return null;

  return (
    <div className="flex items-center gap-1">
      {/* In a narrow desktop window it folds down to an icon that opens the same menu. */}
      <span className="semester-pick relative inline-flex items-center rounded-full focus-within:shadow-focus">
        <GraduationCap size={16} aria-hidden="true" className="semester-icon pointer-events-none absolute left-2 hidden text-quiet" />
        <select
        aria-label="Semester"
        title="Which semester to show"
        value={semesterFilter}
        onChange={(e) => setSemesterFilter(e.target.value)}
        className="h-8 cursor-pointer appearance-none rounded-full [field-sizing:content] border-0 bg-transparent pl-3.5 pr-8 text-sm font-semibold leading-8 text-quiet outline-none transition hover:bg-ink/5 hover:text-ink"
      >
        <option value="current">Current classes</option>
        {terms.map((t) => (
          <option key={t} value={`term:${t}`}>{t}</option>
        ))}
        {hasArchived && <option value="archived">Archived</option>}
        <option value="all">All classes</option>
      </select>
        <ChevronDown size={14} aria-hidden="true" className="pointer-events-none absolute right-3 text-quiet" />
      </span>
      {canArchiveTerm && (
        <button
          onClick={async () => {
            if (!confirm(`Archive every ${selectedTerm} class? They'll be hidden from Current classes but nothing is deleted.`)) return;
            await archiveSemester(selectedTerm, true);
          }}
          title={`Archive ${selectedTerm}`}
          aria-label={`Archive ${selectedTerm}`}
          className="inline-flex h-8 w-8 items-center justify-center rounded-full text-quiet transition hover:text-ink"
        >
          <Archive size={15} />
        </button>
      )}
    </div>
  );
}
