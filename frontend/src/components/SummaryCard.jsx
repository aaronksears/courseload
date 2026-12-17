import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { AlertTriangle, Loader2, Pencil, RefreshCw, Sparkles } from "lucide-react";
import api from "../lib/api";
import { Markdown } from "../lib/markdown";
import { formatCost, formatEstimate, summaryCost } from "../lib/usage";
import ModelPicker from "./ModelPicker";
import SummaryEditor from "./SummaryEditor";
import ExplainSelection from "./ExplainSelection";

// The lecture's Claude summary. Nothing is sent to Claude until you press Summarize.
export default function SummaryCard({ recording, hasLines, onChange, onSeek }) {
  const [settings, setSettings] = useState(null);
  const [usage, setUsage] = useState(null);
  const [estimate, setEstimate] = useState(null);
  const [lastJob, setLastJob] = useState(null);
  const [editing, setEditing] = useState(false);
  const [editingText, setEditingText] = useState(false);
  const [saving, setSaving] = useState(false);
  const [choice, setChoice] = useState(null); // { model, mode }
  const [showPicker, setShowPicker] = useState(false);
  const [instructions, setInstructions] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const [withTopics, setWithTopics] = useState(null);
  const status = recording.summary_status;

  useEffect(() => {
    api.get("/claude/settings").then((r) => setSettings(r.data)).catch(() => {});
    api.get("/claude/usage").then((r) => setUsage(r.data)).catch(() => {});
  }, [status]);

  useEffect(() => {
    if (!hasLines) return;
    api.get(`/recordings/${recording.id}/summary/estimate`).then((r) => {
      setEstimate(r.data);
      setChoice((c) => c || { model: r.data.model, mode: r.data.mode });
      setWithTopics((w) => (w === null ? !!r.data.topics?.auto : w));
    }).catch(() => {});
    api.get(`/recordings/${recording.id}/summary/jobs`).then((r) => setLastJob(r.data[0] || null)).catch(() => {});
  }, [recording.id, hasLines, status]);

  // While Claude works, check every 30 seconds (the server also checks every minute).
  useEffect(() => {
    if (status !== "queued") return undefined;
    const t = setInterval(async () => {
      const r = await api.post(`/recordings/${recording.id}/summary/check`).catch(() => null);
      if (r && r.data.summary_status !== "queued") onChange(r.data);
    }, 30000);
    return () => clearInterval(t);
  }, [status, recording.id, onChange]);

  const summarize = async (custom) => {
    setBusy(true);
    setError(null);
    try {
      const r = await api.post(`/recordings/${recording.id}/summarize`, {
        instructions: custom ?? null, model: choice?.model, mode: choice?.mode, with_topics: !!withTopics && topicsFree,
      });
      setEditing(false);
      setShowPicker(false);
      onChange(r.data);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't start the summary.");
    } finally {
      setBusy(false);
    }
  };

  const saveText = async (md) => {
    setSaving(true);
    setError(null);
    try {
      const r = await api.patch(`/recordings/${recording.id}`, { summary_md: md });
      setEditingText(false);
      onChange(r.data);
    } catch (err) {
      setError(err?.response?.data?.detail || "Couldn't save your changes.");
    } finally {
      setSaving(false);
    }
  };

  const openEditor = () => {
    setInstructions(estimate?.instructions || settings?.default_instructions || "");
    setEditing(true);
  };

  const noKey = settings && !settings.has_key;
  const chosenModel = settings?.models?.find((m) => m.id === choice?.model);
  const chosenMode = settings?.modes?.find((m) => m.id === choice?.mode);
  const cost = estimate && chosenModel
    ? `${chosenModel.name}, ${chosenMode?.name.toLowerCase() || ""} · about ${formatEstimate(summaryCost(chosenModel, choice.mode, estimate.input_tokens, estimate.output_tokens))}`
    : "";
  const topicsFree = estimate?.topics && estimate.topics.status !== "queued";
  const topicsCost = estimate?.topics && chosenModel
    ? summaryCost(chosenModel, choice.mode, estimate.topics.input_tokens, estimate.topics.output_tokens)
    : null;
  const toggleTopics = (on) => {
    setWithTopics(on);
    api.put("/claude/settings", { auto_topics: on }).catch(() => {});
  };
  const topicsBox = topicsFree && (
    <label className="flex items-center gap-2 text-sm text-ink/65" title="Lists the concepts this lecture taught and how much each was stressed, for the class's Topics tab">
      <input type="checkbox" checked={!!withTopics} onChange={(e) => toggleTopics(e.target.checked)} />
      Tag topics too{topicsCost !== null ? ` (about ${formatEstimate(topicsCost)} more)` : ""}
    </label>
  );
  const picker = estimate && choice && (
    <ModelPicker
      settings={settings}
      model={choice.model}
      mode={choice.mode}
      onChange={(model, mode) => setChoice({ model, mode })}
      tokensIn={estimate.input_tokens}
      tokensOut={estimate.output_tokens}
      note={`Estimates for this ${estimate.words?.toLocaleString() || ""}-word transcript (about ${Math.round(estimate.input_tokens / 1000)}k tokens in, ${Math.round(estimate.output_tokens / 1000)}k out). The real cost shows under Settings → Claude afterwards.`}
    />
  );
  const pickerToggle = (
    <button type="button" className="text-sm font-semibold text-accent hover:underline" onClick={() => setShowPicker((v) => !v)}>
      {showPicker ? "Hide models" : "Change model"}
    </button>
  );

  return (
    <section className="card p-6">
      <div className="mb-3 flex flex-wrap items-center justify-between gap-3">
        <h2 className="flex items-center gap-2 font-display text-xl text-ink">
          <Sparkles size={17} /> Summary
        </h2>
        {status === "done" && !editing && !editingText && (
          <div className="flex flex-wrap gap-2">
            <button className="btn-ghost !py-1.5 text-sm" onClick={() => setEditingText(true)} disabled={busy}>
              <Pencil size={14} /> Edit
            </button>
            <button className="btn-ghost !py-1.5 text-sm" onClick={openEditor} disabled={busy || noKey}>
              <RefreshCw size={14} /> Re-summarize
            </button>
          </div>
        )}
      </div>

      {editing && (
        <div className="mb-5 space-y-3 border-b border-line/70 pb-5">
          <label className="label">Instructions for this summary</label>
          <textarea className="input min-h-[10rem] font-mono text-xs leading-relaxed" value={instructions} onChange={(e) => setInstructions(e.target.value)} />
          {recording.summary_edited && (
            <p className="flex items-center gap-2 rounded-lg bg-danger/10 px-3 py-2 text-sm text-danger">
              <AlertTriangle size={15} /> You've edited this summary. Re-summarizing replaces your edits with Claude's new version.
            </p>
          )}
          <p className="text-xs text-ink/50">
            {estimate?.instructions_source?.from === "class"
              ? <>These start from {estimate.instructions_source.class_name}'s own instructions. </>
              : estimate?.instructions_source?.from === "recording"
                ? <>These are the instructions last used for this recording. </>
                : <>These start from your default instructions. </>}
            Changes here are only for this recording. Set defaults for every class in{" "}
            <Link to="/settings#claude-instructions" className="underline">Settings → Claude</Link>.
          </p>
          {picker}
          <div className="flex flex-wrap items-center gap-2">
            <button className="btn-primary" onClick={() => summarize(instructions)} disabled={busy || !instructions.trim()}>
              {busy ? <Loader2 size={16} className="animate-spin" /> : <Sparkles size={16} />}
              {status === "done" ? "Re-summarize" : "Summarize"}
            </button>
            <button className="btn-ghost" onClick={() => setEditing(false)} disabled={busy}>Cancel</button>
            <span className="text-sm text-ink/55">{cost}</span>
          </div>
          {topicsBox}
        </div>
      )}

      {usage?.low && hasLines && (
        <p className="mb-3 flex items-center gap-2 rounded-lg bg-danger/10 px-3 py-2 text-sm text-danger">
          <AlertTriangle size={15} /> Claude credit is low: about {formatCost(usage.remaining_usd)} left.{" "}
          <Link to="/settings#claude" className="font-semibold underline">Usage</Link>
        </p>
      )}

      {status === "queued" ? (
        <p className="flex items-center gap-2 text-sm text-ink/65">
          <Loader2 size={15} className="animate-spin text-accent" />
          {lastJob?.mode === "standard"
            ? "Claude is writing the summary. It should be ready in about a minute; you can leave this page."
            : "Claude is writing the summary. Batch summaries usually take a few minutes; you can leave this page."}
        </p>
      ) : null}

      {editingText ? (
        <SummaryEditor source={recording.summary_md} saving={saving} onSave={saveText} onCancel={() => setEditingText(false)} />
      ) : (
        recording.summary_md && status !== "queued" && (
          <ExplainSelection recording={recording} settings={settings}>
            <Markdown source={recording.summary_md} onTime={onSeek} />
            <p className="mt-3 text-xs text-ink/45">
              {recording.summary_edited ? "Edited by you. " : ""}
              {settings?.has_key ? "Confused by something? Select it and press Explain this." : ""}
            </p>
          </ExplainSelection>
        )
      )}

      {status === "failed" && lastJob?.error && (
        <p className="alert-error mt-3">{lastJob.error}</p>
      )}
      {status === "done" && lastJob?.status === "failed" && (
        <p className="mt-3 text-xs text-danger">The last re-summary didn't work: {lastJob.error}</p>
      )}

      {!hasLines && <p className="text-sm text-ink/55">Once the transcript is ready, you can summarize it with Claude here.</p>}

      {hasLines && noKey && (
        <p className="text-sm text-ink/65">
          To summarize with Claude, add your Anthropic API key in{" "}
          <Link to="/settings#claude" className="font-semibold text-accent underline">Settings → Claude</Link>.
        </p>
      )}

      {hasLines && !noKey && settings && (status === "none" || status === "failed" || status === "empty" || !status) && !editing && (
        <div className="space-y-3">
          <div className="flex flex-wrap items-center gap-3">
            <button className="btn-primary" onClick={() => summarize()} disabled={busy}>
              {busy ? <Loader2 size={16} className="animate-spin" /> : <Sparkles size={16} />}
              {status === "failed" ? "Try again" : "Summarize with Claude"}
            </button>
            <span className="text-sm text-ink/55">{cost}</span>
          </div>
          {topicsBox}
          <div className="flex flex-wrap gap-4">
            {pickerToggle}
            <button className="text-sm font-semibold text-accent hover:underline" onClick={openEditor}>
              Change instructions for this one
            </button>
          </div>
          {showPicker && picker}
        </div>
      )}

      {error && <p className="alert-error mt-3">{error}</p>}
    </section>
  );
}
