import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router-dom";
import {
  ArrowLeft, Pencil, Plus, Download, Trash2, Star, X, Sparkles, RefreshCw, Loader2, AlertTriangle, Laptop, ChevronDown,
  Mic,
} from "lucide-react";
import api from "../lib/api";
import { useAuth } from "../context/AuthContext";
import { useData } from "../context/DataContext";
import Modal from "../components/Modal";
import LecturePlayer from "../components/LecturePlayer";
import TranscriptView from "../components/TranscriptView";
import UploadRecording from "../components/UploadRecording";
import { StatusPill } from "../components/RecordingList";
import { canRecord, openRecorder } from "../lib/androidApp";
import SummaryCard from "../components/SummaryCard";
import LectureNote from "../components/LectureNote";
import LectureTopics from "../components/LectureTopics";
import ExplainSelection from "../components/ExplainSelection";
import LecturePhotos from "../components/LecturePhotos";
import { KINDS, formatDuration, formatTimestamp, formatBytes } from "../lib/recordings";
import { formatLongDate } from "../lib/recordingDates";
import { useBackdrop } from "../lib/backdrop";

const BUSY = new Set(["recording", "waiting", "transcribing"]);

function EditDialog({ open, onClose, recording, onSave }) {
  const { allClasses } = useData();
  const [form, setForm] = useState(null);
  useEffect(() => {
    if (open) setForm({ title: recording.title, class_id: recording.class_id || "", date: recording.date, kind: recording.kind });
  }, [open, recording]);
  if (!form) return null;
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  return (
    <Modal open={open} onClose={onClose} title="Edit recording">
      <form
        className="space-y-4"
        onSubmit={async (e) => {
          e.preventDefault();
          await onSave({ ...form, class_id: form.class_id || null });
          onClose();
        }}
      >
        <div>
          <label className="label">Title</label>
          <input className="input" value={form.title} onChange={set("title")} />
        </div>
        <div className="grid grid-cols-2 gap-3">
          <div>
            <label className="label">Class</label>
            <select className="input" value={form.class_id} onChange={set("class_id")}>
              <option value="">No class</option>
              {allClasses.map((c) => <option key={c.id} value={c.id}>{c.name}{c.archived ? " (archived)" : ""}</option>)}
            </select>
          </div>
          <div>
            <label className="label">Date</label>
            <input type="date" className="input" value={form.date} onChange={set("date")} required />
          </div>
        </div>
        <div>
          <label className="label">Type</label>
          <select className="input" value={form.kind} onChange={set("kind")}>
            {KINDS.map((k) => <option key={k.value} value={k.value}>{k.label}</option>)}
          </select>
        </div>
        <div className="flex justify-end gap-2">
          <button type="button" className="btn-ghost" onClick={onClose}>Cancel</button>
          <button type="submit" className="btn-primary">Save</button>
        </div>
      </form>
    </Modal>
  );
}

function DownloadMenu({ recording }) {
  const [open, setOpen] = useState(false);
  const ref = useRef(null);
  useEffect(() => {
    if (!open) return;
    const close = (e) => !ref.current?.contains(e.target) && setOpen(false);
    window.addEventListener("mousedown", close);
    return () => window.removeEventListener("mousedown", close);
  }, [open]);
  const hasLines = recording.parts.some((p) => p.lines?.length);
  const audioParts = recording.parts.filter((p) => !p.audio_deleted_at && p.status !== "recording");
  const item = "flex w-full items-center gap-2 rounded-lg px-3 py-2 text-left text-sm text-ink/80 hover:bg-wash hover:text-ink";
  const off = "pointer-events-none opacity-40";
  return (
    <div ref={ref} className="relative">
      <button className="btn-ghost" onClick={() => setOpen((o) => !o)} aria-expanded={open}>
        <Download size={16} /> Download <ChevronDown size={14} />
      </button>
      {open && (
        <div className="absolute left-0 z-40 mt-2 w-64 sm:left-auto sm:right-0 rounded-xl border border-line bg-surface p-1.5 shadow-lift" onClick={() => setOpen(false)}>
          {audioParts.map((p, i) => (
            <a key={p.id} className={item} href={`/api/parts/${p.id}/audio?download=1`}>
              Audio{audioParts.length > 1 ? `, part ${i + 1}` : ""} <span className="ml-auto text-xs text-ink/45">{p.ext} · {formatBytes(p.size)}</span>
            </a>
          ))}
          {!audioParts.length && <span className={`${item} ${off}`}>Audio (deleted)</span>}
          <a className={`${item} ${hasLines ? "" : off}`} href={`/api/recordings/${recording.id}/transcript.txt`}>
            Transcript <span className="ml-auto text-xs text-ink/45">text</span>
          </a>
          <a className={`${item} ${hasLines ? "" : off}`} href={`/api/recordings/${recording.id}/transcript.srt`}>
            Transcript <span className="ml-auto text-xs text-ink/45">subtitles (.srt)</span>
          </a>
          <a className={`${item} ${recording.summary_md ? "" : off}`} href={`/api/recordings/${recording.id}/summary.md`}>
            Summary <span className="ml-auto text-xs text-ink/45">Markdown</span>
          </a>
        </div>
      )}
    </div>
  );
}

