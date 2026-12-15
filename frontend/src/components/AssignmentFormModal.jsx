import { useEffect, useState } from "react";
import Modal from "./Modal";
import { ASSIGNMENT_TYPES } from "../lib/constants";
import { Trash2 } from "lucide-react";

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

  useEffect(() => {
    if (open) {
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

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (!form.title.trim()) return setError("Give the assignment a name.");
    if (!form.due_date) return setError("A due date is required.");
    if (!form.class_id) return setError("Pick which class this belongs to.");
    setSaving(true);
    setError("");
    try {
      await onSubmit(form.class_id, {
        title: form.title.trim(),
        type: form.type,
        due_date: form.due_date,
        due_time: form.due_time,
        preferred_date: form.preferred_date || null,
        points: form.points,
        description: form.description,
      });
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
            <input type="date" className="input" value={form.due_date} onChange={set("due_date")} />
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
          <p className="mt-1 text-xs text-ink/40">Get it done before the real deadline — this drives the "preferred date" toggle.</p>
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

        {error && <p className="rounded-xl bg-red-50 px-3 py-2 text-sm text-red-600">{error}</p>}

        <div className="flex items-center justify-between pt-2">
          {initial && onDelete ? (
            <button
              type="button"
              onClick={() => onDelete(initial.id)}
              className="flex items-center gap-1.5 rounded-xl px-3 py-2 text-sm font-semibold text-red-500 transition hover:bg-red-50"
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
              {saving ? "Saving…" : initial ? "Save changes" : "Add assignment"}
            </button>
          </div>
        </div>
      </form>
    </Modal>
  );
}
