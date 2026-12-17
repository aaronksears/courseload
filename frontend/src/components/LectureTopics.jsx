import { useCallback, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Loader2, Network, RefreshCw, Tags, X } from "lucide-react";
import api from "../lib/api";
import { formatTimestamp } from "../lib/recordings";
import { emphasisLabel } from "../lib/topics";
import TagTopicsPanel from "./TagTopicsPanel";

export function EmphasisDots({ level, className = "" }) {
  return (
    <span className={`inline-flex items-center gap-0.5 ${className}`} title={emphasisLabel(level)} aria-label={emphasisLabel(level)}>
      {[1, 2, 3, 4, 5].map((i) => (
        <span key={i} className={`h-1.5 w-1.5 rounded-full ${i <= level ? "bg-accent" : "bg-ink/15"}`} />
      ))}
    </span>
  );
}

// The concepts this lecture taught, most stressed first. Times play the lecture from there.
export default function LectureTopics({ recording, hasLines, onSeek }) {
  const [data, setData] = useState(null);
  const [settings, setSettings] = useState(null);
  const [busy, setBusy] = useState(false);
  const [retag, setRetag] = useState(false);
  const [error, setError] = useState(null);

  const load = useCallback(() => {
    api.get(`/recordings/${recording.id}/topics`).then((r) => setData(r.data)).catch(() => {});
  }, [recording.id]);

  useEffect(() => { load(); }, [load, recording.topics_status, recording.class_id]);
  useEffect(() => {
    api.get("/claude/settings").then((r) => setSettings(r.data)).catch(() => {});
  }, []);

  useEffect(() => {
    if (data?.status !== "queued") return undefined;
    const t = setInterval(async () => {
      const r = await api.post(`/recordings/${recording.id}/topics/check`).catch(() => null);
      if (r) setData(r.data);
    }, 30000);
    return () => clearInterval(t);
  }, [data?.status, recording.id]);

  const start = async (model, mode) => {
    setBusy(true);
    setError(null);
    try {
      const r = await api.post(`/recordings/${recording.id}/topics`, { model, mode });
      setData(r.data);
      setRetag(false);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't start tagging.");
    } finally {
      setBusy(false);
    }
  };

  const untag = async (topicId) => {
    const r = await api.delete(`/recordings/${recording.id}/topics/${topicId}`).catch(() => null);
    if (r) setData(r.data);
  };

  if (!hasLines || !data) return null;
  const tags = data.tags || [];

  return (
    <section className="card p-6">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <Tags size={17} /> Topics
        </h2>
        <div className="flex flex-wrap items-center gap-2">
          {recording.class_id && tags.length > 0 && (
            <Link to={`/classes/${recording.class_id}?tab=topics`} className="btn-ghost !py-1.5 text-sm">
              <Network size={14} /> All of this class's topics
            </Link>
          )}
          {tags.length > 0 && data.status !== "queued" && (
            <button className="btn-ghost !py-1.5 text-sm" onClick={() => setRetag((v) => !v)}>
              <RefreshCw size={14} /> Tag again
            </button>
          )}
        </div>
      </div>

      {data.status === "queued" && (
        <p className="flex items-center gap-2 text-sm text-ink/65">
          <Loader2 size={15} className="animate-spin text-accent" /> Claude is finding this lecture's topics. You can leave this page.
        </p>
      )}

      {(retag || (!tags.length && data.status !== "queued")) && (
        <div className={tags.length ? "mb-5 border-b border-line/70 pb-5" : ""}>
          {!tags.length && (
            <p className="mb-3 text-sm text-ink/60">
              Claude can list the concepts this lecture taught, how long each took and how much the professor stressed it,
              so you can browse the class by concept.
            </p>
          )}
          <TagTopicsPanel settings={settings} estimate={data.estimate} label={tags.length ? "Tag again" : "Tag topics"} onStart={start} busy={busy} />
        </div>
      )}

      {data.status === "failed" && data.error && <p className="alert-error mb-3">{data.error}</p>}
      {error && <p className="alert-error mb-3">{error}</p>}

      {tags.length > 0 && data.status !== "queued" && (
        <ul className="divide-y divide-line/70">
          {tags.map((t) => (
            <li key={t.topic_id} className="group flex flex-wrap items-start gap-x-4 gap-y-1.5 py-3">
              <div className="min-w-0 flex-1">
                <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1">
                  <span className="font-semibold text-ink">{t.name}</span>
                  <EmphasisDots level={t.emphasis} />
                  {t.exam && <span className="rounded-full bg-danger/10 px-2 py-0.5 text-[11px] font-semibold text-danger">On a test</span>}
                  {t.minutes > 0 && <span className="text-xs text-ink/45">about {Math.max(1, Math.round(t.minutes))} min</span>}
                </div>
                {(t.why || t.description) && (
                  <p className="mt-0.5 text-sm text-ink/60">{t.why ? `${t.why[0].toUpperCase()}${t.why.slice(1)}. ` : ""}{t.description}</p>
                )}
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                {t.moments.map((m) => (
                  <button
                    key={m.t}
                    className="rounded-full border border-line bg-wash/60 px-2.5 py-1 text-xs font-semibold tabular-nums text-ink/75 transition hover:border-accent/40 hover:text-accent"
                    onClick={() => onSeek(m.t)}
                    title={m.note || "Play from here"}
                  >
                    {formatTimestamp(m.t)}
                  </button>
                ))}
                <button
                  className="icon-btn !h-7 !w-7 opacity-0 transition group-hover:opacity-100 focus:opacity-100"
                  onClick={() => untag(t.topic_id)}
                  title="Remove this topic from the lecture"
                  aria-label={`Remove ${t.name}`}
                >
                  <X size={14} />
                </button>
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