function PartStatus({ part, index, count, onRetry, onDelete }) {
  const [sure, setSure] = useState(false);
  const fixed = (part.lines || []).filter((l) => l.original).length; // lines corrected by hand
  const label = count > 1 ? `Part ${index + 1}` : "Audio";
  return (
    <div className="flex flex-wrap items-center gap-x-3 gap-y-1 px-4 py-3 text-sm">
      <span className="font-semibold text-ink">{label}</span>
      <span className="text-ink/55">
        {[formatDuration(part.duration_sec), part.original_name, part.audio_deleted_at && "audio deleted"].filter(Boolean).join(" · ")}
      </span>
      <span className="ml-auto flex items-center gap-2">
        <StatusPill status={part.status} progress={part.progress} />
        {(part.status === "failed" || part.status === "transcribed") && !part.audio_deleted_at && (
          <button className="icon-btn !h-8 !w-8" onClick={() => (fixed ? setSure(true) : onRetry(part))} title={part.status === "failed" ? "Try again" : "Transcribe again"}>
            <RefreshCw size={15} />
          </button>
        )}
        {count > 1 && (
          <button className="icon-btn !h-8 !w-8 hover:!text-danger" onClick={() => onDelete(part)} title="Delete this part">
            <Trash2 size={15} />
          </button>
        )}
      </span>
      {sure && (
        <div className="flex w-full flex-wrap items-center gap-2 text-sm text-danger">
          Transcribing again replaces the {fixed === 1 ? "line" : `${fixed} lines`} you corrected.
          <button className="btn-danger !py-1" onClick={() => { setSure(false); onRetry(part); }}>Transcribe again</button>
          <button className="btn-ghost !py-1" onClick={() => setSure(false)}>Cancel</button>
        </div>
      )}
      {part.status === "failed" && part.error && <p className="w-full text-xs text-danger">{part.error}</p>}
    </div>
  );
}

function TranscriptPlaceholder({ recording }) {
  // In a family group, the owner's Mac does it.
  const owner = useAuth().user?.mac_owner;
  const mac = owner ? `${owner}'s Mac` : "your Mac";
  const s = recording.status;
  const busy = recording.parts.find((p) => p.status === "transcribing");
  if (s === "empty" || s === "recording") {
    return <p className="text-sm text-ink/55">The audio is still uploading. The transcript appears here once it's transcribed.</p>;
  }
  if (busy) {
    return (
      <p className="flex items-center gap-2 text-sm text-ink/60">
        <Loader2 size={16} className="animate-spin" /> Transcribing on {mac}… {busy.progress ? `${busy.progress}%` : ""}
      </p>
    );
  }
  if (s === "waiting") {
    return (
      <p className="flex items-start gap-2 text-sm text-ink/60">
        <Laptop size={16} className="mt-0.5 flex-shrink-0" />
        Waiting for {mac}. It's transcribed the next time the CourseLoad app is open there and the Mac is plugged in or above 40% battery.
      </p>
    );
  }
  if (s === "failed") {
    return <p className="flex items-center gap-2 text-sm text-danger"><AlertTriangle size={16} /> Transcription failed. Use the retry button above to try again.</p>;
  }
  return <p className="text-sm text-ink/55">No speech was found in this recording.</p>;
}

