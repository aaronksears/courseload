import { useEffect, useState } from "react";
import { CalendarDays, ChevronDown, Plus, RefreshCw, Trash2 } from "lucide-react";
import api from "../lib/api";
import { usePeople } from "../lib/useSchedule";

const COLORS = ["#2D6296", "#A84F2E", "#3F7D58", "#7A4E9E", "#B7791F", "#B23A6B"];
const problem = (err, fallback) => (typeof err?.response?.data?.detail === "string" ? err.response.data.detail : fallback);

function updated(iso) {
  const mins = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000));
  return mins < 1 ? "just now" : mins < 60 ? `${mins} min ago` : new Date(iso).toLocaleString([], { dateStyle: "medium", timeStyle: "short" });
}

function Colors({ value, onChange }) {
  return (
    <div className="flex flex-wrap gap-1" role="radiogroup" aria-label="Color">
      {COLORS.map((c, i) => (
        <button key={c} type="button" role="radio" aria-checked={value === c} aria-label={`Color ${i + 1}`} onClick={() => onChange(c)} className="flex h-10 w-10 items-center justify-center rounded-full">
          <span className={`h-6 w-6 rounded-full ${value === c ? "ring-2 ring-ink ring-offset-2 ring-offset-surface" : ""}`} style={{ backgroundColor: c }} />
        </button>
      ))}
    </div>
  );
}

