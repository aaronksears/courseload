import { useEffect, useMemo, useRef, useState } from "react";
import { FileAudio, Upload } from "lucide-react";
import Modal from "./Modal";
import api from "../lib/api";
import { useAuth } from "../context/AuthContext";
import { useData } from "../context/DataContext";
import { KINDS, formatDuration, guessClassForTime, localISODate } from "../lib/recordings";
import { readDuration, uploadAudioFile } from "../lib/recordingApi";
import { recordingTitle } from "../lib/lectures";
import { useTerms } from "../lib/terms";

const ACCEPT = "audio/*,video/*,.m4a,.mp3,.wav,.aac,.mov,.mp4,.caf,.ogg,.opus,.webm,.flac";

// Upload a Voice Memo or any audio/video file. Used from the Recordings page
// (makes a new recording, or adds to one from that day) and from a lecture
// page (`recordingId`: adds another part to that recording).
// `defaultDate` (with defaultClassId) is for uploading one scheduled lecture: no guessing.
export default function UploadRecording({ open, onClose, recordingId, defaultClassId, defaultDate, defaultTitle, onDone }) {
  const macOwner = useAuth().user?.mac_owner;
  const { allClasses } = useData();
  const terms = useTerms();
  const activeClasses = useMemo(() => allClasses.filter((c) => !c.archived || c.id === defaultClassId), [allClasses, defaultClassId]);
  const input = useRef(null);
  const [file, setFile] = useState(null);
  const [duration, setDuration] = useState(0);
  const [classId, setClassId] = useState(defaultClassId || "");
  const [date, setDate] = useState(localISODate(new Date()));
  const [title, setTitle] = useState("");
  const [kind, setKind] = useState("lecture");
  const [sameDay, setSameDay] = useState([]);
  const [target, setTarget] = useState("new");
  const [progress, setProgress] = useState(null);
  const [error, setError] = useState(null);
  const resume = useRef(null); // { recordingId, partId } after a failed upload

  useEffect(() => {
    if (!open) return;
    setFile(null);
    setDuration(0);
    setClassId(defaultClassId || "");
    setDate(defaultDate || localISODate(new Date()));
    setTitle(defaultTitle || "");
    setKind("lecture");
    setTarget("new");
    setProgress(null);
    setError(null);
    resume.current = null;
  }, [open, defaultClassId, defaultDate, defaultTitle]);

  const titleFor = (cid, k, d = date) => {
    const c = allClasses.find((x) => x.id === cid);
    return recordingTitle(c, (terms || []).find((t) => t.name === c?.term), d, k);
  };

  const pick = async (f) => {
    if (!f) return;
    setFile(f);
    setError(null);
    const when = new Date(f.lastModified || Date.now());
    const d = await readDuration(f);
    setDuration(d);
    if (recordingId) return;
    if (defaultDate) {
      if (!title) setTitle(defaultTitle || titleFor(defaultClassId, kind));
      return;
    }
    // Voice Memos are saved when recording stops, so match the class at the start.
    const started = new Date(when.getTime() - d * 1000);
    const guess = guessClassForTime(activeClasses, started) || defaultClassId || "";
    setClassId(guess);
    setDate(localISODate(started));
    setTitle(titleFor(guess, kind, localISODate(started)));
  };

  // Existing recordings for that class and day, so a second file can join them.
  useEffect(() => {
    if (!open || recordingId || !file) return;
    let live = true;
    api
      .get("/recordings", { params: { date_from: date, date_to: date, ...(classId ? { class_id: classId } : {}) } })
      .then((r) => live && setSameDay(r.data.filter((x) => (classId ? true : !x.class_id))))
      .catch(() => live && setSameDay([]));
    return () => { live = false; };
  }, [open, recordingId, file, classId, date]);

  useEffect(() => {
    if (target !== "new" && !sameDay.some((r) => r.id === target)) setTarget("new");
  }, [sameDay, target]);

  const submit = async (e) => {
    e.preventDefault();
    if (!file) return;
    setError(null);
    setProgress(0);
    try {
      let recId = resume.current?.recordingId || recordingId || (target !== "new" ? target : null);
      if (!recId) {
        const r = await api.post("/recordings", { class_id: classId || null, title: title.trim() || titleFor(classId, kind), kind, date });
        recId = r.data.id;
      }
      resume.current = { recordingId: recId, partId: resume.current?.partId };
      await uploadAudioFile(recId, file, {
        duration,
        partId: resume.current.partId,
        onPart: (pid) => (resume.current.partId = pid),
        onProgress: setProgress,
      });
      onDone?.(recId);
      onClose();
    } catch (err) {
      setProgress(null);
      setError(err?.response?.data?.detail || err.message || "Upload failed.");
    }
  };

  const busy = progress !== null;

  return (
    <Modal open={open} onClose={busy ? () => {} : onClose} title={recordingId ? "Add audio to this recording" : defaultDate && defaultTitle ? `Upload ${defaultTitle}` : "Upload a recording"}>
      <form onSubmit={submit} className="space-y-4">
        <input ref={input} type="file" accept={ACCEPT} className="hidden" onChange={(e) => pick(e.target.files?.[0])} />
        <button
          type="button"
          onClick={() => input.current?.click()}
          disabled={busy}
          className="flex w-full items-center gap-3 rounded-xl border border-dashed border-line bg-wash/40 px-4 py-4 text-left transition hover:border-accent/50"
        >
          <FileAudio size={22} className="flex-shrink-0 text-accent" />
          <span className="min-w-0">
            <span className="block truncate font-semibold text-ink">{file ? file.name : "Choose an audio or video file"}</span>
            <span className="block text-xs text-ink/55">
              {file ? [formatDuration(duration), `${(file.size / 1024 / 1024).toFixed(1)} MB`].filter(Boolean).join(" · ") : "Voice Memos (m4a), mp3, wav, mov, mp4 and more"}
            </span>
          </span>
        </button>

        {!recordingId && file && (
          <>
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="label">Class</label>
                <select className="input" value={classId} onChange={(e) => { setClassId(e.target.value); setTitle(titleFor(e.target.value, kind)); }} disabled={busy}>
                  <option value="">No class</option>
                  {activeClasses.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                </select>
              </div>
              <div>
                <label className="label">Date</label>
                <input type="date" className="input" value={date} onChange={(e) => setDate(e.target.value)} disabled={busy} required />
              </div>
            </div>
            {sameDay.length > 0 && (
              <div>
                <label className="label">Add to</label>
                <select className="input" value={target} onChange={(e) => setTarget(e.target.value)} disabled={busy}>
                  <option value="new">A new recording</option>
                  {sameDay.map((r) => (
                    <option key={r.id} value={r.id}>Part {r.parts_count + 1} of "{r.title}"</option>
                  ))}
                </select>
              </div>
            )}
            {target === "new" && (
              <div className="grid grid-cols-[1fr_auto] gap-3">
                <div>
                  <label className="label">Title</label>
                  <input className="input" value={title} onChange={(e) => setTitle(e.target.value)} disabled={busy} placeholder="Lecture title" />
                </div>
                <div>
                  <label className="label">Type</label>
                  <select className="input" value={kind} onChange={(e) => { setKind(e.target.value); if (!title || title === titleFor(classId, kind)) setTitle(titleFor(classId, e.target.value)); }} disabled={busy}>
                    {KINDS.map((k) => <option key={k.value} value={k.value}>{k.label}</option>)}
                  </select>
                </div>
              </div>
            )}
          </>
        )}

        {busy && (
          <div>
            <div className="h-2 overflow-hidden rounded-full bg-wash">
              <div className="h-full rounded-full bg-accent transition-[width]" style={{ width: `${Math.round(progress * 100)}%` }} />
            </div>
            <p className="mt-1.5 text-xs text-ink/55">Uploading… {Math.round(progress * 100)}%. Keep this page open.</p>
          </div>
        )}
        {error && <p className="alert-error">{error}</p>}

        <div className="flex justify-end gap-2">
          <button type="button" className="btn-ghost" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="submit" className="btn-primary" disabled={!file || busy}>
            <Upload size={16} /> {error && resume.current ? "Try again" : "Upload"}
          </button>
        </div>
        <p className="text-xs text-ink/50">It's transcribed on {macOwner ? `${macOwner}'s Mac` : "your Mac"} the next time the CourseLoad app is open there.</p>
      </form>
    </Modal>
  );
}
