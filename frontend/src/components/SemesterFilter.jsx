import { useState } from "react";
import { Archive, ChevronDown, Pencil } from "lucide-react";
import { useData } from "../context/DataContext";
import TermEditor from "./TermEditor";

// Picks which semester the dashboard, planner and calendar show.
// "Current" hides archived classes; past semesters stay one click away.
export default function SemesterFilter() {
  const { allClasses, terms, semesterFilter, setSemesterFilter, archiveSemester } = useData();
  const hasArchived = allClasses.some((c) => c.archived);
  const selectedTerm = semesterFilter.startsWith("term:") ? semesterFilter.slice(5) : null;
  const canArchiveTerm = selectedTerm && allClasses.some((c) => c.term === selectedTerm && !c.archived);
  const [editing, setEditing] = useState(false);

  if (allClasses.length === 0) return null;

  return (
    <div className="flex items-center gap-1">
<span className="relative inline-flex items-center">
        <select
        aria-label="Semester"
        title="Which semester to show"
        value={semesterFilter}
        onChange={(e) => setSemesterFilter(e.target.value)}
        className="h-8 cursor-pointer appearance-none rounded-full [field-sizing:content] border-0 bg-transparent pl-3.5 pr-8 text-sm font-semibold leading-8 text-ink/70 outline-none transition hover:bg-ink/5 hover:text-ink focus-visible:bg-ink/5"
      >
        <option value="current">Current classes</option>
        {terms.map((t) => (
          <option key={t} value={`term:${t}`}>{t}</option>
        ))}
        {hasArchived && <option value="archived">Archived</option>}
        <option value="all">All classes</option>
      </select>
        <ChevronDown size={14} aria-hidden="true" className="pointer-events-none absolute right-3 text-ink/50" />
      </span>
      {selectedTerm && (
        <button
          onClick={() => setEditing(true)}
          title={`Edit ${selectedTerm}`}
          aria-label={`Edit ${selectedTerm}`}
          className="inline-flex h-8 w-8 items-center justify-center rounded-full text-ink/60 transition hover:text-ink"
        >
          <Pencil size={14} />
        </button>
      )}
      {selectedTerm && <TermEditor open={editing} name={selectedTerm} onClose={() => setEditing(false)} />}
      {canArchiveTerm && (
        <button
          onClick={async () => {
            if (!confirm(`Archive every ${selectedTerm} class? They'll be hidden from Current classes but nothing is deleted.`)) return;
            await archiveSemester(selectedTerm, true);
          }}
          title={`Archive ${selectedTerm}`}
          aria-label={`Archive ${selectedTerm}`}
          className="inline-flex h-8 w-8 items-center justify-center rounded-full text-ink/60 transition hover:text-ink"
        >
          <Archive size={15} />
        </button>
      )}
    </div>
  );
}