export default function RecordingDetail() {
  const { recordingId } = useParams();
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const { allClasses } = useData();
  const [rec, setRec] = useState(null);
  const [missing, setMissing] = useState(false);
  const [time, setTime] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [editOpen, setEditOpen] = useState(false);
  const [addOpen, setAddOpen] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [error, setError] = useState(null);
  const [fixing, setFixing] = useState(false); // clicking a transcript line corrects it
  const [claude, setClaude] = useState(null);
  const player = useRef(null);
  const startAt = useRef(params.get("t"));

  const load = useCallback(async () => {
    try {
      const r = await api.get(`/recordings/${recordingId}`);
      setRec(r.data);
      return r.data;
    } catch (err) {
      if (err?.response?.status === 404) setMissing(true);
      return null;
    }
  }, [recordingId]);

  useEffect(() => {
    let live = true;
    let timer;
    const tick = async () => {
      const r = await load();
      if (live && r && r.parts.some((p) => BUSY.has(p.status))) timer = setTimeout(tick, 15000);
    };
    tick();
    return () => { live = false; clearTimeout(timer); };
  }, [load]);

  // Opened from search at a moment (?t=123): jump there once the player exists.
  useEffect(() => {
    if (!rec || startAt.current === null) return;
    const t = Number(startAt.current);
    startAt.current = null;
    setTimeout(() => {
      player.current?.seek(t, false);
      setTimeout(() => document.querySelector("[data-active-line]")?.scrollIntoView({ block: "center", behavior: "smooth" }), 150);
    }, 300);
  }, [rec]);

  useEffect(() => {
    api.get("/claude/settings").then((r) => setClaude(r.data)).catch(() => {});
  }, []);

  const klass = useMemo(() => allClasses.find((c) => c.id === rec?.class_id), [allClasses, rec]);
  useBackdrop([klass]);

  const patch = async (body) => {
    setError(null);
    try {
      const r = await api.patch(`/recordings/${recordingId}`, body);
      setRec(r.data);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't save that change.");
    }
  };

  const fixLine = async (line, text) => {
    try {
      const { data } = await api.patch(`/recordings/${recordingId}/lines/${line.id}`, { was: line.text, text });
      setRec(data.recording);
      return { again: data.again };
    } catch (err) {
      return { problem: err?.response?.data?.detail || "That didn't save. Check your connection and try again." };
    }
  };
  const fixWords = async ({ find, replace }) => {
    setError(null);
    try {
      const { data } = await api.post(`/recordings/${recordingId}/lines/replace`, { find, replace });
      setRec(data.recording);
      return true;
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't change the other lines.");
      return false;
    }
  };
  const renameSpeaker = (id, name) => patch({ speaker_names: { ...(rec.speaker_names || {}), [id]: name } });
  const addMark = (t) => patch({ marks: [...(rec.marks || []), Math.round(t)] });
  const removeMark = (m) => patch({ marks: (rec.marks || []).filter((x) => x !== m) });
  const retry = async (part) => {
    await api.post(`/parts/${part.id}/retry`).catch((err) => setError(err?.response?.data?.detail || "Couldn't retry."));
    load();
  };
  const deletePart = async (part) => {
    await api.delete(`/parts/${part.id}`);
    load();
  };
  const remove = async () => {
    await api.delete(`/recordings/${recordingId}`);
    navigate(rec.class_id ? `/classes/${rec.class_id}?tab=lectures` : "/recordings");
  };

  if (missing) {
    return (
      <div className="page page-narrow py-16 text-center text-ink/50">
        Recording not found. <Link to="/recordings" className="text-accent underline">All recordings</Link>
      </div>
    );
  }
  if (!rec) return <div className="py-16 text-center text-sm text-ink/50">Loading…</div>;

  const hasLines = rec.parts.some((p) => p.lines?.length);
  const color = klass?.color || "rgb(var(--accent))";

  return (
    <div className="page page-narrow space-y-6 py-8">
      <button
        onClick={() => navigate(klass ? `/classes/${klass.id}?tab=lectures` : "/recordings")}
        className="back-link"
      >
        <ArrowLeft size={16} /> {klass ? klass.name : "All recordings"}
      </button>

      {/* Not overflow-hidden: the Download menu has to hang below the card, over the sticky player (z-30) but under the top bar (z-40). */}
      <div className="card relative z-[35]">
        <div className="detail-strip" style={{ backgroundColor: color }} />
        <div className="flex flex-wrap items-start justify-between gap-4 p-6">
          <div className="min-w-0">
            <div className="detail-eyebrow" style={{ color }}>
              {[klass?.name || "No class", KINDS.find((k) => k.value === rec.kind)?.label].join(" · ")}
            </div>
            <h1 className="detail-title">{rec.title || "Untitled recording"}</h1>
            <p className="detail-meta">
              <span>{formatLongDate(rec.date)}</span>
              {rec.duration_sec > 0 && <span>{formatDuration(rec.duration_sec)}</span>}
              <StatusPill status={rec.status} progress={rec.progress} />
            </p>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {canRecord() && (
              <button className="btn-ghost" onClick={() => openRecorder(navigate, { recordingId: rec.id, classId: rec.class_id, title: rec.title })} title="Record another part of this recording">
                <Mic size={15} /> Record more
              </button>
            )}
            <button className="btn-ghost" onClick={() => setAddOpen(true)} title="Upload another file as the next part of this recording">
              <Plus size={16} /> Add audio
            </button>
            <DownloadMenu recording={rec} />
            <button className="btn-ghost" onClick={() => setEditOpen(true)}>
              <Pencil size={15} /> Edit
            </button>
            <button className="icon-btn hover:!text-danger" onClick={() => setConfirmDelete(true)} aria-label="Delete recording" title="Delete recording">
              <Trash2 size={17} />
            </button>
          </div>
        </div>
        {confirmDelete && (
          <div className="flex flex-wrap items-center gap-3 border-t border-line bg-danger/5 px-6 py-3 text-sm">
            <span className="text-danger">Delete this recording, its audio and transcript? This can't be undone.</span>
            <span className="ml-auto flex gap-2">
              <button className="btn-danger !py-1.5" onClick={remove}>Delete</button>
              <button className="btn-ghost !py-1.5" onClick={() => setConfirmDelete(false)}>Cancel</button>
            </span>
          </div>
        )}
        {rec.parts.length > 0 && (
          <div className="divide-y divide-line border-t border-line">
            {rec.parts.map((p, i) => (
              <PartStatus key={p.id} part={p} index={i} count={rec.parts.length} onRetry={retry} onDelete={deletePart} />
            ))}
          </div>
        )}
      </div>

      {error && <p className="alert-error">{error}</p>}

      <LecturePlayer
        ref={player}
        key={rec.parts.map((p) => `${p.id}:${p.status === "recording"}:${p.audio_deleted_at || ""}`).join()}
        parts={rec.parts}
        marks={rec.marks}
        photos={rec.photos}
        onTime={setTime}
        onPlayingChange={setPlaying}
        onMark={addMark}
      />

      {rec.marks?.length > 0 && (
        <div className="flex flex-wrap items-center gap-2">
          <span className="mr-1 text-xs font-semibold uppercase tracking-wide text-ink/50">Important moments</span>
          {rec.marks.map((m) => (
            <span key={m} className="inline-flex items-center rounded-full border border-accent/30 bg-accent/10 text-sm font-semibold text-accent">
              <button className="inline-flex items-center gap-1 py-1 pl-3 pr-1.5" onClick={() => player.current?.seek(Math.max(0, m - 30))} title="Play from 30 seconds before">
                <Star size={13} className="fill-current" /> {formatTimestamp(m)}
              </button>
              <button className="rounded-full p-1 pr-2 opacity-60 hover:opacity-100" onClick={() => removeMark(m)} aria-label={`Remove the mark at ${formatTimestamp(m)}`}>
                <X size={13} />
              </button>
            </span>
          ))}
        </div>
      )}

      <LecturePhotos recording={rec} currentTime={time} onSeek={(t) => player.current?.seek(t)} onChange={setRec} />

      <SummaryCard recording={rec} hasLines={hasLines} onChange={setRec} onSeek={(t) => player.current?.seek(t)} />

      {rec.class_id && <LectureNote key={`${rec.class_id}${rec.date}`} classId={rec.class_id} date={rec.date} />}

      <LectureTopics recording={rec} hasLines={hasLines} onSeek={(t) => player.current?.seek(t)} />

      <section className="card p-6">
        <div className="mb-4">
          <div className="flex items-center justify-between gap-2">
            <h2 className="font-display text-xl text-ink">Transcript</h2>
            {hasLines && (
              <button className={fixing ? "btn-primary !py-1.5" : "btn-ghost !py-1.5"} aria-pressed={fixing} onClick={() => setFixing(!fixing)}>
                {fixing ? "Done" : <><Pencil size={14} /> Fix typos</>}
              </button>
            )}
          </div>
          {hasLines && (
            <p className="mt-1 text-xs text-ink/50">
              {fixing ? <>Pick a line to correct it.<span className="hidden [@media(hover:hover)]:inline"> Enter saves, and Escape cancels.</span></>
                : "Click a line to play from there, or select text to have it explained. Click a speaker's name to rename them."}
            </p>
          )}
        </div>
        {hasLines ? (
          <ExplainSelection recording={rec} settings={claude} source="transcript" showSaved={!rec.summary_md}>
            <TranscriptView
              recording={rec}
              currentTime={time}
              playing={playing}
              onSeek={(t) => player.current?.seek(t)}
              onRenameSpeaker={renameSpeaker}
              fixing={fixing}
              onFixLine={fixLine}
              onFixWords={fixWords}
            />
          </ExplainSelection>
        ) : (
          <TranscriptPlaceholder recording={rec} />
        )}
      </section>

      <EditDialog open={editOpen} onClose={() => setEditOpen(false)} recording={rec} onSave={patch} />
      <UploadRecording open={addOpen} onClose={() => setAddOpen(false)} recordingId={rec.id} onDone={() => load()} />
    </div>
  );
}
