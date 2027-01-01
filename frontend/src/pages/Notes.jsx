import { useCallback, useEffect, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { NotebookPen, Plus, RotateCcw, Trash2 } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { newNote } from "../lib/noteApi";
import { groupByClass, noteTitle } from "../lib/notes";
import NoteList from "../components/NoteList";
import PageHeader from "../components/PageHeader";
import { useBackdrop } from "../lib/backdrop";

const NO_TERM = "No semester";

// Every note, one semester at a time.
export default function Notes() {
  const navigate = useNavigate();
  const { allClasses } = useData();
  useBackdrop(allClasses.filter((c) => !c.archived));
  const [data, setData] = useState(null);
  const [drawings, setDrawings] = useState([]);
  const [term, setTerm] = useState(null);
  const [deleted, setDeleted] = useState(null);
  const [error, setError] = useState(null);

  const load = useCallback(() => {
    api.get("/notes").then((r) => {
      setData(r.data);
      setTerm((t) => t ?? r.data.current_term);
      setError(null);
    }).catch(() => setError("Couldn't load your notes."));
    api.get("/drawings").then((r) => setDrawings(r.data.drawings)).catch(() => {});
  }, []);
  useEffect(() => {
    load();
    window.addEventListener("focus", load);
    return () => window.removeEventListener("focus", load);
  }, [load]);

  const terms = useMemo(() => {
    const names = new Set((data?.folders || []).filter((f) => f.kind === "term").map((f) => f.term));
    if (term !== null) names.add(term);
    return [...names];
  }, [data, term]);
  const groups = useMemo(() => (data ? groupByClass(data.notes, allClasses, term, drawings) : []), [data, allClasses, term, drawings]);

  const add = (classId) => newNote(classId ? { class_id: classId } : { term })
    .then((n) => navigate(`/notes/${n.id}`, { state: { fresh: true } }))
    .catch(() => setError("Couldn't make a note. Check your connection."));

  const showDeleted = () => (deleted ? setDeleted(null)
    : api.get("/notes", { params: { deleted: true } }).then((r) => setDeleted(r.data.notes)).catch(() => setError("Couldn't load deleted notes.")));
  const restore = (n) => api.post(`/notes/${n.id}/restore`).then(() => { setDeleted((d) => d.filter((x) => x.id !== n.id)); load(); }).catch(() => setError("Couldn't restore it."));

  return (
    <div className="page page-narrow space-y-6 py-8">
      <PageHeader title="Notes">
        {terms.length > 1 && (
          <select className="input !w-auto" aria-label="Semester" value={term ?? ""} onChange={(e) => setTerm(e.target.value)}>
            {terms.map((t) => <option key={t} value={t}>{t || NO_TERM}</option>)}
          </select>
        )}
        <button type="button" className="btn-primary" onClick={() => add(null)} disabled={!data}><Plus size={16} /> New note</button>
      </PageHeader>
      {error && <p className="alert-error">{error}</p>}
      {!data && !error && <p className="py-8 text-center text-sm text-quiet">Loading…</p>}

      {data && groups.length === 0 && (
        <div className="card p-8 text-center text-sm text-quiet">
          <NotebookPen size={22} className="mx-auto mb-2 text-ink/40" />
          No notes yet. Add a class with its meeting days, and set the semester's dates, to get a note for each lecture.
        </div>
      )}
      {groups.map(({ classId, notes, drawings: pages }) => {
        const klass = allClasses.find((c) => c.id === classId);
        return (
          <section key={classId || "general"} className="card overflow-hidden">
            <div className="h-1.5" style={{ backgroundColor: klass?.color || "rgb(var(--ink) / 0.15)" }} />
            <div className="p-6">
              <div className="mb-3 flex items-center justify-between gap-3">
                <h2 className="min-w-0 truncate font-display text-xl text-ink">
                  {klass ? <Link to={`/classes/${classId}?tab=lectures`} className="hover:text-accent">{klass.name}</Link> : "General"}
                </h2>
                <button type="button" className="icon-btn" onClick={() => add(classId)} aria-label={`New note in ${klass?.name || "General"}`} title={`New note in ${klass?.name || "General"}`}><Plus size={18} /></button>
              </div>
              <NoteList notes={notes} drawings={pages} empty="No notes yet." />
            </div>
          </section>
        );
      })}

      {data && (
        <div>
          <button type="button" className="inline-flex items-center gap-1.5 py-2 text-sm font-semibold text-quiet hover:text-ink" onClick={showDeleted}>
            <Trash2 size={14} /> {deleted ? "Hide recently deleted" : "Recently deleted"}
          </button>
          {deleted && (
            <div className="card mt-2 p-6">
              {deleted.length === 0 ? <p className="text-sm text-quiet">Nothing deleted in the last 30 days.</p> : (
                <ul className="divide-y divide-line/70">
                  {deleted.map((n) => (
                    <li key={n.id} className="flex items-center gap-3 py-2.5">
                      <span className="min-w-0 flex-1">
                        <span className="block truncate text-sm font-semibold text-ink">{noteTitle(n)}</span>
                        <span className="block truncate text-xs text-quiet">{[allClasses.find((c) => c.id === n.class_id)?.name || "General", n.preview].filter(Boolean).join(" · ")}</span>
                      </span>
                      <button type="button" className="btn-ghost !px-3.5 !py-1.5 text-sm" onClick={() => restore(n)}><RotateCcw size={14} /> Restore</button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
