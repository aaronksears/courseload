import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router-dom";
import { FileText, Mic, Plus, Upload } from "lucide-react";
import api from "../lib/api";
import { canRecord, openRecorder } from "../lib/androidApp";
import { newNote } from "../lib/noteApi";
import LectureSchedule from "./LectureSchedule";
import NoteList from "./NoteList";
import UploadRecording from "./UploadRecording";

// A class's lectures, each with its recording and your notes, then notes that aren't for one lecture.
export default function ClassLectures({ klass }) {
  const navigate = useNavigate();
  const [notes, setNotes] = useState(null);
  const [drawings, setDrawings] = useState([]);
  const [error, setError] = useState(null);
  const [uploadOpen, setUploadOpen] = useState(false);
  const [reloadKey, setReloadKey] = useState(0);

  const load = useCallback(() => {
    api.get("/notes", { params: { class_id: klass.id } }).then((r) => { setNotes(r.data.notes); setError(null); }).catch(() => setError("Couldn't load your notes."));
    api.get("/drawings", { params: { class_id: klass.id } }).then((r) => setDrawings(r.data.drawings)).catch(() => {});
  }, [klass.id, klass.term, klass.meeting_days]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    load();
    window.addEventListener("focus", load);
    return () => window.removeEventListener("focus", load);
  }, [load]);

  const add = () => newNote({ class_id: klass.id }).then((n) => navigate(`/notes/${n.id}`, { state: { fresh: true } })).catch(() => setError("Couldn't make a note. Check your connection."));
  const uploaded = (id) => { setReloadKey((k) => k + 1); navigate(`/recordings/${id}`); };
  const own = (notes || []).filter((n) => n.kind !== "lecture");

  return (
    <section className="space-y-4">
      {error && <p className="alert-error">{error}</p>}
      <LectureSchedule
        klass={klass}
        notes={notes}
        drawings={drawings}
        reloadKey={reloadKey}
        onUploaded={uploaded}
        onError={setError}
        actions={
          <div className="flex flex-wrap gap-2">
            {canRecord() && (
              <button onClick={() => openRecorder(navigate, { classId: klass.id })} className="btn-primary">
                <Mic size={16} /> Record
              </button>
            )}
            <button onClick={() => setUploadOpen(true)} className={canRecord() ? "btn-ghost" : "btn-primary"} title="Upload a recording for any day">
              <Upload size={16} /> Upload recording
            </button>
          </div>
        }
      />
      <div className="card p-6">
        <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
          <div>
            <h2 className="flex items-center gap-2 font-display text-xl text-ink"><FileText size={17} /> Other notes</h2>
            <p className="text-sm text-quiet">For this class, but not one lecture. <Link to="/notes" className="font-semibold text-accent hover:underline">All notes</Link></p>
          </div>
          <button type="button" className="btn-ghost" onClick={add}><Plus size={16} /> New note</button>
        </div>
        {notes === null ? (!error && <p className="text-sm text-quiet">Loading…</p>) : <NoteList notes={own} drawings={drawings.filter((d) => d.kind === "page")} empty="None yet. Use these for exam plans, formulas or anything else." />}
      </div>
      <UploadRecording open={uploadOpen} onClose={() => setUploadOpen(false)} defaultClassId={klass.id} onDone={uploaded} />
    </section>
  );
}
