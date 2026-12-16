import { useEffect, useState } from "react";
import { CalendarRange, Plus, X } from "lucide-react";
import api from "../lib/api";
import { loadTerms } from "../lib/terms";

// Settings > Recordings: first and last day of class for each term, and days
// with no class, so each class page can list its lectures.
export default function TermDatesCard() {
  const [terms, setTerms] = useState(null);
  useEffect(() => { api.get("/terms").then((r) => setTerms(r.data)).catch(() => setTerms([])); }, []);

  return (
    <div id="terms" className="card scroll-mt-24 space-y-4 p-6">
      <div>
        <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink"><CalendarRange size={17} /> Term dates</h2>
        <p className="text-sm text-ink/60">
          Each class page lists every lecture between these dates on the class's meeting days, skipping days off.
        </p>
      </div>
      {terms === null ? (
        <p className="text-sm text-ink/50">Loading…</p>
      ) : terms.length === 0 ? (
        <p className="text-sm text-ink/50">Give your classes a term (like "Winter 2027") and it shows up here.</p>
      ) : (
        terms.map((t) => <TermRow key={t.name} term={t} />)
      )}
    </div>
  );
}

function TermRow({ term }) {
  const [start, setStart] = useState(term.start_date || "");
  const [end, setEnd] = useState(term.end_date || "");
  const [off, setOff] = useState(term.days_off || []);
  const [msg, setMsg] = useState(null);
  const [dirty, setDirty] = useState(false);
  const touch = (fn) => (...a) => { setDirty(true); setMsg(null); fn(...a); };

  const save = async () => {
    try {
      const r = await api.put(`/terms/${encodeURIComponent(term.name)}`, {
        start_date: start || null,
        end_date: end || null,
        days_off: off.filter((d) => d.start).map((d) => ({ ...d, end: d.end || null })),
      });
      setOff(r.data.days_off);
      loadTerms(true);
      setDirty(false);
      setMsg({ ok: true, text: "Saved." });
    } catch (err) {
      const d = err?.response?.data?.detail;
      setMsg({ ok: false, text: typeof d === "string" ? d : Array.isArray(d) ? d[0]?.msg?.replace(/^Value error, /, "") : "Couldn't save." });
    }
  };

  const setDay = (i, patch) => setOff((list) => list.map((d, j) => (j === i ? { ...d, ...patch } : d)));

  return (
    <div className="space-y-3 rounded-xl border border-line p-4">
      <p className="font-semibold text-ink">{term.name}</p>
      <div className="grid gap-3 sm:grid-cols-2">
        <label><span className="label">First day of class</span>
          <input type="date" className="input" value={start} onChange={touch((e) => setStart(e.target.value))} />
        </label>
        <label><span className="label">Last day of class</span>
          <input type="date" className="input" value={end} onChange={touch((e) => setEnd(e.target.value))} />
        </label>
      </div>
      <div>
        <span className="label">Days off</span>
        <div className="space-y-2">
          {off.map((d, i) => (
            <div key={i} className="flex flex-wrap items-center gap-2">
              <input type="date" className="input !w-auto" value={d.start} onChange={touch((e) => setDay(i, { start: e.target.value }))} aria-label="From" />
              <span className="text-sm text-ink/50">to</span>
              <input type="date" className="input !w-auto" value={d.end === d.start ? "" : d.end || ""} onChange={touch((e) => setDay(i, { end: e.target.value }))} aria-label="To (optional)" />
              <input className="input min-w-[8rem] flex-1" placeholder="Spring break" value={d.label} onChange={touch((e) => setDay(i, { label: e.target.value }))} />
              <button className="icon-btn hover:!text-danger" onClick={touch(() => setOff((l) => l.filter((_, j) => j !== i)))} aria-label="Remove this day off"><X size={16} /></button>
            </div>
          ))}
          <button className="text-sm font-semibold text-accent hover:underline" onClick={touch(() => setOff((l) => [...l, { start: "", end: "", label: "" }]))}>
            <Plus size={13} className="inline" /> Add a day off
          </button>
        </div>
      </div>
      <div className="flex items-center gap-3">
        <button className="btn-primary" onClick={save} disabled={!dirty}>Save</button>
        {msg && <span className={msg.ok ? "text-sm text-success" : "text-sm text-danger"}>{msg.text}</span>}
      </div>
    </div>
  );
}
