import { useEffect, useState } from "react";
import Modal from "./Modal";
import { ASSIGNMENT_TYPES } from "../lib/constants";
import { Trash2, Repeat, LayoutTemplate, ListChecks } from "lucide-react";
import { addDays, format } from "date-fns";
import TemplateFormModal from "./TemplateFormModal";
import { parseISO } from "date-fns";
import RepeatPicker from "./RepeatPicker";
import { useData } from "../context/DataContext";
import { pyWeekday } from "../lib/recurrence";

const empty = {
  title: "",
  type: "homework",
  due_date: "",
  due_time: "",
  preferred_date: "",
  points: "",
  description: "",
  class_id: "",
};

const noRepeat = { freq: "none", weekdays: [], until: "" };
// Fields that "apply to the later ones in this series" copies; dates stay per assignment.
const SERIES_FIELDS = ["title", "type", "description", "due_time", "points"];

export default function AssignmentFormModal({
  open,
  onClose,
  classes,
  initial,
  defaultClassId,
  onSubmit,
  onDelete,
  lockClass,
}) {
  const [form, setForm] = useState(empty);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [repeat, setRepeat] = useState(noRepeat);
  const [applyToSeries, setApplyToSeries] = useState(false);
  const { createSeries, updateSeries, templates, applyTemplate, createTemplate } = useData();
  const [templateId, setTemplateId] = useState(null);
  const [savingTemplate, setSavingTemplate] = useState(null); // prefilled template being saved
  const template = templates.find((t) => t.id === templateId);

  useEffect(() => {
    if (open) {
      setRepeat(noRepeat);
      setApplyToSeries(false);
      setTemplateId(null);
      if (initial) {
        setForm({
          title: initial.title || "",
          type: initial.type || "homework",
          due_date: initial.due_date || "",
          due_time: initial.due_time || "",
          preferred_date: initial.preferred_date || "",
          points: initial.points || "",
          description: initial.description || "",
          class_id: initial.class_id || defaultClassId || (classes[0] && classes[0].id) || "",
        });
      } else {
        setForm({
          ...empty,
          class_id: defaultClassId || (classes[0] && classes[0].id) || "",
        });
      }
      setError("");
    }
  }, [open, initial, defaultClassId, classes]);

  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }));

  const preferredFor = (due, t) => (due && t?.lead_days ? format(addDays(parseISO(due), -t.lead_days), "yyyy-MM-dd") : "");

  // Picking a template fills the form; anything you already typed in the title stays.
  const pickTemplate = (t) => {
    if (!t || t.id === templateId) {
      setTemplateId(null);
      return;
    }
    const prev = template;
    setTemplateId(t.id);
    setForm((f) => ({
      ...f,
      title: !f.title.trim() || f.title === (prev?.title || prev?.name) ? t.title || t.name : f.title,
      type: t.type,
      description: t.description || f.description,
      points: t.points || f.points,
      due_time: t.due_time || f.due_time,
      preferred_date: preferredFor(f.due_date, t) || f.preferred_date,
    }));
  };

  const setDueDate = (e) => {
    const due = e.target.value;
    setForm((f) => ({ ...f, due_date: due, preferred_date: template?.lead_days ? preferredFor(due, template) : f.preferred_date }));
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (!form.title.trim()) return setError("Give the assignment a name.");
    if (!form.due_date) return setError("A due date is required.");
    if (!form.class_id) return setError("Pick which class this belongs to.");
    const repeating = !initial && repeat.freq !== "none";
    if (repeating && !repeat.until) return setError("Pick the date the repeats end.");
    setSaving(true);
    setError("");
    const payload = {
      title: form.title.trim(),
      type: form.type,
      due_date: form.due_date,
      due_time: form.due_time,
      preferred_date: form.preferred_date || null,
      points: form.points,
      description: form.description,
    };
    try {
      if (repeating) {
        const weekdays = repeat.weekdays.length ? repeat.weekdays : [pyWeekday(parseISO(form.due_date))];
        await createSeries(form.class_id, payload, { freq: repeat.freq, weekdays, until: repeat.until }, templateId);
      } else if (templateId) {
        await applyTemplate(templateId, form.class_id, payload);
      } else if (initial?.series_id && applyToSeries) {
        const shared = Object.fromEntries(SERIES_FIELDS.map((k) => [k, payload[k]]));
        const own = Object.fromEntries(Object.entries(payload).filter(([k]) => !SERIES_FIELDS.includes(k)));
        await onSubmit(form.class_id, own);
        await updateSeries(initial.series_id, initial.due_date, shared);
      } else {
        await onSubmit(form.class_id, payload);
      }
      onClose();
    } catch (err) {
      setError(err?.response?.data?.detail || "Something went wrong saving this assignment.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal open={open} onClose={onClose} title={initial ? "Edit assignment" : "New assignment"} wide>
      <form onSubmit={handleSubmit} className="space-y-4">
        {!initial && templates.length > 0 && (
          <div>
            <span className="label flex items-center gap-1.5">
              <LayoutTemplate size={13} /> Start from a template
            </span>
            <div className="flex flex-wrap gap-2">
              {templates.map((t) => (
                <button
                  type="button"
                  key={t.id}
                  aria-pressed={templateId === t.id}
                  onClick={() => pickTemplate(t)}
                  className={`rounded-full px-3.5 py-1.5 text-sm font-semibold transition ${
                    templateId === t.id ? "bg-accent text-accent-ink" : "border border-line bg-surface text-ink/70 hover:border-ink/30 hover:text-ink"
                  }`}
                >
                  {t.name}
                </button>
              ))}
            </div>
            {template?.subtasks?.length > 0 && (
              <p className="mt-2 flex items-center gap-1.5 text-xs text-ink/60">
                <ListChecks size={13} /> Starts with {template.subtasks.length} subtasks: {template.subtasks.map((s) => s.title).join(", ")}
              </p>
            )}
          </div>
        )}

        <div>
          <label className="label">Title</label>
          <input className="input" value={form.title} onChange={set("title")} placeholder="Problem Set 4" autoFocus />
        </div>

        <div className="grid grid-cols-2 gap-4">
          <div>
            <label className="label">Class</label>
            <select className="input" value={form.class_id} onChange={set("class_id")} disabled={lockClass}>
              {classes.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.name}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label className="label">Type</label>
            <select className="input" value={form.type} onChange={set("type")}>
              {Object.entries(ASSIGNMENT_TYPES).map(([key, v]) => (
                <option key={key} value={key}>
                  {v.label}
                </option>
              ))}
            </select>
          </div>
        </div>

        <div className="grid grid-cols-3 gap-4">
          <div>
            <label className="label">Due date</label>
            <input type="date" className="input" value={form.due_date} onChange={setDueDate} />
          </div>
          <div>
            <label className="label">Due time</label>
            <input type="time" className="input" value={form.due_time} onChange={set("due_time")} />
          </div>
          <div>
            <label className="label">Points</label>
            <input className="input" value={form.points} onChange={set("points")} placeholder="10" />
          </div>
        </div>

        <div>
          <label className="label">My preferred due date (optional)</label>
          <input type="date" className="input" value={form.preferred_date} onChange={set("preferred_date")} />
          <p className="mt-1 text-xs text-ink/55">Get it done before the real deadline, this drives the "preferred date" toggle.</p>
        </div>

        <div>
          <label className="label">Description / notes</label>
          <textarea
            className="input min-h-[90px] resize-y"
            value={form.description}
            onChange={set("description")}
            placeholder="Add details, chapters, instructions…"
          />
        </div>

        {!initial && <RepeatPicker value={repeat} onChange={setRepeat} dueDate={form.due_date} />}

        {initial?.series_id && (
          <label className="flex cursor-pointer items-start gap-3 rounded-2xl border border-line bg-wash/40 p-4">
            <input
              type="checkbox"
              className="mt-0.5 h-4 w-4 accent-[rgb(var(--accent))]"
              checked={applyToSeries}
              onChange={(e) => setApplyToSeries(e.target.checked)}
            />
            <span>
              <span className="flex items-center gap-1.5 text-sm font-semibold text-ink">
                <Repeat size={14} /> Also change the later ones in this series
              </span>
              <span className="block text-xs text-ink/60">
                Copies the title, type, time, points and notes. Dates stay as they are. Use {"{n}"} in the title to keep them numbered.
              </span>
            </span>
          </label>
        )}

        {error && <p className="alert-error">{error}</p>}

        <div className="flex items-center justify-between pt-2">
          {initial && onDelete ? (
            <button
              type="button"
              onClick={() => onDelete(initial.id)}
              className="inline-flex items-center gap-1.5 rounded-full px-3 py-2 text-sm font-semibold text-danger transition hover:bg-danger/10"
            >
              <Trash2 size={16} /> Delete
            </button>
          ) : (
            <button
              type="button"
              onClick={() =>
                setSavingTemplate({
                  name: form.title.replace("{n}", "").trim(),
                  title: "",
                  type: form.type,
                  points: form.points,
                  due_time: form.due_time,
                  lead_days:
                    form.preferred_date && form.due_date
                      ? Math.max(0, Math.round((parseISO(form.due_date) - parseISO(form.preferred_date)) / 86400000))
                      : "",
                  description: form.description,
                  subtasks: template?.subtasks || [],
                })
              }
              className="inline-flex items-center gap-1.5 rounded-full px-3 py-2 text-sm font-semibold text-ink/60 transition hover:bg-wash hover:text-ink"
            >
              <LayoutTemplate size={15} /> Save as template
            </button>
          )}
          <div className="flex gap-2">
            <button type="button" onClick={onClose} className="btn-ghost">
              Cancel
            </button>
            <button type="submit" disabled={saving} className="btn-primary">
              {saving ? "Saving…" : initial ? "Save changes" : repeat.freq !== "none" ? "Add series" : "Add assignment"}
            </button>
          </div>
        </div>
      </form>
      <TemplateFormModal
        open={!!savingTemplate}
        onClose={() => setSavingTemplate(null)}
        initial={savingTemplate}
        onSubmit={async (payload) => {
          const t = await createTemplate(payload);
          setTemplateId(t.id);
        }}
      />
    </Modal>
  );
}
