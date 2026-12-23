import { useEffect, useState } from "react";
import { Link, useLocation } from "react-router-dom";
import { AlertTriangle, BookOpen, Cpu, ExternalLink, KeyRound, Plus, Sparkles, Trash2, Wallet } from "lucide-react";
import { useData } from "../context/DataContext";
import ModelPicker from "./ModelPicker";
import api from "../lib/api";
import { formatCost, formatTokens, monthLabel, summariesLeft } from "../lib/usage";
import { localISODate } from "../lib/recordings";

// Settings > Claude: API key, model, summary instructions (default and per class),
// and usage and credit.
const JOB_KINDS = { summary: "Summary", topics: "Topics", explain: "Explanation", match: "Lecture match", study_guide: "Study guide" };

export default function ClaudeSettings() {
  const [settings, setSettings] = useState(null);
  const [usage, setUsage] = useState(null);
  const [newModels, setNewModels] = useState([]);
  const { hash } = useLocation();
  const loadUsage = () => api.get("/claude/usage").then((r) => setUsage(r.data)).catch(() => {});
  useEffect(() => {
    api.get("/claude/settings").then((r) => setSettings(r.data)).catch(() => {});
    loadUsage();
  }, []);
  const hasKey = settings?.has_key;
  useEffect(() => {
    if (hasKey) api.get("/claude/new-models").then((r) => setNewModels(r.data.models)).catch(() => {});
  }, [hasKey]);
  // Links like /settings#claude-instructions land on the card once it has loaded.
  useEffect(() => {
    const id = (hash || "").slice(1);
    if (settings && id.startsWith("claude-")) setTimeout(() => document.getElementById(id)?.scrollIntoView({ behavior: "smooth" }), 50);
  }, [settings, hash]);
  if (!settings) return <p className="text-sm text-ink/50">Loading…</p>;
  return (
    <>
      <KeyCard settings={settings} onSaved={setSettings} />
      <ModelCard settings={settings} usage={usage} newModels={newModels} onSaved={setSettings} />
      <InstructionsCard settings={settings} onSaved={setSettings} />
      <ClassInstructionsCard settings={settings} />
      <UsageCard usage={usage} settings={settings} onChange={loadUsage} onSettings={setSettings} />
    </>
  );
}

function ModelCard({ settings, usage, newModels, onSaved }) {
  const [saved, setSaved] = useState(false);
  // Size the estimates from your own lectures once there are some; until then a typical 50-minute one.
  const done = (usage?.jobs || []).filter((j) => j.status === "done" && j.kind === "summary" && j.input_tokens);
  const tokensIn = done.length ? Math.round(done.reduce((a, j) => a + j.input_tokens, 0) / done.length) : 28000;
  const tokensOut = done.length ? Math.round(done.reduce((a, j) => a + j.output_tokens, 0) / done.length) : 5000;
  const choose = async (model, mode) => {
    const r = await api.put("/claude/settings", { summary_model: model, summary_mode: mode });
    onSaved(r.data);
    setSaved(true);
    setTimeout(() => setSaved(false), 2000);
  };
  return (
    <div id="claude-model" className="card scroll-mt-24 space-y-3 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink">
        <Cpu size={17} /> Model and speed {saved && <span className="font-sans text-sm font-normal text-success">Saved.</span>}
      </h2>
      <p className="text-sm text-ink/60">
        The default for the Summarize button. You can still pick another for any one lecture. <strong className="font-semibold text-ink/80">Batch</strong> is
        half price and usually takes a few minutes; <strong className="font-semibold text-ink/80">Standard</strong> is full price and done in about a minute.
      </p>
      <ModelPicker
        settings={settings}
        model={settings.model}
        mode={settings.mode}
        onChange={choose}
        tokensIn={tokensIn}
        tokensOut={tokensOut}
        note={done.length
          ? `Prices per lecture, from your average so far (about ${Math.round(tokensIn / 1000)}k tokens in, ${Math.round(tokensOut / 1000)}k out).`
          : "Prices per lecture, for a typical 50-minute lecture (about 28k tokens in, 5k out). Longer lectures cost more."}
      />
      {newModels.length > 0 && (
        <p className="rounded-lg bg-accent/10 px-3 py-2 text-sm text-ink/80">
          Anthropic has released {newModels.map((m) => m.name).join(" and ")}. This version of CourseLoad can't use{" "}
          {newModels.length > 1 ? "them" : "it"} yet, so nothing changes until an update adds {newModels.length > 1 ? "them" : "it"}.
        </p>
      )}
    </div>
  );
}

