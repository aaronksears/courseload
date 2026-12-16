import { useEffect, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { CalendarDays, Clock, Award, Undo2, X, Zap } from "lucide-react";
import Modal from "./Modal";
import AssignmentFormModal from "./AssignmentFormModal";
import { useData } from "../context/DataContext";
import { useShortcut, useShortcuts } from "../lib/shortcuts";
import { ASSIGNMENT_TYPES } from "../lib/constants";
import { parseQuickAdd, prettyDate } from "../lib/quickadd";
import { formatTime } from "../lib/dates";
import { useLayout } from "../lib/layout";

// Anything can open quick add with this event (the top-bar button does).
export const QUICK_ADD_EVENT = "courseload:quick-add";
export const openQuickAdd = () => window.dispatchEvent(new Event(QUICK_ADD_EVENT));

const chip = "inline-flex h-8 items-center gap-1.5 rounded-full border px-3 text-xs font-semibold transition";
const missing = "border-danger/40 bg-danger/10 text-danger";

// One line like "Bio lab report Thu 11:59" becomes an assignment. The chips show
// what was understood; click one to change it before saving.
export default function QuickAdd() {
  const { classes, allClasses, createAssignment, deleteAssignment } = useData();
  const { touch } = useLayout();
  const [open, setOpen] = useState(false);
  const [text, setText] = useState("");
  const [over, setOver] = useState({}); // chip edits win over what the text says
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [details, setDetails] = useState(null); // prefilled full form
  const [toast, setToast] = useState(null);
  const inputRef = useRef(null);
  const toastTimer = useRef(null);

  const start = () => {
    if (!classes.length) return;
    setText("");
    setOver({});
    setError("");
    setOpen(true);
  };
  useShortcut("quick-add", start);
  useEffect(() => {
    window.addEventListener(QUICK_ADD_EVENT, start);
    return () => window.removeEventListener(QUICK_ADD_EVENT, start);
  });

  // On a class page, quick add defaults to that class.
  const pageClassId = window.location.pathname.match(/^\/classes\/([^/]+)/)?.[1];
  const parsed = useMemo(() => parseQuickAdd(text, classes), [text, classes]);
  const draft = {
    title: parsed.title || (parsed.found.type ? ASSIGNMENT_TYPES[parsed.type].label : ""),
    class_id: over.class_id ?? (parsed.classId || (classes.some((c) => c.id === pageClassId) ? pageClassId : "")),
    due_date: over.due_date ?? parsed.due_date,
    due_time: over.due_time ?? parsed.due_time,
    type: over.type ?? parsed.type,
    points: parsed.points,
  };
  const klass = allClasses.find((c) => c.id === draft.class_id);
  const ready = draft.title && draft.class_id && draft.due_date;

  const showToast = (t) => {
    clearTimeout(toastTimer.current);
    setToast(t);
    toastTimer.current = setTimeout(() => setToast(null), 7000);
  };

  const save = async (again = false) => {
    if (!ready) {
      setError(!draft.title ? "Type what the assignment is." : !draft.class_id ? "Pick a class." : "Pick a due date.");
      return;
    }
    setSaving(true);
    try {
      const { class_id, ...payload } = draft;
      const a = await createAssignment(class_id, payload);
      showToast({ id: a.id, text: `Added ${a.title} to ${klass?.name}, due ${prettyDate(a.due_date)}` });
      if (again) {
        setText("");
        setOver({});
        setError("");
        inputRef.current?.focus();
      } else setOpen(false);
    } catch (e) {
      setError(e.response?.data?.detail || "Couldn't save that one.");
    } finally {
      setSaving(false);
    }
  };

  const undo = async () => {
    const id = toast?.id;
    setToast(null);
    if (id) await deleteAssignment(id);
  };

  const setOv = (k) => (e) => setOver((o) => ({ ...o, [k]: e.target.value }));

  return (
    <>
      <Modal open={open} onClose={() => setOpen(false)} title="Quick add" wide>
        <form
          onSubmit={(e) => {
            e.preventDefault();
            save(false);
          }}
        >
          <input
            ref={inputRef}
            autoFocus
            value={text}
            onChange={(e) => {
              setText(e.target.value);
              setError("");
            }}
            onKeyDown={(e) => {
              if (e.key === "Enter" && e.shiftKey) {
                e.preventDefault();
                save(true);
              }
            }}
            placeholder="Bio lab report Thu 11:59"
            aria-label="Describe the assignment"
            className="input h-12 text-base"
          />

          <div className="mt-3 flex flex-wrap items-center gap-2">
            <label className={`${chip} relative cursor-pointer ${klass ? "border-line bg-surface text-ink" : missing}`}>
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass?.color || "currentColor" }} />
              {klass ? klass.name : "Pick a class"}
              <select value={draft.class_id} onChange={setOv("class_id")} aria-label="Class" className="absolute inset-0 cursor-pointer opacity-0">
                <option value="">Pick a class</option>
                {classes.map((c) => (
                  <option key={c.id} value={c.id}>{c.name}</option>
                ))}
              </select>
            </label>

            <label className={`${chip} relative cursor-pointer ${draft.due_date ? "border-line bg-surface text-ink" : missing}`}>
              <CalendarDays size={13} /> {draft.due_date ? prettyDate(draft.due_date) : "Pick a date"}
              <input type="date" value={draft.due_date} onChange={setOv("due_date")} aria-label="Due date" className="absolute inset-0 cursor-pointer opacity-0" />
            </label>

            <label className={`${chip} relative cursor-pointer border-line bg-surface text-ink`}>
              <Clock size={13} /> {draft.due_time ? formatTime(draft.due_time) : "Any time"}
              <input type="time" value={draft.due_time} onChange={setOv("due_time")} aria-label="Due time" className="absolute inset-0 cursor-pointer opacity-0" />
            </label>

            <label
              className={`${chip} relative cursor-pointer border-transparent`}
              style={{ backgroundColor: ASSIGNMENT_TYPES[draft.type]?.soft, color: ASSIGNMENT_TYPES[draft.type]?.color }}
            >
              {ASSIGNMENT_TYPES[draft.type]?.label}
              <select value={draft.type} onChange={setOv("type")} aria-label="Type" className="absolute inset-0 cursor-pointer opacity-0">
                {Object.entries(ASSIGNMENT_TYPES).map(([k, t]) => (
                  <option key={k} value={k}>{t.label}</option>
                ))}
              </select>
            </label>

            {draft.points && (
              <span className={`${chip} border-line bg-surface text-ink`}>
                <Award size={13} /> {draft.points} pts
              </span>
            )}
          </div>

          <p className="mt-3 min-h-[1.5rem] text-sm text-ink/70">
            {draft.title ? <>Title: <span className="font-semibold text-ink">{draft.title}</span></> : <span className="text-ink/45">Type a class, what it is, and when it's due.</span>}
          </p>
          {error && <p className="alert-error mt-2">{error}</p>}

          <div className="mt-4 flex flex-wrap items-center justify-between gap-3">
            <p className="text-xs text-ink/55">{touch ? "Tap a chip to change it · no time means 11:59 pm" : "Enter saves · Shift+Enter saves and adds another · no time means 11:59 pm"}</p>
            <div className="flex gap-2">
              <button
                type="button"
                className="btn-ghost"
                onClick={() => {
                  setOpen(false);
                  setDetails({ ...draft, preferred_date: "", description: "" });
                }}
              >
                More details
              </button>
              <button type="submit" className="btn-primary" disabled={saving}>
                {saving ? "Adding…" : "Add"}
              </button>
            </div>
          </div>
        </form>
      </Modal>

      <AssignmentFormModal
        open={!!details}
        onClose={() => setDetails(null)}
        classes={classes}
        initial={details || undefined}
        defaultClassId={details?.class_id || undefined}
        onSubmit={createAssignment}
      />

      {toast &&
        createPortal(
          <div role="status" className="fixed bottom-5 left-1/2 z-[60] flex -translate-x-1/2 animate-pop items-center gap-3 rounded-full border border-line bg-ink px-4 py-2.5 text-sm text-paper shadow-lift">
            <span className="max-w-[60vw] truncate">{toast.text}</span>
            <button onClick={undo} className="inline-flex items-center gap-1 font-semibold text-paper/90 underline-offset-2 hover:underline">
              <Undo2 size={14} /> Undo
            </button>
            <button onClick={() => setToast(null)} aria-label="Dismiss" className="text-paper/60 hover:text-paper">
              <X size={14} />
            </button>
          </div>,
          document.body
        )}
    </>
  );
}

// Top-bar button that opens quick add (its key shows in the tooltip).
export function QuickAddButton() {
  const { keysFor } = useShortcuts() || {};
  const keys = keysFor?.("quick-add");
  return (
    <button
      type="button"
      onClick={openQuickAdd}
      title={keys ? `Quick add (${keys.toUpperCase()})` : "Quick add"}
      aria-label="Quick add"
      className="inline-flex h-8 items-center gap-1.5 whitespace-nowrap rounded-full px-2.5 font-semibold text-ink/70 transition hover:bg-surface hover:text-ink"
    >
      <Zap size={15} />
    </button>
  );
}
