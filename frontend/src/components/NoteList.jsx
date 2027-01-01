import { useState } from "react";
import { Link } from "react-router-dom";
import { CalendarCheck2, FileText, Signature } from "lucide-react";
import { formatShortDate } from "../lib/recordingDates";
import { localISODate } from "../lib/recordings";
import { noteTitle, splitNotes } from "../lib/notes";
import { drawnFor, firstLine, loosePages, pageName } from "../lib/handwriting";

function PageRow({ d }) {
  return (
    <li>
      <Link to={`/handwriting/${d.id}`} className="-mx-3 flex min-h-[3.25rem] items-start gap-3 rounded-lg px-3 py-2.5 row-link">
        <Signature size={16} className={`mt-0.5 flex-shrink-0 ${d.blank ? "text-ink/30" : "text-accent"}`} aria-label="Handwritten" />
        <span className="min-w-0 flex-1">
          <span className="flex items-baseline justify-between gap-3">
            <span className={`truncate text-sm font-semibold ${d.blank ? "text-quiet" : "text-ink"}`}>{pageName(d)}</span>
            <span className="flex-shrink-0 text-xs tabular-nums text-quiet">{formatShortDate(d.date)}</span>
          </span>
          <span className="block truncate text-xs text-quiet">{firstLine(d)}</span>
        </span>
      </Link>
    </li>
  );
}

// A lecture with a typed note and handwriting is one row; its note links to the other.
function Row({ n, next, drawn }) {
  const written = n.written || drawn;
  const Icon = n.kind === "lecture" ? CalendarCheck2 : FileText;
  const folder = n.kind === "lecture" ? "" : n.path.split("/").slice(0, -1).join(" / ").replace(/^General( \/ )?/, "");
  const about = [
    n.kind === "lecture" ? "" : folder,
    n.kind === "lecture" && !n.scheduled ? "Not on the schedule" : "",
    n.date === next && !written ? (n.date === localISODate(new Date()) ? "Today" : "Next class") : "",
    drawn ? (n.preview ? "Handwritten" : firstLine(drawn)) : "",
  ].filter(Boolean).join(" · ");
  return (
    <li>
      <Link to={drawn && !n.written ? `/handwriting/${drawn.id}` : `/notes/${n.id}`} className="-mx-3 flex min-h-[3.25rem] items-start gap-3 rounded-lg px-3 py-2.5 row-link">
        <Icon size={16} className={`mt-0.5 flex-shrink-0 ${written ? "text-accent" : "text-ink/30"}`} />
        <span className="min-w-0 flex-1">
          <span className="flex items-baseline justify-between gap-3">
            <span className={`truncate text-sm font-semibold ${written ? "text-ink" : "text-quiet"}`}>{noteTitle(n)}</span>
            <span className="flex-shrink-0 text-xs tabular-nums text-quiet">{formatShortDate(n.date)}</span>
          </span>
          {(about || n.preview) && (
            <span className="block truncate text-xs text-quiet">{[about, n.preview].filter(Boolean).join(" · ")}</span>
          )}
          {!about && !n.preview && <span className="block text-xs text-quiet">{n.written ? "" : "Blank"}</span>}
        </span>
      </Link>
    </li>
  );
}

// One class's notes (or a semester's General ones): your own, then one per lecture.
export default function NoteList({ notes, drawings = [], empty }) {
  const [all, setAll] = useState(false);
  const { own, lectures, blank, next } = splitNotes(notes, localISODate(new Date()), all, drawings);
  const pages = loosePages(drawings, notes).sort((a, b) => ((a.updated_at || "") < (b.updated_at || "") ? 1 : -1));
  if (!notes.length && !pages.length) return <p className="text-sm text-quiet">{empty}</p>;
  return (
    <div className="space-y-4">
      {(own.length > 0 || pages.length > 0) && <ul className="divide-y divide-line/70">{pages.map((d) => <PageRow key={d.id} d={d} />)}{own.map((n) => <Row key={n.id} n={n} />)}</ul>}
      {(lectures.length > 0 || blank > 0) && (
        <div>
          <h3 className="label !mb-1">Lecture notes</h3>
          <ul className="divide-y divide-line/70">{lectures.map((n) => <Row key={n.id} n={n} next={next} drawn={drawnFor(drawings, n.class_id, n.date)} />)}</ul>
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
