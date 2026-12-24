import { useState } from "react";
import { useDraggable } from "@dnd-kit/core";
import { Plus, Trash2 } from "lucide-react";
import { useData } from "../context/DataContext";
import { toISODate } from "../lib/dates";
import { prettyDate } from "../lib/quickadd";
import { doneTodos, dragId, isLate, openTodos, todosOn } from "../lib/todos";
import StatusButton from "./StatusButton";

const problem = (e) => {
  const d = e.response?.data?.detail;
  return (Array.isArray(d) ? d[0]?.msg?.replace("Value error, ", "") : d) || "Couldn't save that. Check your connection.";
};

// One to-do. Tap the circle to mark progress, or the title to change it.
function TodoRow({ todo, showDate, drag, className = "" }) {
  const { updateTodo, deleteTodo } = useData();
  const [draft, setDraft] = useState(null);
  const [error, setError] = useState("");
  const done = todo.status === "done";
  const run = (fn) => fn().then(() => { setError(""); setDraft(null); }).catch((e) => setError(problem(e)));

  if (draft) {
    return (
      <li className="rounded-xl border border-line bg-surface p-2.5">
        <form
          className="space-y-2"
          onSubmit={(e) => { e.preventDefault(); run(() => updateTodo(todo.id, { title: draft.title, date: draft.date || null })); }}
          onKeyDown={(e) => { if (e.key === "Escape") { e.stopPropagation(); setDraft(null); setError(""); } }}
        >
          <input autoFocus className="input" aria-label="To-do" maxLength={300} value={draft.title} onChange={(e) => setDraft({ ...draft, title: e.target.value })} />
          <input type="date" className="input" aria-label="Day (optional)" value={draft.date} onChange={(e) => setDraft({ ...draft, date: e.target.value })} />
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" className="btn-primary !px-4" disabled={!draft.title.trim()}>Save</button>
            <button type="button" className="btn-ghost !px-4" onClick={() => { setDraft(null); setError(""); }}>Cancel</button>
            <button type="button" className="icon-btn ml-auto text-danger" aria-label="Delete to-do" title="Delete" onClick={() => run(() => deleteTodo(todo.id))}>
              <Trash2 size={16} />
            </button>
          </div>
          {error && <p role="alert" className="text-xs text-danger">{error}</p>}
        </form>
      </li>
    );
  }
  const late = isLate(todo, toISODate(new Date()));
  return (
    <li ref={drag?.setNodeRef} {...drag?.listeners} className={`rounded-xl bg-wash/60 px-2.5 py-2 ${className} ${drag?.isDragging ? "opacity-30" : ""}`}>
      <div className="flex items-center gap-2.5">
        <StatusButton status={todo.status} size={20} onChange={(status) => run(() => updateTodo(todo.id, { status }))} />
        <button type="button" title="Change" className="min-w-0 flex-1 text-left" onClick={() => setDraft({ title: todo.title, date: todo.date || "" })}>
          <span className={`block break-words text-[13px] font-semibold leading-snug ${done ? "text-ink/50 line-through" : "text-ink"}`}>{todo.title}</span>
          {showDate && todo.date && <span className={`block text-[11px] ${late ? "font-semibold text-danger" : "text-ink/60"}`}>{prettyDate(todo.date)}</span>}
        </button>
      </div>
      {error && <p role="alert" className="mt-1 text-xs text-danger">{error}</p>}
    </li>
  );
}

// In the weekly planner: the whole row can be dragged onto a day.
export function DraggableTodo({ handle, ...props }) {
  const drag = useDraggable({ id: dragId(props.todo) });
  return <TodoRow {...props} drag={drag} className={`lift ${handle}`} />;
}
export const MOUSE_DRAG = "!cursor-grab touch-none select-none active:!cursor-grabbing";
export const TOUCH_DRAG = "touch-drag";

// The copy that follows the pointer.
export const TodoOverlay = ({ todo }) => (
  <div className="w-48 rotate-2 rounded-xl border border-line bg-surface px-3 py-2 shadow-lift">
    <p className="truncate text-[13px] font-semibold text-ink">{todo.title}</p>
  </div>
);

function AddTodo({ date, pickDate, onClose }) {
  const { createTodo } = useData();
  const [title, setTitle] = useState("");
  const [day, setDay] = useState("");
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const save = async (e) => {
    e.preventDefault();
    if (!title.trim() || saving) return;
    setSaving(true);
    try {
      await createTodo({ title, date: date || day || null });
      setTitle("");
      setError("");
    } catch (err) {
      setError(problem(err));
    } finally {
      setSaving(false);
    }
  };
  return (
    <form onSubmit={save} onKeyDown={(e) => { if (e.key === "Escape" && onClose) { e.stopPropagation(); onClose(); } }}>
      <div className="flex flex-wrap items-center gap-2">
        <input
          autoFocus={!!onClose} className={`input !w-auto min-w-0 ${pickDate ? "flex-[1_1_100%] sm:flex-[1_1_9rem]" : "flex-[1_1_9rem]"}`} placeholder="Add a to-do" aria-label="New to-do"
          maxLength={300} value={title} onChange={(e) => setTitle(e.target.value)} onBlur={() => !title.trim() && onClose?.()}
        />
        {pickDate && <input type="date" className="input !w-auto min-w-0 flex-1 sm:flex-[0_1_10rem]" aria-label="Day (optional)" title="Day (optional)" value={day} onChange={(e) => setDay(e.target.value)} />}
        <button type="submit" className="btn-primary !px-4" disabled={!title.trim() || saving}>Add</button>
      </div>
      {error && <p role="alert" className="mt-1 text-xs text-danger">{error}</p>}
    </form>
  );
}

// Week and Day: one day's to-dos, with a small button to add another. `handle` (MOUSE_DRAG or
// TOUCH_DRAG) makes them draggable.
export function DayTodos({ iso, handle, className = "" }) {
  const { todos } = useData();
  const [adding, setAdding] = useState(false);
  const list = todosOn(todos, iso);
  return (
    <div className={`space-y-1.5 ${className}`}>
      {list.length > 0 && <ul aria-label="To-dos" className="space-y-1.5">{list.map((t) => (handle ? <DraggableTodo key={t.id} todo={t} handle={handle} /> : <TodoRow key={t.id} todo={t} />))}</ul>}
      {adding ? <AddTodo date={iso} onClose={() => setAdding(false)} /> : (
        <button type="button" onClick={() => setAdding(true)} className="inline-flex min-h-8 items-center gap-1 rounded-full px-2 text-xs font-semibold text-ink/60 transition hover:text-ink">
          <Plus size={14} /> To-do
        </button>
      )}
    </div>
  );
}

// Home: the whole list.
export default function TodoCard() {
  const { todos } = useData();
  const [showDone, setShowDone] = useState(false);
  const open = openTodos(todos);
  const done = doneTodos(todos);
  return (
    <section className="card p-5 sm:p-6">
      <h2 className="mb-3 font-display text-2xl text-ink">To-do</h2>
      <AddTodo pickDate />
      {open.length > 0 && <ul className="mt-3 space-y-1.5">{open.map((t) => <TodoRow key={t.id} todo={t} showDate />)}</ul>}
      {done.length > 0 && (
        <button type="button" aria-expanded={showDone} onClick={() => setShowDone(!showDone)} className="mt-3 text-sm font-semibold text-accent">
          {showDone ? "Hide done" : `Show ${done.length} done`}
        </button>
      )}
      {showDone && done.length > 0 && <ul className="mt-2 space-y-1.5">{done.map((t) => <TodoRow key={t.id} todo={t} showDate />)}</ul>}
    </section>
  );
}
