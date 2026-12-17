import { useCallback, useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { AudioLines, Loader2, Plus, Sparkles, X } from "lucide-react";
import api from "../lib/api";
import { formatShortDate } from "../lib/recordingDates";
import { formatTimestamp } from "../lib/recordings";
import { formatEstimate, summaryCost } from "../lib/usage";
import { EmphasisDots } from "./LectureTopics";

const SOURCE = { manual: "Added by you", claude: "Picked by Claude", match: "Matches the assignment" };
const MATCH_MODEL = "claude-haiku-5-5";

// "From your lectures": the lecture moments that cover what this assignment is about.
export default function LectureLinks({ assignment }) {
  const [data, setData] = useState(null);
  const [settings, setSettings] = useState(null);
  const [adding, setAdding] = useState(false);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState(null);
  const [error, setError] = useState(null);

  const load = useCallback(() => {
    api.get(`/assignments/${assignment.id}/lectures`).then((r) => setData(r.data)).catch(() => setData(null));
  }, [assignment.id]);
  useEffect(() => { load(); }, [load, assignment.title, assignment.description]);
  useEffect(() => { api.get("/claude/settings").then((r) => setSettings(r.data)).catch(() => {}); }, []);

  if (!data) return null;
  const hasTopics = data.all_topics.length > 0;
  if (!hasTopics && !data.recent.length) return null;

  const call = async (fn) => {
    setError(null);
    try {
      const r = await fn();
      setData(r.data);
      return r.data;
    } catch (err) {
      setError(err?.response?.data?.detail || "That didn't work.");
      return null;
    }
  };
  const pick = (topicId) => { setAdding(false); call(() => api.post(`/assignments/${assignment.id}/topics`, { topic_id: topicId })); };
  const drop = (topicId) => call(() => api.delete(`/assignments/${assignment.id}/topics/${topicId}`));
  const match = async () => {
    setBusy(true);
    setNote(null);
    const out = await call(() => api.post(`/assignments/${assignment.id}/lectures/match`, { model: MATCH_MODEL }));
    if (out) setNote(out.matched ? `Claude added ${out.matched} topic${out.matched === 1 ? "" : "s"}.` : "Claude didn't find any more topics that fit.");
    setBusy(false);
  };

  const haiku = settings?.models?.find((m) => m.id === MATCH_MODEL);
  const matchCost = haiku && data.estimate ? summaryCost(haiku, "standard", data.estimate.input_tokens, data.estimate.output_tokens) : null;
  const shownIds = new Set(data.topics.map((t) => t.id));
  const addable = data.all_topics.filter((t) => !shownIds.has(t.id));

  return (
    <div className="card p-6">
      <div className="mb-1 flex flex-wrap items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink"><AudioLines size={18} /> From your lectures</h2>
        {hasTopics && (
          <div className="flex flex-wrap items-center gap-2">
            {settings?.has_key && (
              <button className="btn-ghost !py-1.5 text-sm" onClick={match} disabled={busy} title={`Ask ${haiku?.name || "Claude"} which topics fit this assignment`}>
                {busy ? <Loader2 size={14} className="animate-spin" /> : <Sparkles size={14} />} Match with Claude
                {matchCost !== null && <span className="font-normal text-ink/50">· {formatEstimate(matchCost)}</span>}
              </button>
            )}
            {addable.length > 0 && (
              adding ? (
                <select className="input !w-auto !py-1.5 text-sm" autoFocus defaultValue="" onChange={(e) => e.target.value && pick(e.target.value)} onBlur={() => setAdding(false)}>
                  <option value="" disabled>Pick a topic…</option>
                  {addable.map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
                </select>
              ) : (
                <button className="btn-ghost !py-1.5 text-sm" onClick={() => setAdding(true)}><Plus size={14} /> Add a topic</button>
              )
            )}
          </div>
        )}
      </div>
      <p className="mb-4 text-sm text-ink/55">
        {data.topics.length
          ? "The parts of your lectures that cover this. Click a time to play from there."
          : hasTopics
            ? "No topics match this assignment's words yet. Add one, or let Claude pick."
            : <>Tag this class's lectures on its <Link className="font-semibold text-accent underline" to={`/classes/${assignment.class_id}?tab=topics`}>Topics tab</Link> to see the moments that cover this.</>}
      </p>

      {data.topics.length > 0 && (
        <ul className="space-y-4">
          {data.topics.map((t) => (
            <li key={t.id} className="group">
              <div className="flex flex-wrap items-center gap-x-2.5 gap-y-1">
                <span className="font-semibold text-ink">{t.name}</span>
                <span className="text-xs text-ink/45">{SOURCE[t.source]}</span>
                <button className="icon-btn ml-auto !h-7 !w-7 opacity-0 transition group-hover:opacity-100 focus:opacity-100" onClick={() => drop(t.id)} title="Not relevant" aria-label={`Remove ${t.name}`}>
                  <X size={14} />
                </button>
              </div>
              {t.description && <p className="text-sm text-ink/60">{t.description}</p>}
              <div className="mt-1.5 space-y-1.5">
                {t.lectures.map((l) => (
                  <div key={l.recording_id} className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm">
                    <Link to={`/recordings/${l.recording_id}`} className="font-semibold text-ink/80 hover:text-accent">{formatShortDate(l.date)} · {l.title || "Lecture"}</Link>
                    <EmphasisDots level={l.emphasis} />
                    {l.moments.map((m) => (
                      <Link
                        key={m.t}
                        to={`/recordings/${l.recording_id}?t=${Math.round(m.t)}`}
                        className="inline-flex max-w-full items-center gap-1.5 rounded-full border border-line bg-wash/60 px-2.5 py-0.5 text-xs text-ink/70 transition hover:border-accent/40 hover:text-accent"
                      >
                        <span className="font-semibold tabular-nums">{formatTimestamp(m.t)}</span>
                        {m.note && <span className="truncate">{m.note}</span>}
                      </Link>
                    ))}
                  </div>
                ))}
              </div>
            </li>
          ))}
        </ul>
      )}

      {data.recent.length > 0 && (
        <div className={data.topics.length ? "mt-5 border-t border-line/70 pt-4" : ""}>
          <p className="mb-2 text-xs font-semibold uppercase tracking-wide text-ink/45">Lectures in the two weeks before it's due</p>
          <ul className="space-y-1">
            {data.recent.map((r) => (
              <li key={r.recording_id} className="truncate text-sm">
                <Link to={`/recordings/${r.recording_id}`} className="font-semibold text-ink/80 hover:text-accent">{formatShortDate(r.date)} · {r.title || "Lecture"}</Link>
                {r.topics.length > 0 && <span className="text-ink/45"> · {r.topics.join(", ")}</span>}
              </li>
            ))}
          </ul>
        </div>
      )}

      {note && <p className="mt-3 text-sm text-ink/60">{note}</p>}
      {error && <p className="alert-error mt-3">{error}</p>}
    </div>
  );
}
