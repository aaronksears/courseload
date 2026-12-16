import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Upload, Search, Mic } from "lucide-react";
import { inMacApp } from "../lib/macApp";
import { useData } from "../context/DataContext";
import RecordingList from "../components/RecordingList";
import UploadRecording from "../components/UploadRecording";

// Every recording, newest first, following the semester picker in the top bar.
export default function Recordings() {
  const { classes, semesterFilter } = useData();
  const navigate = useNavigate();
  const [classId, setClassId] = useState("");
  const [text, setText] = useState("");
  const [uploadOpen, setUploadOpen] = useState(false);
  const [reloadKey, setReloadKey] = useState(0);

  const visibleIds = useMemo(() => new Set(classes.map((c) => c.id)), [classes]);
  const filter = (r) => {
    if (classId) return r.class_id === classId;
    if (r.class_id && semesterFilter !== "all" && !visibleIds.has(r.class_id)) return false;
    const q = text.trim().toLowerCase();
    return !q || (r.title || "").toLowerCase().includes(q);
  };

  return (
    <div className="page max-w-4xl space-y-6 py-8">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="eyebrow">Lectures and sessions</p>
          <h1 className="font-display text-4xl leading-tight text-ink">Recordings</h1>
        </div>
        <div className="flex flex-wrap gap-2">
          {inMacApp() && (
            <button className="btn-primary" onClick={() => navigate("/record")}>
              <Mic size={16} /> Record
            </button>
          )}
          <button className={inMacApp() ? "btn-ghost" : "btn-primary"} onClick={() => setUploadOpen(true)}>
            <Upload size={16} /> Upload recording
          </button>
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-3">
        <select className="input !w-auto" value={classId} onChange={(e) => setClassId(e.target.value)}>
          <option value="">All classes</option>
          {classes.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
        </select>
        <label className="relative min-w-[14rem] flex-1">
          <Search size={15} className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-ink/40" />
          <input className="input !pl-9" placeholder="Filter by title" value={text} onChange={(e) => setText(e.target.value)} />
        </label>
      </div>

      <RecordingList
        filter={filter}
        reloadKey={reloadKey}
        emptyText="No recordings yet. Record a lecture in the CourseLoad Mac app, or upload a Voice Memo."
      />

      <UploadRecording
        open={uploadOpen}
        onClose={() => setUploadOpen(false)}
        defaultClassId={classId || undefined}
        onDone={(id) => { setReloadKey((k) => k + 1); navigate(`/recordings/${id}`); }}
      />
    </div>
  );
}
