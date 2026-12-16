import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { Mic, Pause, Play, Square, Star, Upload, Laptop } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { macRequest, useMacState } from "../lib/macApp";
import { KINDS, formatTimestamp, guessClassForTime, localISODate } from "../lib/recordings";
import { recordingTitle } from "../lib/lectures";
import { useTerms } from "../lib/terms";
import TranscriptionPanel from "../components/TranscriptionPanel";
import UploadRecording from "../components/UploadRecording";

// Record a lecture with the Mac's microphone. Only works inside the CourseLoad
// Mac app; in a browser it points to the app and to uploading a Voice Memo.
export default function Record() {
  const [notice, setNotice] = useState(null);
  const [marks, setMarks] = useState([]);
  const [saved, setSaved] = useState(null); // recording id just stopped
  const { available, state } = useMacState((type, data) => {
    if (type === "mark") setMarks((m) => [...m, data.at]);
    if (type === "notice") setNotice(data.text);
    if (type === "recorder" && data.stoppedRecordingId) setSaved(data.stoppedRecordingId);
  });
  const recorder = state?.recorder;
  const live = recorder && recorder.state !== "idle";

  if (!available) return <NotInApp />;

  return (
    <div className="page max-w-3xl space-y-6 py-8">
      <div>
        <p className="eyebrow">Lecture recorder</p>
        <h1 className="font-display text-4xl leading-tight text-ink">Record</h1>
      </div>
      {notice && (
        <p className="alert-success flex items-start justify-between gap-3">
          {notice}
          <button className="text-xs font-semibold" onClick={() => setNotice(null)}>Dismiss</button>
        </p>
      )}
      {!state ? (
        <p className="text-sm text-ink/50">Connecting to the recorder…</p>
      ) : live ? (
        <LiveRecorder recorder={recorder} marks={marks} />
      ) : (
        <StartForm
          saved={saved}
          onStarted={() => { setSaved(null); setMarks([]); setNotice(null); }}
        />
      )}
      <TranscriptionPanel state={state} />
    </div>
  );
}

