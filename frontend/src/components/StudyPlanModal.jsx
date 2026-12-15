import { useEffect, useState } from "react";
import { format, parseISO } from "date-fns";
import { CalendarCheck } from "lucide-react";
import Modal from "./Modal";
import { useData } from "../context/DataContext";
import { useAppearance } from "../lib/theme";
import { planDefaults, todayISO } from "../lib/studyplan";

// Spread review sessions over the days before a test. Shows the dates before saving.
export default function StudyPlanModal({ open, onClose, exam, hasPlan }) {
  const { previewStudyPlan, saveStudyPlan } = useData();
  const { prefs } = useAppearance();
  const [form, setForm] = useState(() => planDefaults(exam));
  const [preview, setPreview] = useState(null);
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (open) setForm(planDefaults(exam));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, exam.id]);

  const body = () => ({
    take_date: form.take_date,
    start_date: form.start_date,
    sessions: Number(form.sessions) || 1,
    minutes: Number(form.minutes) || 30,
    topics: form.topics.split("\n"),
    window_start: form.window_start || null,
    skip_weekdays: prefs.showSunday ? [] : [6],
    today: todayISO(),
  });

  // Live preview whenever the form changes.
  useEffect(() => {
    if (!open || !form.take_date || !form.start_date) return;
    let stale = false;
    const t = setTimeout(async () => {
      try {
        const res = await previewStudyPlan(exam.id, body());
        if (!stale) {
          setPreview(res.sessions);
          setError("");
        }
      } catch (e) {
        if (!stale) {
          setPreview(null);
          setError(e.response?.data?.detail || "Couldn't make a plan with those settings.");
        }
      }
    }, 250);
    return () => {
      stale = true;
      clearTimeout(t);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, form, prefs.showSunday]);

  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e.target.value }));

  const save = async (e) => {
    e.preventDefault();
    setSaving(true);
    try {
      await saveStudyPlan(exam.id, body());
      onClose();
    } catch (err) {
      setError(err.response?.data?.detail || "Couldn't save the plan.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal open={open} onClose={onClose} title={hasPlan ? "Redo study plan" : "Make a study plan"} wide>
      <form onSubmit={save} className="space-y-4">
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
          <label className="block">
            <span className="label">I'll take it on</span>
            <input type="date" className="input" required value={form.take_date} max={exam.due_date} min={form.window_start || undefined} onChange={set("take_date")} />
            <span className="mt-1 block text-[11px] text-ink/55">Due (last day) {format(parseISO(exam.due_date), "EEE MMM d")}</span>
          </label>
          <label className="block">
            <span className="label">Window opens <span className="font-normal text-ink/45">(optional)</span></span>
            <input type="date" className="input" value={form.window_start} max={exam.due_date} onChange={set("window_start")} />
          </label>
          <label className="block">
            <span className="label">Start studying</span>
            <input type="date" className="input" required value={form.start_date} min={todayISO()} max={form.take_date} onChange={set("start_date")} />
          </label>
          <label className="block">
            <span className="label">Sessions</span>
            <input type="number" className="input" min={1} max={30} value={form.sessions} onChange={set("sessions")} />
          </label>
          <label className="block">
            <span className="label">Minutes each</span>
            <input type="number" className="input" min={5} max={600} step={5} value={form.minutes} onChange={set("minutes")} />
          </label>
        </div>
        <label className="block">
          <span className="label">Topics <span className="font-normal text-ink/45">(optional, one per line, one per session)</span></span>
          <textarea className="input min-h-[76px]" value={form.topics} onChange={set("topics")} placeholder={"Ch. 4 cell respiration\nCh. 5 photosynthesis"} />
        </label>

        <div className="rounded-2xl border border-line bg-wash/40 p-3.5">
          <p className="mb-2 flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wide text-ink/60">
            <CalendarCheck size={13} /> Sessions go on your lightest days
          </p>
          {error ? (
            <p className="text-sm text-danger">{error}</p>
          ) : !preview ? (
            <p className="text-sm text-ink/50">Working it out…</p>
          ) : (
            <ol className="space-y-1">
              {preview.map((s, i) => (
                <li key={i} className="flex gap-3 text-sm">
                  <span className="w-24 flex-shrink-0 font-semibold tabular-nums text-ink">{format(parseISO(s.date), "EEE MMM d")}</span>
                  <span className="truncate text-ink/75">{s.title.replace(`${exam.title} · `, "")}</span>
                </li>
              ))}
              {preview.length < Number(form.sessions) && (
                <li className="pt-1 text-xs text-ink/55">Only {preview.length} days fit before the test, so that's how many sessions you'll get.</li>
              )}
            </ol>
          )}
          {hasPlan && <p className="mt-2 text-xs text-ink/55">Sessions you've finished are kept; unfinished ones are replaced.</p>}
        </div>

        <div className="flex justify-end gap-2">
          <button type="button" onClick={onClose} className="btn-ghost">Cancel</button>
          <button type="submit" className="btn-primary" disabled={saving || !preview || !!error}>
            {saving ? "Saving…" : hasPlan ? "Replace plan" : "Add to planner"}
          </button>
        </div>
      </form>
    </Modal>
  );
}
