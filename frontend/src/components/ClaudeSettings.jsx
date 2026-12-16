import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { AlertTriangle, ExternalLink, KeyRound, Plus, Sparkles, Trash2, Wallet } from "lucide-react";
import api from "../lib/api";
import { formatCost, formatTokens, monthLabel, summariesLeft } from "../lib/usage";
import { localISODate } from "../lib/recordings";

// Settings > Claude: API key, default summary instructions, and usage and credit.
export default function ClaudeSettings() {
  const [settings, setSettings] = useState(null);
  const [usage, setUsage] = useState(null);
  const loadUsage = () => api.get("/claude/usage").then((r) => setUsage(r.data)).catch(() => {});
  useEffect(() => {
    api.get("/claude/settings").then((r) => setSettings(r.data)).catch(() => {});
    loadUsage();
  }, []);
  if (!settings) return <p className="text-sm text-ink/50">Loading…</p>;
  return (
    <>
      <KeyCard settings={settings} onSaved={setSettings} />
      <UsageCard usage={usage} settings={settings} onChange={loadUsage} onSettings={setSettings} />
      <InstructionsCard settings={settings} onSaved={setSettings} />
    </>
  );
}

function KeyCard({ settings, onSaved }) {
  const [key, setKey] = useState("");
  const [msg, setMsg] = useState(null);
  const save = async (value) => {
    setMsg(null);
    try {
      const r = await api.put("/claude/settings", { api_key: value });
      onSaved(r.data);
      setKey("");
      setMsg({ ok: true, text: value ? "Saved." : "Removed." });
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't save the key." });
    }
  };
  return (
    <div id="claude" className="card scroll-mt-24 space-y-3 p-6">
      <h2 className="flex items-center gap-2 font-display text-xl text-ink"><KeyRound size={17} /> Anthropic API key</h2>
      <p className="text-sm text-ink/60">
        Summaries use Claude Sonnet 5.5 at the half-price batch rate, billed to your own Anthropic account. Make a key at{" "}
        <a className="font-semibold text-accent hover:underline" href="https://console.anthropic.com/settings/keys" target="_blank" rel="noreferrer">
          console.anthropic.com <ExternalLink size={11} className="inline" />
        </a>
        . It's stored on your CourseLoad server and never shown again.
      </p>
      {settings.has_key && <p className="text-sm text-ink">Key saved, ending in <span className="font-mono">{settings.key_hint.replace("…", "")}</span>.</p>}
      <form className="flex flex-wrap gap-2" onSubmit={(e) => { e.preventDefault(); if (key.trim()) save(key.trim()); }}>
        <input className="input min-w-[14rem] flex-1 font-mono text-sm" type="password" autoComplete="off" placeholder="sk-ant-…" value={key} onChange={(e) => setKey(e.target.value)} />
        <button className="btn-primary" disabled={!key.trim()}>{settings.has_key ? "Replace" : "Save"}</button>
        {settings.has_key && <button type="button" className="btn-ghost" onClick={() => save("")}>Remove</button>}
      </form>
      {msg && <p className={msg.ok ? "text-sm text-success" : "alert-error"}>{msg.text}</p>}
    </div>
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
      <h2 className="flex items-center gap-2 font-display text-xl text-ink"><Sparkles size={17} /> Summary instructions</h2>
      <p className="text-sm text-ink/60">
        What Claude is asked to write for every lecture. A class can have its own (in the class's Edit form), and you can change them for one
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
        <Stat label="Credit left (estimate)" value={usage.remaining_usd === null ? "—" : formatCost(usage.remaining_usd)}
          sub={usage.remaining_usd === null ? "Add your top-ups below" : left !== null ? `About ${left} more summaries` : `of ${formatCost(usage.added_usd)} added`} />
        <Stat label="Spent on summaries" value={formatCost(usage.spent_usd)} sub={`${usage.jobs.filter((j) => j.status === "done").length} summaries`} />
        <Stat label="Tokens" value={formatTokens(usage.input_tokens + usage.output_tokens)}
          sub={`${formatTokens(usage.input_tokens)} in · ${formatTokens(usage.output_tokens)} out`} />
      </div>

      {usage.remaining_usd !== null && (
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
          <p className="mb-2 text-sm font-semibold text-ink">Each summary</p>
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
                      {j.recording_id ? <Link to={`/recordings/${j.recording_id}`} className="hover:text-accent">{j.recording_title || "Recording"}</Link> : <span className="text-ink/50">{j.recording_title || "Deleted"}</span>}
                      {j.status !== "done" && <span className={`ml-2 text-xs ${j.status === "failed" ? "text-danger" : "text-ink/50"}`}>{j.status === "queued" ? "in progress" : "failed"}</span>}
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

      <div className="space-y-3 border-t border-line/70 pt-4">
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
