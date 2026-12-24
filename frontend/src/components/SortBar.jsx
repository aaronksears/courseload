import { ArrowUp, ArrowDown } from "lucide-react";
import { SORT_OPTIONS } from "../lib/sort";

export default function SortBar({ sortKey, setSortKey, sortDir, setSortDir }) {
  return (
    <div className="flex items-center gap-1.5">
      <select
        value={sortKey}
        onChange={(e) => setSortKey(e.target.value)}
        aria-label="Sort assignments"
        className="select-pill"
      >
        {SORT_OPTIONS.map((o) => (
          <option key={o.key} value={o.key}>
            Sort: {o.label}
          </option>
        ))}
      </select>
      <button
        type="button"
        onClick={() => setSortDir((d) => (d === "asc" ? "desc" : "asc"))}
        title={sortDir === "asc" ? "Ascending. Click for descending" : "Descending. Click for ascending"}
        className="flex h-[2.375rem] w-[2.375rem] flex-shrink-0 items-center justify-center rounded-full border border-line bg-surface text-ink/60 transition hover:border-ink/25 hover:text-ink"
      >
        {sortDir === "asc" ? <ArrowUp size={14} /> : <ArrowDown size={14} />}
      </button>
    </div>
  );
}
