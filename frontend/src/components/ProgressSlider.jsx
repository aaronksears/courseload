import { useEffect, useState } from "react";
import { effectiveProgress, progressPatch } from "../lib/progress";
import { useData } from "../context/DataContext";

// Progress slider that moves smoothly while dragging and saves once on release.
// With a checklist or a study plan, progress comes from the ticked items and
// finished sessions, and the slider becomes a read-only bar.
export default function ProgressSlider({ assignment, onSave }) {
  const { allAssignments } = useData();
  const saved = effectiveProgress(assignment);
  const [value, setValue] = useState(saved);
  useEffect(() => setValue(saved), [saved]);
  const hasPlan = allAssignments.some((a) => a.study_for_id === assignment.id);
  const source = assignment.subtasks?.length ? (hasPlan ? "checklist and study plan" : "checklist") : hasPlan ? "study plan" : null;

  if (source) {
    return (
      <div>
        <div className="mb-1.5 flex items-center justify-between text-xs font-semibold text-ink/65">
          <span>Progress <span className="font-normal text-ink/50">· set by {source}</span></span>
          <span className="tabular-nums">{saved}%</span>
        </div>
        <div className="h-2 overflow-hidden rounded-full bg-wash" role="progressbar" aria-valuenow={saved} aria-valuemin={0} aria-valuemax={100} aria-label="Progress">
          <div className="h-full rounded-full bg-accent transition-all" style={{ width: `${saved}%` }} />
        </div>
      </div>
    );
  }

  const commit = () => {
    if (value !== saved) onSave(progressPatch(assignment, value));
  };

  return (
    <div>
      <div className="mb-1.5 flex items-center justify-between text-xs font-semibold text-ink/65">
        <span>Progress</span>
        <span className="tabular-nums">{value}%</span>
      </div>
      <input
        type="range"
        min={0}
        max={100}
        step={5}
        value={value}
        aria-label="Progress"
        onChange={(e) => setValue(Number(e.target.value))}
        onPointerUp={commit}
        onKeyUp={commit}
        onBlur={commit}
        className="w-full cursor-pointer accent-[rgb(var(--accent))]"
      />
    </div>
  );
}