function ClassInstructionsCard({ settings }) {
  const { allClasses, updateClass } = useData();
  const classes = (allClasses || []).filter((c) => !c.archived);
  const [open, setOpen] = useState(null);
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const start = (c) => {
    setOpen(c.id);
    setText(c.summary_instructions || settings.summary_instructions || settings.default_instructions);
  };
  const save = async (c, value) => {
    setBusy(true);
    try {
      const own = value.trim() === (settings.summary_instructions || settings.default_instructions).trim() ? "" : value.trim();
      await updateClass(c.id, { ...c, summary_instructions: own });
      setOpen(null);
    } finally {
      setBusy(false);
    }
  };
  if (!classes.length) return null;
  return (
    <div id="claude-instructions" className="card scroll-mt-24 space-y-3 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink"><BookOpen size={17} /> Instructions for each class</h2>
      <p className="text-sm text-ink/60">
        Give a class its own instructions, like "list every reaction mechanism" for Chemistry. Classes without their own use your default above.
      </p>
      <ul className="divide-y divide-line/70">
        {classes.map((c) => (
          <li key={c.id} className="py-2.5">
            <div className="flex items-center gap-3">
              <span className="h-3 w-3 shrink-0 rounded-full" style={{ background: c.color }} />
              <span className="min-w-0 flex-1 truncate font-semibold text-ink">{c.name}</span>
              <span className={`text-xs ${c.summary_instructions ? "font-semibold text-accent" : "text-ink/45"}`}>
                {c.summary_instructions ? "Own instructions" : "Uses default"}
              </span>
              {open !== c.id && (
                <button className="btn-ghost !px-3 !py-1 text-sm" onClick={() => start(c)}>
                  {c.summary_instructions ? "Edit" : "Customize"}
                </button>
              )}
            </div>
            {open === c.id && (
              <div className="mt-3 space-y-2">
                <textarea className="input min-h-[10rem] font-mono text-xs leading-relaxed" value={text} onChange={(e) => setText(e.target.value)} />
                <div className="flex flex-wrap items-center gap-2">
                  <button className="btn-primary" disabled={busy} onClick={() => save(c, text)}>Save</button>
                  <button className="btn-ghost" disabled={busy} onClick={() => setOpen(null)}>Cancel</button>
                  {c.summary_instructions && (
                    <button className="btn-ghost" disabled={busy} onClick={() => save(c, "")}>Use default</button>
                  )}
                </div>
              </div>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}

function KeyCard({ settings, onSaved }) {
  const [key, setKey] = useState("");
  const [msg, setMsg] = useState(null);
  const [adding, setAdding] = useState(false); // family members don't need a key, so theirs is behind a button
  const ownKey = settings.has_key && !settings.shared_key_from;
  const owner = settings.family_owner;
  const showForm = !owner || ownKey || adding;
  const save = async (value) => {
    setMsg(null);
    try {
      const r = await api.put("/claude/settings", { api_key: value });
      onSaved(r.data);
      setKey("");
      setAdding(false);
      setMsg({ ok: true, text: value ? "Saved." : r.data.shared_key_from ? `Removed. You're back on ${r.data.shared_key_from}'s key.` : "Removed." });
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't save the key." });
    }
  };
  return (
    <div id="claude" className="card scroll-mt-24 space-y-3 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink"><KeyRound size={17} /> Anthropic API key</h2>
      {owner && <FamilyKeyNote owner={owner} ownKey={ownKey} ownerHasKey={settings.family_has_key} />}
      {showForm && (
        <p className="text-sm text-ink/60">
          {owner ? "With a key of your own, Claude requests" : "Summaries"} are billed to your own Anthropic account, using the model you pick below. Make a key at{" "}
          <a className="font-semibold text-accent hover:underline" href="https://console.anthropic.com/settings/keys" target="_blank" rel="noreferrer">
            console.anthropic.com <ExternalLink size={11} className="inline" />
          </a>
          . It's stored on your CourseLoad server and never shown again.
        </p>
      )}
      {ownKey && <p className="text-sm text-ink">Key saved, ending in <span className="font-mono">{settings.key_hint.replace("…", "")}</span>.</p>}
      {showForm ? (
        <form className="flex flex-wrap gap-2" onSubmit={(e) => { e.preventDefault(); if (key.trim()) save(key.trim()); }}>
          <input className="input min-w-[14rem] flex-1 font-mono text-sm" type="password" autoComplete="off" placeholder="sk-ant-…" value={key} onChange={(e) => setKey(e.target.value)} />
          <button className="btn-primary" disabled={!key.trim()}>{ownKey ? "Replace" : "Save"}</button>
          {ownKey && <button type="button" className="btn-ghost" onClick={() => save("")}>{owner && settings.family_has_key ? `Remove and use ${owner}'s` : "Remove"}</button>}
          {owner && !ownKey && <button type="button" className="btn-ghost" onClick={() => { setAdding(false); setKey(""); }}>Cancel</button>}
        </form>
      ) : (
        <button type="button" className="btn-ghost" onClick={() => setAdding(true)}><KeyRound size={15} /> Use my own key instead</button>
      )}
      {msg && <p className={msg.ok ? "text-sm text-success" : "alert-error"}>{msg.text}</p>}
    </div>
  );
}

// For someone in a family group: whose key is in use, and what adding one would change.
function FamilyKeyNote({ owner, ownKey, ownerHasKey }) {
  return (
    <p className="rounded-xl bg-accent/10 px-4 py-3 text-sm text-ink/80">
      {ownKey && ownerHasKey ? (
        <><strong className="font-semibold text-ink">Your own key is in use instead of {owner}'s.</strong> Your Claude requests are billed to you. Remove it to go back to {owner}'s key.</>
      ) : ownKey ? (
        <><strong className="font-semibold text-ink">Your own key is in use.</strong> Your Claude requests are billed to you. {owner} hasn't added one to share.</>
      ) : ownerHasKey ? (
        <><strong className="font-semibold text-ink">{owner}'s key is already in use, so you don't need one.</strong> Your Claude requests are billed to {owner}. If you add your own key, it replaces {owner}'s for your account and you pay for your requests.</>
      ) : (
        <><strong className="font-semibold text-ink">You don't need a key.</strong> You're in {owner}'s family, and {owner}'s key works for you as soon as {owner} adds one. If you add your own, it's used instead and you pay for your requests.</>
      )}
    </p>
  );
}

function InstructionsCard({ settings, onSaved }) {
  const [text, setText] = useState(settings.summary_instructions || settings.default_instructions);
  const [saved, setSaved] = useState(false);
  const save = async (value) => {
    const r = await api.put("/claude/settings", { summary_instructions: value });
    onSaved(r.data);
    setText(r.data.summary_instructions || r.data.default_instructions);
    setSaved(true);
    setTimeout(() => setSaved(false), 2000);
  };
  const isDefault = text.trim() === settings.default_instructions.trim();
  return (
    <div className="card space-y-3 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink"><Sparkles size={17} /> Default summary instructions</h2>
      <p className="text-sm text-ink/60">
        What Claude is asked to write for every lecture, unless the class has its own (below). You can also change them for one
        recording when you press Summarize. Times like [12:34] in a summary play the lecture from there.
      </p>
      <textarea className="input min-h-[12rem] font-mono text-xs leading-relaxed" value={text} onChange={(e) => setText(e.target.value)} />
      <div className="flex flex-wrap items-center gap-2">
        <button className="btn-primary" onClick={() => save(text)}>Save</button>
        {!isDefault && <button className="btn-ghost" onClick={() => save("")}>Reset to default</button>}
        {saved && <span className="text-sm text-success">Saved.</span>}
      </div>
    </div>
  );
}

function UsageCard({ usage, settings, onChange, onSettings }) {
  const [amount, setAmount] = useState("");
  const [date, setDate] = useState(localISODate(new Date()));
  const [warn, setWarn] = useState(String(settings.credit_warn_below));
  if (!usage) return null;

  const addTopUp = async (e) => {
    e.preventDefault();
    const n = Number(amount);
    if (!(n > 0)) return;
    await api.post("/claude/topups", { amount_usd: n, date });
    setAmount("");
    onChange();
  };
  const saveWarn = async () => {
    const n = Number(warn);
    if (!(n >= 0)) return;
    const r = await api.put("/claude/settings", { credit_warn_below: n });
    onSettings(r.data);
    onChange();
  };

  const left = summariesLeft(usage.remaining_usd, usage.average_cost_usd);
  const share = usage.added_usd ? Math.max(0, Math.min(1, (usage.remaining_usd ?? 0) / usage.added_usd)) : 0;
  const maxMonth = Math.max(...usage.by_month.map((m) => m.cost_usd), 0.0001);
  const jobs = usage.jobs.slice(0, 30);

  return (
    <div className="card space-y-6 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink"><Wallet size={17} /> Usage and credit</h2>

      {usage.low && (
        <p className="flex items-center gap-2 rounded-lg bg-danger/10 px-3 py-2 text-sm text-danger">
          <AlertTriangle size={15} /> Credit is below {formatCost(usage.warn_below)}. Add more in the{" "}
          <a className="font-semibold underline" href="https://console.anthropic.com/settings/billing" target="_blank" rel="noreferrer">Anthropic Console</a>, then record it here.
        </p>
      )}

      <div className="grid gap-4 sm:grid-cols-3">
        {usage.shared_key_from ? <Stat label="Paid for by" value={usage.shared_key_from} sub="With their key" /> : <Stat label="Credit left (estimate)" value={usage.remaining_usd === null ? "—" : formatCost(usage.remaining_usd)}
          sub={usage.remaining_usd === null ? "Add your top-ups below" : left !== null ? `About ${left} more summaries` : `of ${formatCost(usage.added_usd)} added`} />}
        <Stat label="Spent on summaries" value={formatCost(usage.spent_usd)} sub={`${usage.jobs.filter((j) => j.status === "done").length} summaries`} />
        <Stat label="Tokens" value={formatTokens(usage.input_tokens + usage.output_tokens)}
          sub={`${formatTokens(usage.input_tokens)} in · ${formatTokens(usage.output_tokens)} out`} />
      </div>

      {usage.family?.length > 0 && (
        <p className="text-sm text-ink/60">
          Includes {usage.family.map((f) => `${f.name}: ${formatCost(f.spent_usd)} for ${f.requests} ${f.requests === 1 ? "request" : "requests"}`).join(", ")}.
        </p>
      )}

      {usage.remaining_usd !== null && !usage.shared_key_from && (
        <div>
          <div className="h-2.5 overflow-hidden rounded-full bg-wash" title={`${formatCost(usage.remaining_usd)} of ${formatCost(usage.added_usd)} left`}>
            <div className={`h-full rounded-full ${usage.low ? "bg-danger" : "bg-accent"}`} style={{ width: `${share * 100}%` }} />
          </div>
          <p className="mt-1 text-xs text-ink/50">
            Anthropic doesn't share your balance with apps, so this is the top-ups you've entered minus what CourseLoad has spent.
            Check the real balance in the <a className="underline" href="https://console.anthropic.com/settings/billing" target="_blank" rel="noreferrer">Console</a>.
          </p>
        </div>
      )}

      {usage.by_month.length > 0 && (
        <div>
          <p className="mb-2 text-sm font-semibold text-ink">Cost by month</p>
          <div className="flex h-32 items-end gap-3 border-b border-line pb-px">
            {usage.by_month.map((m) => (
              <div key={m.month} className="group relative flex h-full flex-1 max-w-[4rem] flex-col justify-end">
                <span className="mb-1 text-center text-[11px] tabular-nums text-ink/60">{formatCost(m.cost_usd)}</span>
                <div className="rounded-t bg-accent/80 transition group-hover:bg-accent" style={{ height: `${Math.max(2, (m.cost_usd / maxMonth) * 80)}%` }} />
                <span className="pointer-events-none absolute -top-12 left-1/2 z-10 hidden -translate-x-1/2 whitespace-nowrap rounded-md bg-ink px-2 py-1 text-xs text-paper group-hover:block">
                  {m.summaries} summaries · {formatTokens(m.input_tokens + m.output_tokens)} tokens
                </span>
              </div>
            ))}
          </div>
          <div className="mt-1 flex gap-3">
            {usage.by_month.map((m) => <span key={m.month} className="flex-1 max-w-[4rem] text-center text-[11px] text-ink/50">{monthLabel(m.month)}</span>)}
          </div>
        </div>
      )}

      {jobs.length > 0 && (
        <div>
          <p className="mb-2 text-sm font-semibold text-ink">Each request</p>
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="text-left text-xs text-ink/50">
                  <th className="py-1 pr-3 font-semibold">Recording</th>
                  <th className="py-1 pr-3 font-semibold">Date</th>
                  <th className="py-1 pr-3 text-right font-semibold">Tokens in / out</th>
                  <th className="py-1 text-right font-semibold">Cost</th>
                </tr>
              </thead>
              <tbody className="divide-y divide-line/70">
                {jobs.map((j) => (
                  <tr key={j.id}>
                    <td className="max-w-[14rem] truncate py-1.5 pr-3 text-ink">
                      {j.recording_id ? <Link to={`/recordings/${j.recording_id}`} className="hover:text-accent">{j.recording_title || "Recording"}</Link> : j.study_guide_id ? <span>{j.recording_title || "Study guide"}</span> : <span className="text-ink/50">{j.recording_title || "Deleted"}</span>}
                      {j.status !== "done" && <span className={`ml-2 text-xs ${j.status === "failed" ? "text-danger" : "text-ink/50"}`}>{j.status === "queued" ? "in progress" : "failed"}</span>}
                      <div className="text-xs text-ink/45">{JOB_KINDS[j.kind] || "Summary"} · {settings.models?.find((m) => m.id === j.model)?.name || j.model}, {j.mode === "standard" ? "standard" : "batch"}</div>
                    </td>
                    <td className="whitespace-nowrap py-1.5 pr-3 text-ink/60">{new Date(j.created_at + "Z").toLocaleDateString()}</td>
                    <td className="whitespace-nowrap py-1.5 pr-3 text-right tabular-nums text-ink/60">{formatTokens(j.input_tokens)} / {formatTokens(j.output_tokens)}</td>
                    <td className="whitespace-nowrap py-1.5 text-right tabular-nums text-ink">{j.status === "queued" ? "…" : formatCost(j.cost_usd)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      <div className={`space-y-3 border-t border-line/70 pt-4 ${usage.shared_key_from ? "hidden" : ""}`}>
        <p className="text-sm font-semibold text-ink">Credit you've added</p>
        <form className="flex flex-wrap items-end gap-2" onSubmit={addTopUp}>
          <label className="w-28"><span className="label">Amount ($)</span>
            <input className="input" type="number" min="0.01" step="0.01" value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="10" />
          </label>
          <label><span className="label">Date</span>
            <input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} />
          </label>
          <button className="btn-primary" disabled={!(Number(amount) > 0)}><Plus size={15} /> Add</button>
        </form>
        {usage.topups.length > 0 && (
          <ul className="divide-y divide-line/70 text-sm">
            {usage.topups.map((t) => (
              <li key={t.id} className="flex items-center justify-between py-1.5">
                <span className="text-ink">{formatCost(t.amount_usd)} <span className="text-ink/50">· {t.date}</span></span>
                <button className="icon-btn hover:!text-danger" aria-label="Remove this top-up" onClick={() => api.delete(`/claude/topups/${t.id}`).then(onChange)}>
                  <Trash2 size={15} />
                </button>
              </li>
            ))}
          </ul>
        )}
        <label className="flex flex-wrap items-center gap-2 text-sm text-ink/70">
          Warn me when credit is below $
          <input className="input !w-24 !py-1" type="number" min="0" step="0.5" value={warn} onChange={(e) => setWarn(e.target.value)} onBlur={saveWarn} />
        </label>
      </div>
    </div>
  );
}

function Stat({ label, value, sub }) {
  return (
    <div className="rounded-xl bg-wash/60 p-4">
      <p className="text-xs font-semibold uppercase tracking-wide text-ink/50">{label}</p>
      <p className="mt-1 font-display text-3xl tabular-nums text-ink">{value}</p>
      <p className="mt-0.5 text-xs text-ink/55">{sub}</p>
    </div>
  );
}
