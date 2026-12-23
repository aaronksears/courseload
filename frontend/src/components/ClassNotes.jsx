import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { NotebookPen, Plus } from "lucide-react";
import api from "../lib/api";
import { newNote } from "../lib/noteApi";
import NoteList from "./NoteList";

// Notes on a class page: one for each lecture, and any others.
export default function ClassNotes({ klass }) {
  const navigate = useNavigate();
  const [notes, setNotes] = useState(null);
  const [error, setError] = useState(null);

  const load = useCallback(() => {
    api.get("/notes", { params: { class_id: klass.id } }).then((r) => { setNotes(r.data.notes); setError(null); }).catch(() => setError("Couldn't load your notes."));
  }, [klass.id, klass.term, klass.meeting_days]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    load();
    window.addEventListener("focus", load);
    return () => window.removeEventListener("focus", load);
  }, [load]);

  const add = () => newNote({ class_id: klass.id }).then((n) => navigate(`/notes/${n.id}`, { state: { fresh: true } })).catch(() => setError("Couldn't make a note. Check your connection."));

  return (
    <section className="card p-6">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="flex items-center gap-2 font-display text-xl text-ink"><NotebookPen size={17} /> Notes</h2>
          <p className="text-sm text-ink/55">Yours alone. <Link to="/notes" className="font-semibold text-accent hover:underline">All notes</Link></p>
        </div>
        <button type="button" className="btn-primary" onClick={add}><Plus size={16} /> New note</button>
      </div>
      {error && <p className="alert-error mb-3">{error}</p>}
      {notes === null ? (!error && <p className="text-sm text-ink/50">Loading…</p>) : (
        <NoteList notes={notes} empty={klass.archived ? "No notes for this class." : "No notes yet. Set the semester's dates and this class's meeting days to get one for each lecture, or make your own."} />
      )}
    </section>
  );
}