// Settings: Google Calendar links whose events show in the planners, on Home and in the digest.
export default function CalendarsCard() {
  const [list, setList] = useState(null);
  const [form, setForm] = useState(null); // { url, name, color, shared } while adding
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const family = usePeople().length > 1;
  useEffect(() => { api.get("/calendars").then((r) => setList(r.data)).catch(() => setError("Couldn't load your calendars.")); }, []);

  const act = async (send) => {
    setBusy(true);
    setError("");
    try {
      setList((await send()).data);
      return true;
    } catch (err) {
      setError(problem(err, "That didn't work. Try again."));
      return false;
    } finally {
      setBusy(false);
    }
  };
  const add = async (e) => {
    e.preventDefault();
    if (await act(() => api.post("/calendars", form))) setForm(null);
  };

  return (
    <div id="calendars" className="card scroll-mt-24 space-y-4 p-6">
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink"><CalendarDays size={17} /> Google Calendar</h2>
          <p className="text-sm text-ink/60">
            Events show in your day, week and Home, apart from homework. CourseLoad checks for changes every 30 minutes,
            but Google can take a few hours to pass them on. Nothing here changes your Google Calendar.
          </p>
        </div>
        {list?.length > 0 && (
          <button type="button" className="icon-btn flex-shrink-0" disabled={busy} onClick={() => act(() => api.post("/calendars/refresh"))} aria-label="Check for changes now" title="Check for changes now">
            <RefreshCw size={15} className={busy ? "animate-spin" : ""} />
          </button>
        )}
      </div>

      {list?.length > 0 && (
        <ul className="divide-y divide-line rounded-xl border border-line">
          {list.map((c) => (
            <li key={c.id} className="space-y-2 px-4 py-3">
              <div className="flex items-center gap-3">
                <span className="h-9 w-1.5 flex-shrink-0 rounded-full" style={{ backgroundColor: c.color }} />
                <div className="min-w-0 flex-1">
                  <p className="break-words text-sm font-semibold text-ink">{c.name}</p>
                  <p className="text-xs text-ink/60">{c.events} {c.events === 1 ? "event" : "events"}{c.last_synced_at ? ` · updated ${updated(c.last_synced_at)}` : ""}</p>
                </div>
                <button type="button" className="icon-btn hover:!bg-danger/10 hover:!text-danger" aria-label={`Remove ${c.name}`} title="Remove" disabled={busy}
                  onClick={() => window.confirm(`Remove ${c.name} from CourseLoad? Your Google Calendar isn't changed.`) && act(() => api.delete(`/calendars/${c.id}`))}>
                  <Trash2 size={15} />
                </button>
              </div>
              {c.error && <p className="text-xs text-danger">Couldn't update: {c.error}</p>}
              {family && <Shared checked={c.shared} disabled={busy} onChange={(shared) => act(() => api.patch(`/calendars/${c.id}`, { shared }))} />}
              <Repeating calendar={c} onHidden={(hidden) => setList((l) => l.map((x) => (x.id === c.id ? { ...x, hidden } : x)))} />
            </li>
          ))}
        </ul>
      )}

      {form ? (
        <form onSubmit={add} className="space-y-4">
          <ol className="list-decimal space-y-1 pl-5 text-sm text-ink/70">
            <li>On a computer, open calendar.google.com.</li>
            <li>Point at the calendar's name on the left, click the three dots, then <strong>Settings and sharing</strong>.</li>
            <li>Scroll to <strong>Integrate calendar</strong> and copy <strong>Secret address in iCal format</strong>.</li>
          </ol>
          <p className="text-xs text-ink/60">Some school and work accounts don't offer that address. Anyone with it can read the calendar, so CourseLoad keeps it private.</p>
          <label className="block"><span className="label">Secret address</span>
            <input className="input" required autoFocus autoComplete="off" autoCapitalize="none" placeholder="https://calendar.google.com/calendar/ical/…/basic.ics" value={form.url} onChange={(e) => setForm({ ...form, url: e.target.value })} />
          </label>
          <label className="block"><span className="label">Name</span>
            <input className="input" maxLength={80} placeholder="Campus events" value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
          </label>
          <div><span className="label">Color</span><Colors value={form.color} onChange={(color) => setForm({ ...form, color })} /></div>
          {family && <Shared checked={form.shared} onChange={(shared) => setForm({ ...form, shared })} />}
          <div className="flex gap-2">
            <button className="btn-primary" disabled={busy || !form.url.trim()}>{busy ? "Loading events..." : "Add calendar"}</button>
            <button type="button" className="btn-ghost" onClick={() => { setForm(null); setError(""); }}>Cancel</button>
          </div>
        </form>
      ) : (
        <button type="button" className="btn-ghost" disabled={!list} onClick={() => { setError(""); setForm({ url: "", name: "", color: COLORS[(list?.length || 0) % COLORS.length], shared: true }); }}>
          <Plus size={16} /> Add a calendar
        </button>
      )}
      {error && <p className="alert-error">{error}</p>}
    </div>
  );
}

// A calendar's repeating events, each with a checkbox for whether CourseLoad shows it.
function Repeating({ calendar, onHidden }) {
  const [open, setOpen] = useState(false);
  const [list, setList] = useState(null);
  const [error, setError] = useState("");
  const url = `/calendars/${calendar.id}/series`;
  useEffect(() => {
    if (!open) return;
    api.get(url).then((r) => { setList(r.data); setError(""); }).catch(() => setError("Couldn't load the repeating events. Try again."));
  }, [open, url, calendar.last_synced_at]);
  const set = async (s, hidden) => {
    const mark = (value) => setList((l) => l.map((x) => (x.key === s.key ? { ...x, hidden: value } : x)));
    mark(hidden);
    setError("");
    try {
      const { data } = await api.put(url, { key: s.key, hidden });
      onHidden(data.filter((x) => x.hidden).length);
    } catch (err) {
      mark(!hidden);
      setError(problem(err, "That didn't save. Try again."));
    }
  };
  return (
    <div>
      <button type="button" aria-expanded={open} onClick={() => setOpen(!open)} className="inline-flex min-h-8 items-center gap-1 text-sm font-semibold text-accent hover:underline">
        Repeating events{calendar.hidden > 0 && ` (${calendar.hidden} hidden)`} <ChevronDown size={14} className={`transition ${open ? "rotate-180" : ""}`} />
      </button>
      {open && !list && !error && <p className="py-2 text-sm text-ink/55">Loading…</p>}
      {open && list && (
        <>
          <p className="mt-1 text-xs text-ink/60">Uncheck the ones you don't want in CourseLoad, like classes it already has. New dates stay hidden too.</p>
          {list.length === 0 && <p className="py-2 text-sm text-ink/55">Nothing in this calendar repeats.</p>}
          <ul className="mt-1 max-h-80 overflow-y-auto">
            {list.map((s) => (
              <li key={s.key}>
                <label className="row-link -mx-2 flex items-start gap-2.5 rounded-lg px-2 py-2">
                  <input type="checkbox" className="mt-0.5 h-4 w-4 flex-shrink-0 accent-current" checked={!s.hidden} onChange={(e) => set(s, !e.target.checked)} />
                  <span className="min-w-0">
                    <span className={`block break-words text-sm font-semibold ${s.hidden ? "text-ink/50 line-through" : "text-ink"}`}>{s.title}</span>
                    <span className="block text-xs text-ink/60">{s.when}{s.same_as && <span className="font-semibold text-accent"> · same time as {s.same_as}</span>}</span>
                  </span>
                </label>
              </li>
            ))}
          </ul>
        </>
      )}
      {error && <p role="alert" className="mt-1 text-xs text-danger">{error}</p>}
    </div>
  );
}

function Shared({ checked, disabled, onChange }) {
  return (
    <label className="flex cursor-pointer items-start gap-2.5 text-sm text-ink/75">
      <input type="checkbox" className="mt-0.5 h-4 w-4 flex-shrink-0 accent-current" checked={checked} disabled={disabled} onChange={(e) => onChange(e.target.checked)} />
      <span>Family can see it when you share your day or week. If this is off, you may look free during its events.</span>
    </label>
  );
}
