import { useEffect, useState } from "react";
import { RefreshCw, Link2, Trash2, Plus, ChevronDown } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";

export const KINDS = {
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
  const { classes, allClasses, loadAll } = useData();
  const [open, setOpen] = useState(null); // id of the source whose details are showing
  const [sources, setSources] = useState([]);
  const [adding, setAdding] = useState(false);
  const [form, setForm] = useState({ kind: "canvas_feed", label: "", url: "", token: "", class_id: "" });
  const [busy, setBusy] = useState(null);
  const [msg, setMsg] = useState(null);

  const load = async () => setSources((await api.get("/sync/sources")).data);
  useEffect(() => { load().catch(() => {}); }, []);

  const report = (r) => {
    if (!r.ok) return setMsg({ ok: false, text: r.error });
    let extra = r.classes_created?.length ? ` New classes: ${r.classes_created.join(", ")}.` : "";
    if (r.skipped) extra += ` ${r.skipped} skipped.`;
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

  const replaceSource = (src) => setSources((prev) => prev.map((x) => (x.id === src.id ? src : x)));

  const toggleIncludeNew = async (s) => {
    replaceSource((await api.patch(`/sync/sources/${s.id}`, { include_new: !s.include_new })).data);
  };

  const setCourse = async (s, c, change) => {
    const body = { course: c.course, ...change };
    if (change.skip === true && c.count > 0) {
      body.remove_existing = confirm(
        `Stop syncing ${c.course}.\n\nAlso remove the ${c.count} assignment${c.count === 1 ? "" : "s"} it already added? ` +
          "Anything you've started, finished or attached files to is kept.\n\nOK removes them, Cancel keeps them."
      );
    }
    setBusy(`${s.id}|${c.course}`);
    setMsg(null);
    try {
      const res = await api.patch(`/sync/sources/${s.id}/course`, body);
      replaceSource(res.data.source);
      if (res.data.result) report(res.data.result);
      else if (res.data.moved) setMsg({ ok: true, text: `Moved ${res.data.moved} assignment${res.data.moved === 1 ? "" : "s"}.` });
      else if (res.data.removed || res.data.kept)
        setMsg({ ok: true, text: `Removed ${res.data.removed}, kept ${res.data.kept} you'd already worked on.` });
      await loadAll();
    } catch (err) {
      setMsg({ ok: false, text: err?.response?.data?.detail || "Couldn't change that course." });
    } finally {
      setBusy(null);
    }
  };

  const kind = KINDS[form.kind];
  const className = (id) => allClasses.find((c) => c.id === id)?.name;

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
            <li key={s.id} className="py-3">
             <div className="flex items-center justify-between gap-3">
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
                <button
                  onClick={() => setOpen(open === s.id ? null : s.id)}
                  className="btn-ghost !px-3 !py-1.5 text-xs"
                  aria-expanded={open === s.id}
                >
                  {s.courses.length ? `${s.courses.filter((c) => !c.skip).length} of ${s.courses.length} courses` : "Details"}
                  <ChevronDown size={14} className={`transition ${open === s.id ? "rotate-180" : ""}`} />
                </button>
                <button onClick={() => run(s.id)} disabled={busy === s.id} className="icon-btn" aria-label="Sync now" title="Sync now">
                  <RefreshCw size={15} className={busy === s.id ? "animate-spin" : ""} />
                </button>
                <button onClick={() => remove(s.id)} className="icon-btn hover:!bg-danger/10 hover:!text-danger" aria-label="Remove" title="Remove">
                  <Trash2 size={15} />
                </button>
              </div>
             </div>
              {open === s.id && <SourceDetails s={s} classes={allClasses} busy={busy} onCourse={setCourse} onIncludeNew={toggleIncludeNew} />}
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

// What one link brought in, course by course, with a switch and a class picker for each.
function SourceDetails({ s, classes, busy, onCourse, onIncludeNew }) {
  const last = s.last_run;
  const multi = s.kind !== "learning_suite_feed";
  return (
    <div className="mt-3 space-y-3 rounded-xl border border-line bg-wash/40 p-4">
      {last ? (
        <p className="text-xs text-ink/60">
          Last sync: {last.added} new, {last.updated} updated{last.skipped ? `, ${last.skipped} skipped` : ""}.
          {last.new_courses?.length ? ` First seen: ${last.new_courses.join(", ")}.` : ""}
        </p>
      ) : (
        <p className="text-xs text-ink/60">Click sync to see which courses this link brings in.</p>
      )}

      {s.courses.length > 0 && (
        <ul className="divide-y divide-line">
          {s.courses.map((c) => {
            const key = `${s.id}|${c.course}`;
            return (
              <li key={c.course} className="flex flex-wrap items-center gap-x-3 gap-y-2 py-2.5">
                <label className="flex min-w-0 flex-1 cursor-pointer items-center gap-2.5">
                  <input
                    type="checkbox"
                    className="h-4 w-4 shrink-0 accent-current"
                    checked={!c.skip}
                    disabled={busy === key}
                    onChange={() => onCourse(s, c, { skip: !c.skip })}
                  />
                  <span className="min-w-0">
                    <span className={`block truncate text-sm font-semibold ${c.skip ? "text-ink/45 line-through" : "text-ink"}`}>
                      {c.course}
                    </span>
                    <span className="block text-xs text-ink/55">
                      {c.skip
                        ? `Skipped${c.in_feed ? `, ${c.in_feed} in the feed` : ""}`
                        : `${c.count} assignment${c.count === 1 ? "" : "s"} imported`}
                    </span>
                  </span>
                </label>
                {!c.skip && (
                  <select
                    aria-label={`Class for ${c.course}`}
                    className="input !w-auto max-w-[14rem] !py-1.5 text-sm"
                    value={c.class_id || ""}
                    disabled={busy === key}
                    onChange={(e) => onCourse(s, c, { class_id: e.target.value })}
                  >
                    {!c.class_id && <option value="">Choose a class</option>}
                    {classes.map((k) => (
                      <option key={k.id} value={k.id}>{k.name}{k.archived ? " (archived)" : ""}</option>
                    ))}
                  </select>
                )}
              </li>
            );
          })}
        </ul>
      )}

      {multi && (
        <label className="flex cursor-pointer items-center gap-2.5 text-sm text-ink/70">
          <input type="checkbox" className="h-4 w-4 accent-current" checked={s.include_new} onChange={() => onIncludeNew(s)} />
          Automatically include courses that show up later
        </label>
      )}
    </div>
  );
}
