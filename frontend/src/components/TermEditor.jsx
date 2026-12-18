import { useEffect, useMemo, useState } from "react";
import { Plus, X } from "lucide-react";
import Modal from "./Modal";
import { useData } from "../context/DataContext";
import { useTerms } from "../lib/terms";

const errorText = (err) => {
  const d = err?.response?.data?.detail;
  if (typeof d === "string") return d;
  if (Array.isArray(d)) return d[0]?.msg?.replace(/^Value error, /, "") || "Couldn't save.";
  return d?.message || "Couldn't save.";
};

// Edit a term: its name (its classes follow), first and last day of class,
// finals week, days off, and which classes are in it. `name` null = a new term.
export default function TermEditor({ open, onClose, name, onSaved }) {
  const { allClasses, saveTerm, deleteTermDates } = useData();
  const terms = useTerms();
  const term = useMemo(() => (terms || []).find((t) => t.name === name) || null, [terms, name]);
  const isNew = !name;

  const [form, setForm] = useState(null);
  const [adding, setAdding] = useState(new Set());
  const [error, setError] = useState(null);
  const [conflict, setConflict] = useState(null); // name of the term a rename would merge into
  const [confirmRemove, setConfirmRemove] = useState(false);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!open) return;
    setForm({
      name: name || "",
      start_date: term?.start_date || "",
      end_date: term?.end_date || "",
      finals_start: term?.finals_start || "",
      finals_end: term?.finals_end || "",
      days_off: term?.days_off || [],
    });
    // A new term starts with the classes that have no term picked.
    setAdding(new Set(isNew ? allClasses.filter((c) => !c.archived && !c.term).map((c) => c.id) : []));
    setError(null);
    setConflict(null);
    setConfirmRemove(false);
    // Only when the dialog opens: a background refresh shouldn't wipe what you've typed.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [open, name, Boolean(term)]);

  const inTerm = allClasses.filter((c) => name && c.term === name);
  const others = allClasses.filter((c) => !c.archived && (!name || c.term !== name));

  const set = (key) => (e) => { setForm((f) => ({ ...f, [key]: e.target.value })); setError(null); setConflict(null); };
  const setDay = (i, patch) => setForm((f) => ({ ...f, days_off: f.days_off.map((d, j) => (j === i ? { ...d, ...patch } : d)) }));
  const toggle = (id) => setAdding((s) => { const n = new Set(s); n.has(id) ? n.delete(id) : n.add(id); return n; });

  const save = async (merge = false) => {
    const newName = form.name.trim().replace(/\s+/g, " ");
    if (!newName) return setError("Give the term a name, like Winter 2027.");
    if (isNew && (terms || []).some((t) => t.name === newName)) return setError(`You already have ${newName}. Edit it from the Terms list instead.`);
    setSaving(true);
    try {
      const saved = await saveTerm(name || newName, {
        name: newName,
        merge,
        start_date: form.start_date || null,
        end_date: form.end_date || null,
        finals_start: form.finals_start || null,
        finals_end: form.finals_end || null,
        days_off: form.days_off.filter((d) => d.start).map((d) => ({ ...d, end: d.end || null })),
        class_ids: [...adding],
      });
      onSaved?.(saved.name);
      onClose();
    } catch (err) {
      if (err?.response?.status === 409) setConflict(newName);
      else setError(errorText(err));
    } finally {
      setSaving(false);
    }
  };

  const remove = async () => {
    await deleteTermDates(name);
    onClose();
  };

  if (!form) return null;
  const hasSaved = Boolean(term && (term.start_date || term.end_date || term.finals_start || term.days_off?.length));

  return (
    <Modal open={open} onClose={onClose} title={isNew ? "New term" : `Edit ${name}`} wide>
      <form className="space-y-5" onSubmit={(e) => { e.preventDefault(); save(); }}>
        <label className="block">
          <span className="label">Name</span>
          <input className="input" value={form.name} onChange={set("name")} placeholder="Winter 2027" autoFocus={isNew} />
          {!isNew && form.name.trim() && form.name.trim() !== name && (
            <span className="mt-1 block text-xs text-ink/60">
              Renames it on {inTerm.length} {inTerm.length === 1 ? "class" : "classes"}.
            </span>
          )}
        </label>

        <div className="grid gap-3 sm:grid-cols-2">
          <label><span className="label">First day of class</span>
            <input type="date" className="input" value={form.start_date} onChange={set("start_date")} />
          </label>
          <label><span className="label">Last day of class</span>
            <input type="date" className="input" value={form.end_date} onChange={set("end_date")} />
          </label>
          <label><span className="label">Finals start <span className="font-normal text-ink/50">(optional)</span></span>
            <input type="date" className="input" value={form.finals_start} onChange={set("finals_start")} />
          </label>
          <label><span className="label">Finals end</span>
            <input type="date" className="input" value={form.finals_end} onChange={set("finals_end")} min={form.finals_start || undefined} />
          </label>
        </div>

        <div>
          <span className="label">Days off</span>
          <div className="space-y-2">
            {form.days_off.map((d, i) => (
              <div key={i} className="flex flex-wrap items-center gap-2">
                <input type="date" className="input !w-auto" value={d.start} onChange={(e) => setDay(i, { start: e.target.value })} aria-label="From" />
                <span className="text-sm text-ink/50">to</span>
                <input type="date" className="input !w-auto" value={d.end === d.start ? "" : d.end || ""} onChange={(e) => setDay(i, { end: e.target.value })} aria-label="To (optional)" />
                <input className="input min-w-[8rem] flex-1" placeholder="Spring break" value={d.label} onChange={(e) => setDay(i, { label: e.target.value })} />
                <button type="button" className="icon-btn hover:!text-danger" onClick={() => setForm((f) => ({ ...f, days_off: f.days_off.filter((_, j) => j !== i) }))} aria-label="Remove this day off"><X size={16} /></button>
              </div>
            ))}
            <button type="button" className="text-sm font-semibold text-accent hover:underline" onClick={() => setForm((f) => ({ ...f, days_off: [...f.days_off, { start: "", end: "", label: "" }] }))}>
              <Plus size={13} className="inline" /> Add a day off
            </button>
          </div>
        </div>

        {(inTerm.length > 0 || others.length > 0) && (
          <div>
            <span className="label">Classes</span>
            <div className="flex flex-wrap gap-2">
              {inTerm.map((c) => (
                <span key={c.id} className="inline-flex items-center gap-1.5 rounded-full bg-wash px-3 py-1 text-sm text-ink">
                  <span className="h-2 w-2 rounded-full" style={{ backgroundColor: c.color }} /> {c.name}
                </span>
              ))}
            </div>
            {others.length > 0 && (
              <details className="mt-2" open={isNew}>
                <summary className="cursor-pointer text-sm font-semibold text-accent">Add classes to this term</summary>
                <div className="mt-2 space-y-1">
                  {others.map((c) => (
                    <label key={c.id} className="flex items-center gap-2 text-sm text-ink">
                      <input type="checkbox" checked={adding.has(c.id)} onChange={() => toggle(c.id)} />
                      <span className="h-2 w-2 rounded-full" style={{ backgroundColor: c.color }} />
                      {c.name}
                      {c.term && <span className="text-xs text-ink/50">now in {c.term}</span>}
                    </label>
                  ))}
                </div>
              </details>
            )}
          </div>
        )}

        {conflict && (
          <div className="rounded-xl border border-line bg-wash p-3 text-sm text-ink">
            You already have a term called <b>{conflict}</b>. Merge {name} into it? Their classes come together, and dates you
            filled in here replace that term's.
            <div className="mt-2 flex gap-2">
              <button type="button" className="btn-primary !py-1.5" onClick={() => save(true)} disabled={saving}>Merge</button>
              <button type="button" className="btn-ghost !py-1.5" onClick={() => setConflict(null)}>Cancel</button>
            </div>
          </div>
        )}
        {error && <p className="text-sm text-danger">{error}</p>}

        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" className="btn-primary" disabled={saving}>{isNew ? "Add term" : "Save"}</button>
          <button type="button" className="btn-ghost" onClick={onClose}>Cancel</button>
          {!isNew && (hasSaved || inTerm.length === 0) && (
            confirmRemove ? (
              <span className="ml-auto flex items-center gap-2 text-sm">
                <span className="text-danger">{inTerm.length ? "Clear this term's dates?" : "Delete this term?"}</span>
                <button type="button" className="btn-danger !py-1.5" onClick={remove}>{inTerm.length ? "Clear" : "Delete"}</button>
                <button type="button" className="btn-ghost !py-1.5" onClick={() => setConfirmRemove(false)}>Keep</button>
              </span>
            ) : (
              <button type="button" className="ml-auto text-sm font-semibold text-ink/60 hover:text-danger" onClick={() => setConfirmRemove(true)}>
                {inTerm.length ? "Clear dates" : "Delete term"}
              </button>
            )
          )}
        </div>
      </form>
    </Modal>
  );
}
