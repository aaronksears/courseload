import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Maximize2, NotebookPen } from "lucide-react";
import api from "../lib/api";
import { openLectureNote } from "../lib/noteApi";
import NoteEditor from "./NoteEditor";

// Your notes for one lecture, on that lecture's page. Nothing is made until you ask for it.
export default function LectureNote({ classId, date }) {
  const [note, setNote] = useState(undefined); // undefined = looking, null = none yet
  const [fresh, setFresh] = useState(false);
  const [error, setError] = useState(null);

  useEffect(() => {
    let live = true;
    setNote(undefined);
    setFresh(false);
    api.get("/notes", { params: { class_id: classId, date } })
      .then(async (r) => {
        const n = r.data.notes.find((x) => x.kind === "lecture");
        const full = n ? (await api.get(`/notes/${n.id}`)).data : null;
        if (live) setNote(full);
      })
      .catch(() => live && setError("Couldn't load your notes."));
    return () => { live = false; };
  }, [classId, date]);

  const start = () => openLectureNote(classId, date).then((n) => { setFresh(true); setNote(n); }).catch(() => setError("Couldn't make a note. Check your connection."));

  return (
    <section className="card p-6">
      <div className="mb-3 flex items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink"><NotebookPen size={17} /> My notes</h2>
        {note && <Link to={`/notes/${note.id}`} className="icon-btn" aria-label="Open the note on its own page" title="Open the note on its own page"><Maximize2 size={16} /></Link>}
      </div>
      {error && <p className="alert-error">{error}</p>}
      {note === undefined && !error && <p className="text-sm text-ink/50">Loading…</p>}
      {note === null && (
        <button type="button" className="btn-ghost" onClick={start}><NotebookPen size={15} /> Write notes for this lecture</button>
      )}
      {note && <NoteEditor key={note.id} note={note} minHeight="9rem" autoFocus={fresh} />}
    </section>
  );
}
