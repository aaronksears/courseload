import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate, useParams } from "react-router-dom";
import { ArrowLeft, AudioLines, NotebookPen, ZoomIn, ZoomOut } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { formatLongDate } from "../lib/recordingDates";
import { lectureUrl } from "../lib/terms";
import { pageName } from "../lib/handwriting";
import { openLectureNote } from "../lib/noteApi";
import HandSheet from "../components/HandSheet";
import { useBackdrop } from "../lib/backdrop";

const ZOOMS = [1, 1.5, 2, 3];

// A page written on the iPad, to read.
export default function Handwriting() {
  const { pageId } = useParams();
  const navigate = useNavigate();
  const { allClasses } = useData();
  const [page, setPage] = useState(undefined); // undefined = looking, null = not there
  const [error, setError] = useState(null);
  const [zoom, setZoom] = useState(0);
  const klass = allClasses.find((c) => c.id === page?.class_id);
  useBackdrop([klass]);

  const load = useCallback(() => {
    api.get("/drawings").then((r) => { setPage(r.data.drawings.find((d) => d.id === pageId) || null); setError(null); })
      .catch(() => setError("Couldn't open this page. Check your connection."));
  }, [pageId]);
  // New writing shows up when you come back to this page.
  useEffect(() => {
    setPage(undefined);
    load();
    window.addEventListener("focus", load);
    return () => window.removeEventListener("focus", load);
  }, [load]);

  if (page === null) return <div className="page page-narrow py-16 text-center text-quiet">Page not found. <Link to="/notes" className="text-accent underline">All notes</Link></div>;
  if (!page) return <div className="page page-narrow py-16 text-center text-sm text-quiet">{error || "Loading…"}</div>;

  const color = klass?.color || "rgb(var(--accent))";
  const lecture = page.kind === "lecture" && page.class_id;
  const typed = () => openLectureNote(page.class_id, page.date).then((n) => navigate(`/notes/${n.id}`)).catch(() => setError("Couldn't open that note. Check your connection."));

  return (
    <div className="page space-y-6 py-8">
      <button onClick={() => navigate(klass ? `/classes/${klass.id}?tab=lectures` : "/notes")} className="back-link">
        <ArrowLeft size={16} /> {klass ? klass.name : "All notes"}
      </button>
      <div className="card overflow-hidden">
        <div className="detail-strip" style={{ backgroundColor: color }} />
        <div className="p-6">
          <div className="flex items-start gap-3">
            <div className="min-w-0 flex-1">
              <div className="detail-eyebrow" style={{ color }}>{[klass?.name || "General", "Handwritten"].join(" · ")}</div>
              <h1 className="detail-title !leading-[1.3] [[data-layout=touch]_&]:!text-3xl">{pageName(page)}</h1>
            </div>
            <button className="icon-btn" disabled={zoom === 0} onClick={() => setZoom(zoom - 1)} aria-label="Zoom out" title="Zoom out"><ZoomOut size={17} /></button>
            <button className="icon-btn" disabled={zoom === ZOOMS.length - 1} onClick={() => setZoom(zoom + 1)} aria-label="Zoom in" title="Zoom in"><ZoomIn size={17} /></button>
          </div>
          <div className="detail-meta mt-2">
            <span>{formatLongDate(page.date)}</span>
            {lecture && <Link to={lectureUrl(page.class_id, page.date)} className="inline-flex items-center gap-1.5 font-semibold text-accent hover:underline"><AudioLines size={14} /> Lecture page</Link>}
            {lecture && <button type="button" onClick={typed} className="inline-flex items-center gap-1.5 font-semibold text-accent hover:underline"><NotebookPen size={14} /> Typed notes</button>}
          </div>
        </div>
        {error && <p className="alert-error mx-6 mb-4">{error}</p>}
        <div className="border-t border-line"><HandSheet drawing={page} zoom={ZOOMS[zoom]} /></div>
      </div>
    </div>
  );
}
