import { useEffect, useState } from "react";
import { Plus, Trash2, X, ChevronUp, ChevronDown } from "lucide-react";
import Modal from "./Modal";
import { ASSIGNMENT_TYPES } from "../lib/constants";

const blank = { name: "", title: "", type: "homework", points: "", due_time: "", lead_days: "", description: "", subtasks: [] };

// Create or edit one template. onSubmit(payload) saves; onDelete is optional.
export default function TemplateFormModal({ open, onClose, initial, onSubmit, onDelete }) {
  const [form, setForm] = useState(blank);
  const [newStep, setNewStep] = useState("");
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (open) {
      setForm(initial ? { ...blank, ...initial, lead_days: initial.lead_days ?? "" } : blank);
      setNewStep("");
      setError("");
    }
  }, [open, initial]);

  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }));
  const steps = form.subtasks || [];
  const setSteps = (next) => setForm((f) => ({ ...f, subtasks: next }));
  const addStep = () => {
    if (!newStep.trim()) return;
    setSteps([...steps, { title: newStep.trim() }]);
    setNewStep("");
  };
  const move = (i, dir) => {
    const j = i + dir;
    if (j < 0 || j >= steps.length) return;
    const next = [...steps];
    [next[i], next[j]] = [next[j], next[i]];
    setSteps(next);
  };

  const submit = async (e) => {
    e.preventDefault();
    if (!form.name.trim()) return setError("Give the template a name.");
    setSaving(true);
    setError("");
    try {
      const pending = newStep.trim() ? [...steps, { title: newStep.trim() }] : steps;
      await onSubmit({
        name: form.name.trim(),
        title: form.title.trim(),
        type: form.type,
        points: form.points,
        due_time: form.due_time,
        lead_days: form.lead_days === "" ? null : Number(form.lead_days),
        description: form.description,
        subtasks: pending,
      });
      onClose();
    } catch (err) {
      setError(err?.response?.data?.detail?.[0]?.msg || err?.response?.data?.detail || "Couldn't save the template.");
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal open={open} onClose={onClose} title={initial?.id ? "Edit template" : "New template"} wide>
      <form onSubmit={submit} className="space-y-4">
        <div className="grid grid-cols-2 gap-4">
          <div>
            <label className="label">Template name</label>
            <input className="input" autoFocus value={form.name} onChange={set("name")} placeholder="Lab report" />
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
        <div>
          <label className="label">Assignment title (optional)</label>
          <input className="input" value={form.title} onChange={set("title")} placeholder="Leave empty to use the template name" />
        </div>
        <div className="grid grid-cols-3 gap-4">
          <div>
            <label className="label">Due time</label>
            <input type="time" className="input" value={form.due_time} onChange={set("due_time")} />
          </div>
          <div>
            <label className="label">Points</label>
            <input className="input" value={form.points} onChange={set("points")} placeholder="100" />
          </div>
          <div>
            <label className="label">Plan to finish</label>
            <div className="flex items-center gap-2">
              <input type="number" min={0} max={60} className="input" value={form.lead_days} onChange={set("lead_days")} placeholder="0" />
              <span className="whitespace-nowrap text-xs text-ink/60">days early</span>
            </div>
          </div>
        </div>
        <div>
          <label className="label">Notes</label>
          <textarea className="input min-h-[70px] resize-y" value={form.description} onChange={set("description")} placeholder="Rubric reminders, where to submit…" />
        </div>

        <div>
          <label className="label">Subtasks</label>
          <p className="mb-2 text-xs text-ink/60">The usual steps. Each new assignment made from this template starts with them as its subtasks.</p>
          <ul className="space-y-1.5">
            {steps.map((s, i) => (
              <li key={i} className="flex items-center gap-2 rounded-xl border border-line bg-surface px-2 py-1.5">
                <span className="w-5 text-right text-xs font-semibold tabular-nums text-ink/50">{i + 1}</span>
                <input
                  className="min-w-0 flex-1 bg-transparent text-sm text-ink outline-none"
                  value={s.title}
                  onChange={(e) => setSteps(steps.map((x, j) => (j === i ? { title: e.target.value } : x)))}
                />
                <button type="button" aria-label="Move up" disabled={i === 0} onClick={() => move(i, -1)} className="icon-btn !h-7 !w-7 disabled:opacity-30">
                  <ChevronUp size={14} />
                </button>
                <button type="button" aria-label="Move down" disabled={i === steps.length - 1} onClick={() => move(i, 1)} className="icon-btn !h-7 !w-7 disabled:opacity-30">
                  <ChevronDown size={14} />
                </button>
                <button type="button" aria-label={`Remove ${s.title}`} onClick={() => setSteps(steps.filter((_, j) => j !== i))} className="icon-btn !h-7 !w-7">
                  <X size={13} />
                </button>
              </li>
            ))}
          </ul>
          <div className="mt-2 flex gap-2">
            <input
              className="input"
              value={newStep}
              onChange={(e) => setNewStep(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") {
                  e.preventDefault();
                  addStep();
                }
              }}
              placeholder="Add a step and press Enter"
            />
            <button type="button" className="btn-ghost !px-4" onClick={addStep} aria-label="Add step">
              <Plus size={16} />
            </button>
          </div>
        </div>

        {error && <p className="alert-error">{String(error)}</p>}

        <div className="flex items-center justify-between pt-2">
          {initial?.id && onDelete ? (
            <button
              type="button"
              onClick={() => onDelete(initial.id)}
              className="inline-flex items-center gap-1.5 rounded-full px-3 py-2 text-sm font-semibold text-danger transition hover:bg-danger/10"
            >
              <Trash2 size={16} /> Delete
            </button>
          ) : (
            <span />
          )}
          <div className="flex gap-2">
            <button type="button" onClick={onClose} className="btn-ghost">
              Cancel
            </button>
            <button type="submit" disabled={saving} className="btn-primary">
              {saving ? "Saving…" : initial?.id ? "Save template" : "Create template"}
            </button>
          </div>
        </div>
      </form>
    </Modal>
  );
}
