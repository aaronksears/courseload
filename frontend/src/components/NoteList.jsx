import { useState } from "react";
import { Link } from "react-router-dom";
import { CalendarCheck2, FileText } from "lucide-react";
import { formatShortDate } from "../lib/recordingDates";
import { localISODate } from "../lib/recordings";
import { noteTitle, splitNotes } from "../lib/notes";

function Row({ n, next }) {
  const Icon = n.kind === "lecture" ? CalendarCheck2 : FileText;
  const folder = n.kind === "lecture" ? "" : n.path.split("/").slice(0, -1).join(" / ").replace(/^General( \/ )?/, "");
  const about = [
    n.kind === "lecture" ? "" : folder,
    n.kind === "lecture" && !n.scheduled ? "Not on the schedule" : "",
    n.date === next && !n.written ? (n.date === localISODate(new Date()) ? "Today" : "Next class") : "",
  ].filter(Boolean).join(" · ");
  return (
    <li>
      <Link to={`/notes/${n.id}`} className="-mx-3 flex min-h-[3.25rem] items-start gap-3 rounded-lg px-3 py-2.5 transition hover:bg-wash/70">
        <Icon size={16} className={`mt-0.5 flex-shrink-0 ${n.written ? "text-accent" : "text-ink/30"}`} />
        <span className="min-w-0 flex-1">
          <span className="flex items-baseline justify-between gap-3">
            <span className={`truncate text-sm font-semibold ${n.written ? "text-ink" : "text-ink/55"}`}>{noteTitle(n)}</span>
            <span className="flex-shrink-0 text-xs tabular-nums text-ink/50">{formatShortDate(n.date)}</span>
          </span>
          {(about || n.preview) && (
            <span className="block truncate text-xs text-ink/55">{[about, n.preview].filter(Boolean).join(" · ")}</span>
          )}
          {!about && !n.preview && <span className="block text-xs text-ink/40">{n.written ? "" : "Blank"}</span>}
        </span>
      </Link>
    </li>
  );
}

// One class's notes (or a semester's General ones): your own, then one per lecture.
export default function NoteList({ notes, empty }) {
  const [all, setAll] = useState(false);
  const { own, lectures, blank, next } = splitNotes(notes, localISODate(new Date()), all);
  if (!notes.length) return <p className="text-sm text-ink/55">{empty}</p>;
  return (
    <div className="space-y-4">
      {own.length > 0 && <ul className="divide-y divide-line/70">{own.map((n) => <Row key={n.id} n={n} />)}</ul>}
      {(lectures.length > 0 || blank > 0) && (
        <div>
          <h3 className="label !mb-1">Lecture notes</h3>
          <ul className="divide-y divide-line/70">{lectures.map((n) => <Row key={n.id} n={n} next={next} />)}</ul>
          {blank > 0 && (
            <button type="button" className="mt-1 py-2 text-sm font-semibold text-accent hover:underline" onClick={() => setAll((v) => !v)}>
              {all ? "Hide blank ones" : `Show ${blank} blank one${blank === 1 ? "" : "s"}`}
            </button>
          )}
        </div>
      )}
    </div>
  );
}
