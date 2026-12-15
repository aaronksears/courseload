import { ArrowUp, ArrowDown } from "lucide-react";
import { SORT_OPTIONS } from "../lib/sort";

export default function SortBar({ sortKey, setSortKey, sortDir, setSortDir }) {
  return (
    <div className="flex items-center gap-1.5">
      <select
        value={sortKey}
        onChange={(e) => setSortKey(e.target.value)}
        className="rounded-lg border border-line bg-surface px-2.5 py-1.5 text-xs font-semibold text-ink/70 outline-none transition focus:border-accent/60"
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
        title={sortDir === "asc" ? "Ascending — click for descending" : "Descending — click for ascending"}
        className="flex h-7 w-7 flex-shrink-0 items-center justify-center rounded-lg border border-line bg-surface text-ink/50 transition hover:bg-wash"
      >
        {sortDir === "asc" ? <ArrowUp size={14} /> : <ArrowDown size={14} />}
      </button>
    </div>
  );
}