function StartForm({ saved, onStarted }) {
  const { allClasses } = useData();
  const terms = useTerms();
  const classes = useMemo(() => allClasses.filter((c) => !c.archived), [allClasses]);
  const [params] = useSearchParams();
  const today = localISODate(new Date());
  const [classId, setClassId] = useState(() => params.get("class") || "");
  const [kind, setKind] = useState("lecture");
  const [title, setTitle] = useState(() => params.get("title") || "");
  const [titleTouched, setTitleTouched] = useState(() => !!params.get("title"));
  const [devices, setDevices] = useState([]);
  const [deviceId, setDeviceId] = useState("");
  const [sameDay, setSameDay] = useState([]);
  const [target, setTarget] = useState(() => params.get("recording") || "new");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const guessed = useRef(false);

  // Guess the class from the timetable once classes have loaded.
  useEffect(() => {
    if (guessed.current || !classes.length) return;
    guessed.current = true;
    if (!params.get("class")) setClassId(guessClassForTime(classes, new Date()) || "");
  }, [classes, params]);

  const titleFor = (cid, k) => {
    const c = allClasses.find((x) => x.id === cid);
    return recordingTitle(c, (terms || []).find((t) => t.name === c?.term), today, k);
  };
  useEffect(() => { if (!titleTouched) setTitle(titleFor(classId, kind)); }, [classId, kind, titleTouched, allClasses, terms]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    macRequest("devices").then(setDevices).catch(() => setDevices([]));
    macRequest("lastDevice").then((d) => d && setDeviceId(d)).catch(() => {});
  }, []);

  // Today's recordings for this class, to carry on one after a break.
  useEffect(() => {
    let live = true;
    api
      .get("/recordings", { params: { date_from: today, date_to: today, ...(classId ? { class_id: classId } : {}) } })
      .then((r) => live && setSameDay(r.data.filter((x) => (classId ? true : !x.class_id))))
      .catch(() => live && setSameDay([]));
    return () => { live = false; };
  }, [classId, today, saved]);

  useEffect(() => {
    if (target !== "new" && sameDay.length && !sameDay.some((r) => r.id === target)) setTarget("new");
  }, [sameDay, target]);

  const deviceKnown = devices.some((d) => d.id === deviceId);

  const start = async () => {
    setBusy(true);
    setError(null);
    let created = null;
    try {
      let recId = target !== "new" ? target : null;
      if (!recId) {
        const r = await api.post("/recordings", { class_id: classId || null, title: title.trim() || titleFor(classId, kind), kind, date: today });
        recId = created = r.data.id;
      }
      await macRequest("start", { recordingId: recId, deviceId: deviceKnown ? deviceId : undefined });
      onStarted();
    } catch (err) {
      // Don't leave an empty recording behind when the mic couldn't start.
      if (created) api.delete(`/recordings/${created}`).catch(() => {});
      setError(err?.response?.data?.detail || String(err?.message || err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="card space-y-5 p-6">
      {saved && (
        <p className="alert-success">
          Saved. It uploads in the background and is transcribed after that.{" "}
          <Link to={`/recordings/${saved}`} className="font-semibold underline">Open the recording</Link>
        </p>
      )}
      <div className="grid gap-4 sm:grid-cols-2">
        <div>
          <label className="label">Class</label>
          <select className="input" value={classId} onChange={(e) => setClassId(e.target.value)} disabled={busy}>
            <option value="">No class</option>
            {classes.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </div>
        <div>
          <label className="label">Microphone</label>
          <select className="input" value={deviceKnown ? deviceId : ""} onChange={(e) => setDeviceId(e.target.value)} disabled={busy}>
            <option value="">System default{devices.find((d) => d.isDefault) ? ` (${devices.find((d) => d.isDefault).name})` : ""}</option>
            {devices.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}
          </select>
        </div>
      </div>

      {sameDay.length > 0 && (
        <div>
          <label className="label">Record as</label>
          <div className="space-y-1.5">
            {sameDay.map((r) => (
              <label key={r.id} className="flex cursor-pointer items-center gap-2 text-sm text-ink">
                <input type="radio" name="target" checked={target === r.id} onChange={() => setTarget(r.id)} />
                Part {r.parts_count + 1} of “{r.title}”
              </label>
            ))}
            <label className="flex cursor-pointer items-center gap-2 text-sm text-ink">
              <input type="radio" name="target" checked={target === "new"} onChange={() => setTarget("new")} />
              A new recording
            </label>
          </div>
        </div>
      )}

      {target === "new" && (
        <div className="grid grid-cols-[1fr_auto] gap-3">
          <div>
            <label className="label">Title</label>
            <input className="input" value={title} onChange={(e) => { setTitle(e.target.value); setTitleTouched(true); }} disabled={busy} />
          </div>
          <div>
            <label className="label">Type</label>
            <select className="input" value={kind} onChange={(e) => setKind(e.target.value)} disabled={busy}>
              {KINDS.map((k) => <option key={k.value} value={k.value}>{k.label}</option>)}
            </select>
          </div>
        </div>
      )}

      {error && <p className="alert-error">{error}</p>}

      <div className="flex flex-col items-center gap-2 pt-2">
        <button
          onClick={start}
          disabled={busy}
          className="inline-flex h-20 w-20 items-center justify-center rounded-full bg-danger text-white shadow-card transition hover:scale-105 disabled:opacity-60"
          aria-label="Start recording"
        >
          <Mic size={30} />
        </button>
        <span className="text-sm font-semibold text-ink">{busy ? "Starting…" : "Start recording"}</span>
      </div>
    </div>
  );
}

function LevelMeter({ level, paused }) {
  const bars = 24;
  const lit = Math.round((paused ? 0 : level || 0) * bars);
  return (
    <div className="flex h-8 items-end gap-[3px]" aria-label="Microphone level">
      {Array.from({ length: bars }, (_, i) => (
        <span
          key={i}
          className={`w-2 rounded-sm transition-colors duration-100 ${i < lit ? (i > bars * 0.85 ? "bg-danger" : "bg-accent") : "bg-wash"}`}
          style={{ height: `${30 + (i / bars) * 70}%` }}
        />
      ))}
    </div>
  );
}

function LiveRecorder({ recorder, marks }) {
  const [rec, setRec] = useState(null);
  const [flash, setFlash] = useState(false);
  const paused = recorder.state === "paused";

  useEffect(() => {
    if (!recorder.recordingId) return;
    api.get(`/recordings/${recorder.recordingId}`).then((r) => setRec(r.data)).catch(() => {});
  }, [recorder.recordingId]);

  const mark = async () => {
    setFlash(true);
    setTimeout(() => setFlash(false), 600);
    await macRequest("mark").catch(() => {});
  };

  useEffect(() => {
    const onKey = (e) => {
      if (e.target.closest?.("input, textarea, select")) return;
      if (e.key === "m" || e.key === "M") { e.preventDefault(); mark(); }
      if (e.key === " ") { e.preventDefault(); macRequest(paused ? "resume" : "pause"); }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [paused]);

  const partNo = rec ? rec.parts.findIndex((p) => p.id === recorder.partId) + 1 : 0;

  return (
    <div className="card space-y-6 p-6">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0">
          <p className="flex items-center gap-2 text-sm font-semibold">
            <span className={`h-2.5 w-2.5 rounded-full ${paused ? "bg-ink/30" : "animate-pulse bg-danger"}`} />
            <span className={paused ? "text-ink/60" : "text-danger"}>{paused ? "Paused" : "Recording"}</span>
            {partNo > 1 && <span className="text-ink/50">· part {partNo}</span>}
          </p>
          {rec && (
            <Link to={`/recordings/${rec.id}`} className="mt-1 block truncate font-display text-xl text-ink hover:text-accent">
              {rec.title}
            </Link>
          )}
        </div>
        <p className="text-xs text-ink/50">{recorder.deviceName}</p>
      </div>

      <div className="flex flex-col items-center gap-4">
        <p className="font-display text-6xl tabular-nums text-ink">{formatTimestamp(recorder.elapsed)}</p>
        <LevelMeter level={recorder.level} paused={paused} />
      </div>

      <div className="flex flex-wrap items-center justify-center gap-3">
        <button className="btn-ghost" onClick={() => macRequest(paused ? "resume" : "pause")}>
          {paused ? <Play size={16} /> : <Pause size={16} />} {paused ? "Resume" : "Pause"}
        </button>
        <button
          className={`btn-primary transition ${flash ? "scale-105 !bg-bloom" : ""}`}
          onClick={mark}
          title="Marks the 30 seconds before now as important"
        >
          <Star size={16} /> Mark important
        </button>
        <button className="btn-danger" onClick={() => macRequest("stop")}>
          <Square size={15} /> Stop
        </button>
      </div>

      <p className="text-center text-xs text-ink/50">
        Mark important covers the 30 seconds before you tap it. From any app: ⌃⌥M marks, ⌃⌥P pauses.
        Recording carries on if you close this window.
      </p>

      {marks.length > 0 && (
        <div className="flex flex-wrap justify-center gap-2">
          {marks.map((t, i) => (
            <span key={i} className="inline-flex items-center gap-1 rounded-full bg-wash px-2.5 py-1 text-xs font-semibold text-ink/70">
              <Star size={11} className="text-accent" /> {formatTimestamp(Math.max(0, t - 30))}–{formatTimestamp(t)}
            </span>
          ))}
        </div>
      )}
    </div>
  );
}

function NotInApp() {
  const [open, setOpen] = useState(false);
  return (
    <div className="page max-w-2xl space-y-6 py-8">
      <div>
        <p className="eyebrow">Lecture recorder</p>
        <h1 className="font-display text-4xl leading-tight text-ink">Record</h1>
      </div>
      <div className="card space-y-4 p-6">
        <p className="flex items-center gap-2 font-semibold text-ink"><Laptop size={18} /> Recording happens in the CourseLoad Mac app</p>
        <p className="text-sm text-ink/65">
          Open CourseLoad on your MacBook to record. On this device you can record with Voice Memos and upload the file.
        </p>
        <button className="btn-primary" onClick={() => setOpen(true)}><Upload size={16} /> Upload a recording</button>
      </div>
      <UploadRecording open={open} onClose={() => setOpen(false)} onDone={(id) => (window.location.href = `/recordings/${id}`)} />
    </div>
  );
}
