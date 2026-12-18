import { useEffect, useState } from "react";
import Modal from "./Modal";
import { CLASS_COLOR_PALETTE } from "../lib/constants";
import { Trash2, Plus } from "lucide-react";
import { siteHref } from "../lib/links";
import { useTerms } from "../lib/terms";
import { useData } from "../context/DataContext";
import { termSortKey } from "../lib/termStatus";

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
  site_url: "",
  nicknames: "",
  summary_instructions: "",
  color: CLASS_COLOR_PALETTE[0],
};

const DAY_OPTIONS = ["Su", "M", "Tu", "W", "Th", "F", "Sa"];

export default function ClassFormModal({ open, onClose, initial, onSubmit, onDelete }) {
  const [form, setForm] = useState(empty);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [newTerm, setNewTerm] = useState(false);
  const saved = useTerms();
  const { terms: classTerms } = useData();
  // Every term you have, newest first, so a class joins one instead of a typo making another.
  const termNames = [...new Set([...(saved || []).map((t) => t.name), ...classTerms, initial?.term].filter(Boolean))]
    .sort((a, b) => termSortKey(b) - termSortKey(a) || a.localeCompare(b));

  useEffect(() => {
    if (open) {
      setForm(
        initial
          ? { ...empty, ...initial }
          : { ...empty, color: CLASS_COLOR_PALETTE[Math.floor(Math.random() * CLASS_COLOR_PALETTE.length)] }
      );
      setError("");
      setNewTerm(false);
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
    const site = (form.site_url || "").trim();
    if (site && !siteHref(site)) return setError("That course site doesn't look like a web address.");
    setSaving(true);
    setError("");
    try {
      const { id, owner_id, ...payload } = form;
      payload.site_url = site ? siteHref(site) : "";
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
            {newTerm || termNames.length === 0 ? (
              <input className="input" value={form.term} onChange={set("term")} placeholder="Fall 2026" autoFocus={newTerm} />
            ) : (
              <select
                className="input"
                value={form.term}
                onChange={(e) => (e.target.value === "__new" ? (setNewTerm(true), setForm((f) => ({ ...f, term: "" }))) : set("term")(e))}
              >
                <option value="">No term</option>
                {termNames.map((t) => <option key={t} value={t}>{t}</option>)}
                <option value="__new">New term…</option>
              </select>
            )}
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
                aria-pressed={selectedDays.includes(d)}
                className={`h-10 w-10 rounded-full text-xs font-semibold transition ${
                  selectedDays.includes(d)
                    ? "bg-accent text-accent-ink"
                    : "border border-line bg-surface text-ink/65 hover:border-ink/30 hover:text-ink"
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
                aria-label={`Class color ${c}`}
                aria-pressed={form.color === c}
                className="h-8 w-8 rounded-full transition hover:scale-110"
                style={{ backgroundColor: c, boxShadow: form.color === c ? `0 0 0 2px rgb(var(--surface)), 0 0 0 4px ${c}` : "none" }}
              />
            ))}
            {/* Any color: the native picker sits invisibly over a dashed swatch. */}
            {(() => {
              const custom = !CLASS_COLOR_PALETTE.includes(form.color);
              return (
                <label
                  title="Pick any color"
                  className="relative flex h-8 w-8 cursor-pointer items-center justify-center rounded-full border-2 border-dashed border-ink/30 text-ink/60 transition hover:scale-110"
                  style={custom ? { backgroundColor: form.color, borderStyle: "solid", borderColor: "transparent", boxShadow: `0 0 0 2px rgb(var(--surface)), 0 0 0 4px ${form.color}` } : undefined}
                >
                  {!custom && <Plus size={14} />}
                  <input
                    type="color"
                    aria-label="Custom class color"
                    value={/^#[0-9a-f]{6}$/i.test(form.color) ? form.color : "#888888"}
                    onChange={(e) => setForm((f) => ({ ...f, color: e.target.value.toUpperCase() }))}
                    className="absolute inset-0 h-full w-full cursor-pointer opacity-0"
                  />
                </label>
              );
            })()}
          </div>
        </div>

        <div>
          <label className="label">Nicknames <span className="font-normal text-ink/45">(for quick add, comma-separated)</span></label>
          <input className="input" value={form.nicknames || ""} onChange={set("nicknames")} placeholder="orgo, ochem" />
        </div>

        <div>
          <label className="label">Course site</label>
          <input
            type="text"
            inputMode="url"
            className="input"
            value={form.site_url || ""}
            onChange={set("site_url")}
            placeholder="https://canvas.school.edu/courses/1234"
          />
        </div>

        <div>
          <label className="label">Notes</label>
          <textarea className="input min-h-[70px]" value={form.notes} onChange={set("notes")} placeholder="Textbook, office hours, syllabus links…" />
        </div>

        <details className="text-sm" open={!!form.summary_instructions}>
          <summary className="cursor-pointer font-semibold text-ink/70">Lecture summary instructions</summary>
          <textarea
            className="input mt-2 min-h-[90px] font-mono text-xs"
            value={form.summary_instructions || ""}
            onChange={set("summary_instructions")}
            placeholder="Leave empty to use your default from Settings → Claude. Example: List every reaction mechanism with its conditions."
          />
        </details>

        {error && <p className="alert-error">{error}</p>}

        <div className="flex items-center justify-between pt-2">
          {initial && onDelete ? (
            <button
              type="button"
              onClick={() => onDelete(initial.id)}
              className="inline-flex items-center gap-1.5 rounded-full px-3 py-2 text-sm font-semibold text-danger transition hover:bg-danger/10"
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
