import { useState } from "react";
import { Link } from "react-router-dom";
import { AudioLines, BatteryCharging, CloudUpload, ExternalLink, Loader2, Play } from "lucide-react";
import { macRequest } from "../lib/macApp";
import { formatBytes } from "../lib/recordings";
import { formatShortDate } from "../lib/recordingDates";
import { useData } from "../context/DataContext";

// Class (small, in its color) over the recording title, with the date.
function QueueItem({ item, strong = false }) {
  const { allClasses } = useData();
  const klass = allClasses.find((c) => c.id === item.class_id);
  // A family member's recording: this Mac transcribes it, but only they can open it.
  const Row = item.owner_name ? "div" : Link;
  return (
    <Row {...(item.owner_name ? {} : { to: `/recordings/${item.recording_id}` })} className={`block min-w-0 ${item.owner_name ? "" : "group"}`}>
      <span className="block truncate text-[11px] font-bold uppercase tracking-wide" style={{ color: klass?.color || "rgb(var(--ink) / 0.5)" }}>
        {item.owner_name && `${item.owner_name} · `}{item.class_name || "No class"}
      </span>
      <span className={`block truncate text-ink group-hover:text-accent ${strong ? "font-display text-lg" : "text-sm font-semibold"}`}>
        {item.recording_title || "Recording"}
        {item.recording_date && <span className="font-sans text-xs font-normal text-ink/50"> · {formatShortDate(item.recording_date)}</span>}
      </span>
    </Row>
  );
}

// What the Mac is doing with recordings: uploads still to send, and the
// transcription line. Shown on the Record page and in Settings, in the Mac app only.
export default function TranscriptionPanel({ state, compact = false }) {
  const engine = state?.engine;
  const uploads = state?.uploads;
  if (!engine) return null;
  if (!engine.installed || engine.status === "setupNeeded" || engine.status === "installing") {
    return <TranscriptionSetup engine={engine} />;
  }
  const waiting = (engine.queue || []).filter((q) => q.status === "waiting" && q.id !== engine.current?.id);
  const current = engine.current;

  return (
    <div className="card space-y-3 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink">
        <AudioLines size={17} /> Transcription on this Mac
      </h2>

      {uploads?.pendingBytes > 0 && (
        <p className="flex items-center gap-2 text-sm text-ink/70">
          <CloudUpload size={15} className="text-accent" /> Uploading {formatBytes(uploads.pendingBytes)}
          {uploads.lastError && <span className="text-danger">· {uploads.lastError}</span>}
        </p>
      )}

      {engine.status === "transcribing" && current ? (
        <div>
          <p className="mb-1 text-xs font-semibold uppercase tracking-wide text-ink/50">Transcribing now</p>
          <QueueItem item={engine.current} strong />
          <div className="mt-2 h-2 overflow-hidden rounded-full bg-wash">
            <div className="h-full rounded-full bg-accent transition-[width] duration-500" style={{ width: `${engine.progress || 0}%` }} />
          </div>
          <p className="mt-1 text-xs text-ink/55">{engine.progress || 0}%</p>
        </div>
      ) : engine.status === "paused" ? (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p className="flex items-center gap-2 text-sm text-ink/70">
            <BatteryCharging size={15} /> {engine.reason}
          </p>
          {waiting.length > 0 && !/recording/i.test(engine.reason) && (
            <button className="btn-ghost !py-1.5 text-sm" onClick={() => macRequest("engine.processNow")}>
              <Play size={14} /> Transcribe now anyway
            </button>
          )}
        </div>
      ) : (
        <p className="text-sm text-ink/60">{waiting.length ? `${waiting.length} waiting` : "Nothing waiting. New recordings are transcribed automatically."}</p>
      )}

      {!compact && waiting.length > 0 && (
        <p className="pt-1 text-xs font-semibold uppercase tracking-wide text-ink/50">Up next</p>
      )}
      {!compact && waiting.length > 0 && (
        <ul className="divide-y divide-line/70 text-sm">
          {waiting.map((q) => (
            <li key={q.id} className="py-2">
              <QueueItem item={q} />
            </li>
          ))}
        </ul>
      )}
      {engine.lastError && <p className="text-xs text-danger">Last problem: {engine.lastError}</p>}
    </div>
  );
}

// One-time setup: a free Hugging Face token for the speaker-label model, then install.
export function TranscriptionSetup({ engine }) {
  const [token, setToken] = useState("");
  const [error, setError] = useState(null);
  const installing = engine?.status === "installing";

  const install = async (e) => {
    e.preventDefault();
    setError(null);
    try {
      await macRequest("engine.setup", { token: token.trim() || undefined });
      setToken("");
    } catch (err) {
      setError(String(err?.message || err));
    }
  };

  return (
    <form onSubmit={install} className="card space-y-4 p-6">
      <div>
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <AudioLines size={17} /> Set up transcription
        </h2>
        <p className="mt-1 text-sm text-ink/60">
          Transcripts are made on this Mac, free. It needs a one-time download of about 3 GB, and a free
          Hugging Face account for the model that tells speakers apart.
        </p>
      </div>
      <ol className="list-decimal space-y-2 pl-5 text-sm text-ink/80">
        <li>
          Make a free account at{" "}
          <a className="font-semibold text-accent hover:underline" href="https://huggingface.co/join" target="_blank" rel="noreferrer">
            huggingface.co <ExternalLink size={11} className="inline" />
          </a>
          .
        </li>
        <li>
          Open the{" "}
          <a className="font-semibold text-accent hover:underline" href="https://huggingface.co/pyannote/speaker-diarization-community-1" target="_blank" rel="noreferrer">
            speaker model's page <ExternalLink size={11} className="inline" />
          </a>{" "}
          and accept its terms.
        </li>
        <li>
          Make a token with the <b>Read</b> role at{" "}
          <a className="font-semibold text-accent hover:underline" href="https://huggingface.co/settings/tokens" target="_blank" rel="noreferrer">
            Settings → Access Tokens <ExternalLink size={11} className="inline" />
          </a>{" "}
          and paste it here. It stays on this Mac.
        </li>
      </ol>
      <div className="flex flex-wrap gap-2">
        <input
          className="input min-w-[14rem] flex-1 font-mono text-sm"
          type="password"
          placeholder="hf_…"
          value={token}
          onChange={(e) => setToken(e.target.value)}
          disabled={installing}
          autoComplete="off"
        />
        <button type="submit" className="btn-primary" disabled={installing}>
          {installing ? <Loader2 size={16} className="animate-spin" /> : null}
          {installing ? "Installing…" : "Install"}
        </button>
      </div>
      {(installing || engine?.setupLog) && engine?.reason && <p className="text-sm text-ink/70">{engine.reason}</p>}
      {engine?.setupLog && (installing || engine.status === "setupNeeded") && (
        <pre className="max-h-40 overflow-auto rounded-lg bg-wash p-3 text-[11px] leading-snug text-ink/60">{engine.setupLog}</pre>
      )}
      {error && <p className="alert-error">{error}</p>}
    </form>
  );
}
