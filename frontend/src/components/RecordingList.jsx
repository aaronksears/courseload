import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { AudioLines, ChevronRight, Star } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { STATUS_LABELS, formatDuration } from "../lib/recordings";
import { formatShortDate } from "../lib/recordingDates";

const BUSY = new Set(["recording", "waiting", "transcribing"]);

export function StatusPill({ status, progress }) {
  const tone = {
    transcribed: "bg-success/15 text-success",
    failed: "bg-danger/10 text-danger",
    transcribing: "bg-accent/15 text-accent",
  }[status] || "bg-ink/10 text-ink/60";
  const label = status === "transcribing" && progress ? `${STATUS_LABELS.transcribing} ${progress}%` : STATUS_LABELS[status] || status;
  return <span className={`whitespace-nowrap rounded-full px-2.5 py-0.5 text-xs font-semibold ${tone}`}>{label}</span>;
}

// A list of recordings, newest first. Refreshes itself while any are still
// uploading or being transcribed. `filter(rec)` narrows the list.
export default function RecordingList({ classId, filter, showClass = true, reloadKey, emptyText = "No recordings yet." }) {
  const { allClasses } = useData();
  const classesById = useMemo(() => Object.fromEntries(allClasses.map((c) => [c.id, c])), [allClasses]);
  const [rows, setRows] = useState(null);

  useEffect(() => {
    let live = true;
    let timer;
    const load = async () => {
      try {
        const r = await api.get("/recordings", { params: classId ? { class_id: classId } : {} });
        if (!live) return;
        setRows(r.data);
        if (r.data.some((x) => BUSY.has(x.status))) timer = setTimeout(load, 15000);
      } catch {
        if (live) setRows((prev) => prev || []);
      }
    };
    load();
    return () => { live = false; clearTimeout(timer); };
  }, [classId, reloadKey]);

  const shown = (rows || []).filter((r) => !filter || filter(r));
  if (rows === null) return <p className="py-6 text-center text-sm text-ink/50">Loading…</p>;
  if (!shown.length) return <p className="py-8 text-center text-sm text-ink/55">{emptyText}</p>;

  return (
    <div className="space-y-2">
      {shown.map((r) => {
        const klass = classesById[r.class_id];
        return (
          <Link
            key={r.id}
            to={`/recordings/${r.id}`}
            className="card group flex items-center gap-3 px-4 py-3 transition hover:-translate-y-px hover:shadow-lift"
          >
            <span
              className="flex h-10 w-10 flex-shrink-0 items-center justify-center rounded-full"
              style={{ backgroundColor: `${klass?.color || "#888888"}22`, color: klass?.color || undefined }}
            >
              <AudioLines size={18} />
            </span>
            <span className="min-w-0 flex-1">
              <span className="block truncate font-semibold text-ink">{r.title || "Untitled recording"}</span>
              <span className="block truncate text-xs text-ink/55">
                {[formatShortDate(r.date), showClass && (klass ? klass.name : "No class"), formatDuration(r.duration_sec),
                  r.parts_count > 1 && `${r.parts_count} parts`, r.kind !== "lecture" && (r.kind === "review" ? "Review" : "Other")]
                  .filter(Boolean).join(" · ")}
              </span>
              <span className="mt-1 block sm:hidden"><StatusPill status={r.status} progress={r.progress} /></span>
            </span>
            {r.summary_status === "done" && <Star size={14} className="text-accent" aria-label="Has a summary" />}
            <span className="hidden sm:inline"><StatusPill status={r.status} progress={r.progress} /></span>
            <ChevronRight size={16} className="flex-shrink-0 text-ink/35 transition group-hover:translate-x-0.5" />
          </Link>
        );
      })}
    </div>
  );
}
