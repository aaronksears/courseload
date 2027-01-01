import { useEffect, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router-dom";
import { ArrowLeft, AudioLines, Signature, Trash2 } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { formatLongDate } from "../lib/recordingDates";
import { lectureUrl } from "../lib/terms";
import { noteTitle } from "../lib/notes";
import { drawnFor } from "../lib/handwriting";
import NoteEditor from "../components/NoteEditor";
import { useBackdrop } from "../lib/backdrop";

// One note on its own page: its name, where it's kept, and its text.
export default function Note() {
  const { noteId } = useParams();
  const { state } = useLocation();
  const navigate = useNavigate();
  const { allClasses } = useData();
  const [note, setNote] = useState(null);
  useBackdrop([allClasses.find((c) => c.id === note?.class_id)]);
  const [missing, setMissing] = useState(null);
  const [title, setTitle] = useState("");
  const [asking, setAsking] = useState(false);
  const [error, setError] = useState(null);
  const typing = useRef(false);
  const [drawn, setDrawn] = useState(null);
  const lectureOn = note?.kind === "lecture" && note.class_id ? note.date : null;
  useEffect(() => {
    let live = true;
    setDrawn(null);
    if (lectureOn) api.get("/drawings", { params: { class_id: note.class_id } }).then((r) => live && setDrawn(drawnFor(r.data.drawings, note.class_id, lectureOn))).catch(() => {});
    return () => { live = false; };
  }, [note?.class_id, lectureOn]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    let live = true;
    setNote(null);
    setMissing(null);
    api.get(`/notes/${noteId}`).then((r) => { if (live) { setNote(r.data); setTitle(noteTitle(r.data)); } })
      .catch((err) => live && setMissing(err?.response?.status === 404 ? "Note not found." : "Couldn't open this note. Check your connection."));
    return () => { live = false; };
  }, [noteId]);

  // A clash moves the typing to the other copy, so `note` can become a different note than the address says.
  const onNote = (n) => {
    setNote((old) => ({ ...old, ...n }));
    if (!typing.current) setTitle(noteTitle(n));
  };

  const patch = async (body) => {
    setError(null);
    try {
      const r = await api.patch(`/notes/${note.id}`, body);
      onNote(r.data.note);
    } catch (err) {
      setTitle(noteTitle(note));
      setError(err?.response?.data?.detail || "Couldn't change that. Check your connection.");
    }
  };

  const rename = () => {
    typing.current = false;
    if (title.trim() && title.trim() !== noteTitle(note)) patch({ title: title.trim() });
    else setTitle(noteTitle(note));
  };

  const remove = async () => {
    try {
      await api.delete(`/notes/${note.id}`);
      navigate(note.class_id ? `/classes/${note.class_id}?tab=lectures` : "/notes");
    } catch {
      setError("Couldn't delete it. Check your connection.");
    }
  };

  if (missing) return <div className="page page-narrow py-16 text-center text-quiet">{missing} <Link to="/notes" className="text-accent underline">All notes</Link></div>;
  if (!note) return <div className="page page-narrow py-16 text-center text-sm text-quiet">Loading…</div>;

  const klass = allClasses.find((c) => c.id === note.class_id);
  const color = klass?.color || "rgb(var(--accent))";
  const lecture = note.kind === "lecture" && note.class_id;

  return (
    <div className="page page-narrow space-y-6 py-8">
      <button onClick={() => navigate(klass ? `/classes/${klass.id}?tab=lectures` : "/notes")} className="back-link">
        <ArrowLeft size={16} /> {klass ? klass.name : "All notes"}
      </button>

      <div className="card">
        <div className="detail-strip" style={{ backgroundColor: color }} />
        <div className="p-6">
          <div className="flex items-start gap-3">
            <div className="min-w-0 flex-1">
              <div className="detail-eyebrow" style={{ color }}>
                {[klass?.name || "General", lecture ? (note.number ? `Lecture ${note.number}` : "Not on the schedule") : note.term].filter(Boolean).join(" · ")}
              </div>
              <input
                className="detail-title !leading-[1.3] [[data-layout=touch]_&]:!text-3xl -mx-2 w-[calc(100%+1rem)] rounded-lg border border-transparent bg-transparent px-2 outline-none transition hover:border-line focus:border-accent/60"
                aria-label="Note name"
                value={title}
                autoFocus={Boolean(state?.fresh)}
                onFocus={(e) => { typing.current = true; if (state?.fresh) e.target.select(); }}
                onChange={(e) => setTitle(e.target.value)}
                onBlur={rename}
                onKeyDown={(e) => {
                  if (e.key === "Enter") { e.preventDefault(); e.target.blur(); document.querySelector("[role='textbox'][aria-label='Note']")?.focus(); }
                  if (e.key === "Escape") setTitle(noteTitle(note));
                }}
              />
            </div>
            <button className="icon-btn hover:!text-danger" onClick={() => setAsking(true)} aria-label="Delete note" title="Delete note"><Trash2 size={17} /></button>
          </div>
          <div className="detail-meta mt-2">
            <span>{formatLongDate(note.date)}</span>
            {drawn && <Link to={`/handwriting/${drawn.id}`} className="inline-flex items-center gap-1.5 font-semibold text-accent hover:underline"><Signature size={14} /> Handwriting</Link>}
            {lecture ? (
              <Link to={lectureUrl(note.class_id, note.date)} className="inline-flex items-center gap-1.5 font-semibold text-accent hover:underline"><AudioLines size={14} /> Lecture page</Link>
            ) : (
              <label className="inline-flex items-center gap-1.5">
                Kept in
                <select className="select-pill !h-8" value={note.class_id || ""}
                  onChange={(e) => patch(e.target.value ? { class_id: e.target.value } : { class_id: null, term: note.term })}>
                  <option value="">General</option>
                  {allClasses.filter((c) => c.id === note.class_id || c.term === note.term || !c.archived).map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                </select>
              </label>
            )}
          </div>
        </div>
        {asking && (
          <div className="flex flex-wrap items-center gap-3 border-t border-line bg-danger/5 px-6 py-3 text-sm">
            <span className="text-danger">Delete this note, here and in Obsidian? You can get it back for 30 days.</span>
            <span className="ml-auto flex gap-2">
              <button className="btn-danger !py-1.5" onClick={remove}>Delete</button>
              <button className="btn-ghost !py-1.5" onClick={() => setAsking(false)}>Cancel</button>
            </span>
          </div>
        )}
        {error && <p className="alert-error mx-6 mb-4">{error}</p>}
        <div className="border-t border-line px-6 pb-10 pt-4 sm:px-8">
          <NoteEditor key={noteId} note={note} onNote={onNote} minHeight="45vh" stick />
        </div>
      </div>
    </div>
  );
}
