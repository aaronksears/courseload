import { useEffect, useState } from "react";
import Modal from "./Modal";
import { CLASS_COLOR_PALETTE } from "../lib/constants";
import { Trash2 } from "lucide-react";

const empty = {
  name: "",
  class_number: "",
  section: "",
  professor: "",
  location: "",
  room: "",
  meeting_days: "",
  start_time: "",
  end_time: "",
  term: "",
  credits: "",
  notes: "",
  color: CLASS_COLOR_PALETTE[0],
};

const DAY_OPTIONS = ["Su", "M", "Tu", "W", "Th", "F", "Sa"];

export default function ClassFormModal({ open, onClose, initial, onSubmit, onDelete }) {
  const [form, setForm] = useState(empty);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    if (open) {
      setForm(
        initial
          ? { ...empty, ...initial }
          : { ...empty, color: CLASS_COLOR_PALETTE[Math.floor(Math.random() * CLASS_COLOR_PALETTE.length)] }
      );
      setError("");
    }
  }, [open, initial]);

  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }));

  const toggleDay = (day) => {
    setForm((f) => {
      const days = f.meeting_days ? f.meeting_days.split(",") : [];
      const has = days.includes(day);
      const next = has ? days.filter((d) => d !== day) : [...days, day];
      return { ...f, meeting_days: next.join(",") };
    });
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    if (!form.name.trim()) return setError("Give the class a name.");
    setSaving(true);
    setError("");
    try {
      const { id, owner_id, ...payload } = form;
      await onSubmit(payload);
      onClose();
    } catch (err) {
      setError(err?.response?.data?.detail || "Something went wrong saving this class.");
    } finally {
      setSaving(false);
    }
  };

  const selectedDays = form.meeting_days ? form.meeting_days.split(",") : [];

  return (
    <Modal open={open} onClose={onClose} title={initial ? "Edit class" : "Add a class"} wide>
      <form onSubmit={handleSubmit} className="space-y-4">
        <div className="grid grid-cols-2 gap-4">
          <div className="col-span-2">
            <label className="label">Class name</label>
            <input className="input" value={form.name} onChange={set("name")} placeholder="Organic Chemistry II" autoFocus />
          </div>
          <div>
            <label className="label">Class number</label>
            <input className="input" value={form.class_number} onChange={set("class_number")} placeholder="CHEM 202" />
          </div>
          <div>
            <label className="label">Section</label>
            <input className="input" value={form.section} onChange={set("section")} placeholder="003" />
          </div>
          <div>
            <label className="label">Professor</label>
            <input className="input" value={form.professor} onChange={set("professor")} placeholder="Dr. Alvarez" />
          </div>
          <div>
            <label className="label">Term</label>
            <input className="input" value={form.term} onChange={set("term")} placeholder="Fall 2026" />
          </div>
          <div>
            <label className="label">Building / location</label>
            <input className="input" value={form.location} onChange={set("location")} placeholder="Chemistry Hall" />
          </div>
          <div>
            <label className="label">Room #</label>
            <input className="input" value={form.room} onChange={set("room")} placeholder="204" />
          </div>
          <div>
            <label className="label">Start time</label>
            <input type="time" className="input" value={form.start_time} onChange={set("start_time")} />
          </div>
          <div>
            <label className="label">End time</label>
            <input type="time" className="input" value={form.end_time} onChange={set("end_time")} />
          </div>
          <div>
            <label className="label">Credits</label>
            <input className="input" value={form.credits} onChange={set("credits")} placeholder="4" />
          </div>
        </div>

        <div>
          <label className="label">Meeting days</label>
          <div className="flex flex-wrap gap-2">
            {DAY_OPTIONS.map((d) => (
              <button
                type="button"
                key={d}
                onClick={() => toggleDay(d)}
                className={`h-9 w-9 rounded-xl text-xs font-bold transition ${
                  selectedDays.includes(d)
                    ? "bg-gradient-to-br from-violet-600 to-fuchsia-500 text-white shadow-soft"
                    : "bg-purple-50 text-ink/50 hover:bg-purple-100"
                }`}
              >
                {d}
              </button>
            ))}
          </div>
        </div>

        <div>
          <label className="label">Color</label>
          <div className="flex flex-wrap gap-2">
            {CLASS_COLOR_PALETTE.map((c) => (
              <button
                type="button"
                key={c}
                onClick={() => setForm((f) => ({ ...f, color: c }))}
                className="h-8 w-8 rounded-full ring-offset-2 transition"
                style={{ backgroundColor: c, boxShadow: form.color === c ? `0 0 0 2px white, 0 0 0 4px ${c}` : "none" }}
              />
            ))}
          </div>
        </div>

        <div>
          <label className="label">Notes</label>
          <textarea className="input min-h-[70px]" value={form.notes} onChange={set("notes")} placeholder="Textbook, office hours, syllabus links…" />
        </div>

        {error && <p className="rounded-xl bg-red-50 px-3 py-2 text-sm text-red-600">{error}</p>}

        <div className="flex items-center justify-between pt-2">
          {initial && onDelete ? (
            <button
              type="button"
              onClick={() => onDelete(initial.id)}
              className="flex items-center gap-1.5 rounded-xl px-3 py-2 text-sm font-semibold text-red-500 transition hover:bg-red-50"
            >
              <Trash2 size={16} /> Delete class
            </button>
          ) : (
            <span />
          )}
          <div className="flex gap-2">
            <button type="button" onClick={onClose} className="btn-ghost">
              Cancel
            </button>
            <button type="submit" disabled={saving} className="btn-primary">
              {saving ? "Saving…" : initial ? "Save changes" : "Create class"}
            </button>
          </div>
        </div>
      </form>
    </Modal>
  );
}
