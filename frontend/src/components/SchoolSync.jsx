import { useEffect, useState } from "react";
import { RefreshCw, Link2, Trash2, Plus } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";

const KINDS = {
  canvas_feed: {
    name: "Canvas calendar feed",
    help: "In Canvas, open Calendar and click Calendar Feed (bottom right). Copy the link. One feed covers all your Canvas courses.",
    urlLabel: "Feed link",
    placeholder: "https://byu.instructure.com/feeds/calendars/user_….ics",
  },
  learning_suite_feed: {
    name: "Learning Suite course feed",
    help: "In Learning Suite, open a course, go to Schedule, click Get iCalendar Feed and copy the link. Add one per course. Learning Suite refreshes it once a day.",
    urlLabel: "Feed link",
    placeholder: "https://learningsuite.byu.edu/…",
  },
  canvas_api: {
    name: "Canvas access token",
    help: "Optional, adds points and marks work you've submitted as done. In Canvas, go to Account, Settings, New Access Token. Your school may not allow student tokens.",
    urlLabel: "Canvas address",
    placeholder: "https://byu.instructure.com",
  },
};

function timeAgo(iso) {
  if (!iso) return "never";
  const mins = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
  if (mins < 1) return "just now";
  if (mins < 60) return `${mins} min ago`;
  const hrs = Math.round(mins / 60);
  return hrs < 24 ? `${hrs} hr ago` : `${Math.round(hrs / 24)} days ago`;
}

// Settings card for pulling assignments from Canvas and BYU Learning Suite.
export default function SchoolSync() {
  const { classes, loadAll } = useData();
  const [sources, setSources] = useState([]);
  const [adding, setAdding] = useState(false);
  const [form, setForm] = useState({ kind: "canvas_feed", label: "", url: "", token: "", class_id: "" });
  const [busy, setBusy] = useState(null);
  const [msg, setMsg] = useState(null);

  const load = async () => setSources((await api.get("/sync/sources")).data);
  useEffect(() => { load().catch(() => {}); }, []);

  const report = (r) => {
    if (!r.ok) return setMsg({ ok: false, text: r.error });
    const extra = r.classes_created?.length ? ` New classes: ${r.classes_created.join(", ")}.` : "";
    setMsg({ ok: true, text: `Synced: ${r.added} new, ${r.updated} updated.${extra}` });
  };

  const add = async (e) => {
    e.preventDefault();
    setBusy("add");
    setMsg(null);
    try {
      const res = await api.post("/sync/sources", { ...form, class_id: form.class_id || null });
      report(res.data.result);
      setForm({ kind: form.kind, label: "", url: "", token: "", class_id: "" });
      setAdding(false);
      await Promise.all([load(), loadAll()]);
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't add that source." });
    } finally {
      setBusy(null);
    }
  };

  const run = async (id) => {
    setBusy(id);
    setMsg(null);
    try {
      const res = await api.post(`/sync/sources/${id}/run`);
      report(res.data.result);
      await Promise.all([load(), loadAll()]);
    } finally {
      setBusy(null);
    }
  };

  const remove = async (id) => {
    if (!confirm("Stop syncing from this source? Assignments it already added will stay.")) return;
    await api.delete(`/sync/sources/${id}`);
    await load();
  };

  const kind = KINDS[form.kind];
  const className = (id) => classes.find((c) => c.id === id)?.name;

  return (
    <div className="card p-6">
      <h2 className="mb-2 flex items-center gap-2 font-display text-xl text-ink">
        <Link2 size={17} /> Canvas and Learning Suite
      </h2>
      <p className="mb-4 text-sm text-ink/55">
        New and changed assignments come in automatically every few hours. Your progress, status and
        planner days are never overwritten.
      </p>

      {sources.length > 0 && (
        <ul className="mb-4 divide-y divide-line">
          {sources.map((s) => (
            <li key={s.id} className="flex items-center justify-between gap-3 py-3">
              <div className="min-w-0">
                <p className="truncate text-sm font-semibold text-ink">
                  {s.label || KINDS[s.kind]?.name}
                  {s.class_id && className(s.class_id) ? `, ${className(s.class_id)}` : ""}
                </p>
                <p className={`truncate text-xs ${s.last_status?.startsWith("Error") ? "text-danger" : "text-ink/60"}`}>
                  Last sync {timeAgo(s.last_synced_at)}
                  {s.last_status ? `, ${s.last_status.replace(/^(OK|Error): /, "")}` : ""}
                </p>
              </div>
              <div className="flex shrink-0 items-center gap-1">
                <button onClick={() => run(s.id)} disabled={busy === s.id} className="icon-btn" aria-label="Sync now" title="Sync now">
                  <RefreshCw size={15} className={busy === s.id ? "animate-spin" : ""} />
                </button>
                <button onClick={() => remove(s.id)} className="icon-btn hover:!bg-danger/10 hover:!text-danger" aria-label="Remove" title="Remove">
                  <Trash2 size={15} />
                </button>
              </div>
            </li>
          ))}
        </ul>
      )}

      {adding ? (
        <form onSubmit={add} className="space-y-4">
          <div>
            <label className="label">Type</label>
            <select className="input" value={form.kind} onChange={(e) => setForm({ ...form, kind: e.target.value })}>
              {Object.entries(KINDS).map(([k, v]) => <option key={k} value={k}>{v.name}</option>)}
            </select>
            <p className="mt-1.5 text-xs text-ink/50">{kind.help}</p>
          </div>
          <div>
            <label className="label">{kind.urlLabel}</label>
            <input className="input" required value={form.url} placeholder={kind.placeholder}
              onChange={(e) => setForm({ ...form, url: e.target.value })} />
          </div>
          {form.kind === "canvas_api" && (
            <div>
              <label className="label">Access token</label>
              <input type="password" className="input" required value={form.token}
                onChange={(e) => setForm({ ...form, token: e.target.value })} />
            </div>
          )}
          {form.kind === "learning_suite_feed" && (
            <div>
              <label className="label">Which class is this?</label>
              <select className="input" value={form.class_id} onChange={(e) => setForm({ ...form, class_id: e.target.value })}>
                <option value="">Create a new class from the name below</option>
                {classes.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              </select>
            </div>
          )}
          <div>
            <label className="label">Name (optional)</label>
            <input className="input" value={form.label} placeholder={form.kind === "learning_suite_feed" ? "e.g. REL A 275" : ""}
              onChange={(e) => setForm({ ...form, label: e.target.value })} />
          </div>
          <div className="flex gap-2">
            <button type="submit" disabled={busy === "add"} className="btn-primary">
              {busy === "add" ? "Connecting…" : "Connect and sync"}
            </button>
            <button type="button" onClick={() => setAdding(false)} className="btn-ghost">Cancel</button>
          </div>
        </form>
      ) : (
        <button onClick={() => { setAdding(true); setMsg(null); }} className="btn-ghost">
          <Plus size={16} /> Connect a feed
        </button>
      )}

      {msg && (
        <p className={`mt-4 ${msg.ok ? "alert-success" : "alert-error"}`}>{msg.text}</p>
      )}
    </div>
  );
}
