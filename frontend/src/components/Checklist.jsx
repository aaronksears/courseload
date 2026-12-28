import { useState } from "react";
import { DndContext, PointerSensor, KeyboardSensor, closestCenter, useSensor, useSensors } from "@dnd-kit/core";
import { SortableContext, useSortable, verticalListSortingStrategy, arrayMove, sortableKeyboardCoordinates } from "@dnd-kit/sortable";
import { CSS } from "@dnd-kit/utilities";
import { Check, GripVertical, Plus, Trash2 } from "lucide-react";
import { useData } from "../context/DataContext";
import { showToast } from "../lib/toast";

// A checklist inside an assignment. Once it has items, ticking them sets the
// assignment's progress (2 of 5 ticked = 40%) and its status.

function Item({ item, onToggle, onRename, onDelete, compact }) {
  const { attributes, listeners, setNodeRef, transform, transition, isDragging } = useSortable({ id: item.id });
  const [editing, setEditing] = useState(false);
  const [text, setText] = useState(item.title);

  const save = () => {
    setEditing(false);
    const t = text.trim();
    if (t && t !== item.title) onRename(t);
    else setText(item.title);
  };

  return (
    <li
      ref={setNodeRef}
      style={{ transform: CSS.Transform.toString(transform), transition }}
      className={`group flex items-center gap-2 rounded-xl px-1.5 ${compact ? "py-1" : "py-1.5"} hover:bg-wash/60 ${
        isDragging ? "relative z-10 bg-surface shadow-card" : ""
      }`}
    >
      <button
        type="button"
        {...attributes}
        {...listeners}
        aria-label={`Drag to reorder "${item.title}"`}
        className="cursor-grab touch-none text-ink/25 opacity-0 transition hover:text-ink/60 focus-visible:opacity-100 group-hover:opacity-100"
      >
        <GripVertical size={14} />
      </button>
      <button
        type="button"
        role="checkbox"
        aria-checked={item.done}
        aria-label={item.title}
        onClick={onToggle}
        className={`flex h-[18px] w-[18px] flex-shrink-0 items-center justify-center rounded-md border-2 transition ${
          item.done ? "border-success bg-success text-white" : "border-ink/30 hover:border-ink/60"
        }`}
      >
        {item.done && <Check size={12} strokeWidth={3} />}
      </button>
      {editing ? (
        <input
          autoFocus
          value={text}
          onChange={(e) => setText(e.target.value)}
          onBlur={save}
          onKeyDown={(e) => {
            if (e.key === "Enter") save();
            if (e.key === "Escape") {
              e.stopPropagation();
              setText(item.title);
              setEditing(false);
            }
          }}
          className="input h-7 flex-1 py-0 text-sm"
        />
      ) : (
        <button
          type="button"
          onClick={() => setEditing(true)}
          title="Click to rename"
          className={`min-w-0 flex-1 truncate text-left text-sm ${item.done ? "text-ink/45 line-through" : "text-ink"}`}
        >
          {item.title}
        </button>
      )}
      <button
        type="button"
        onClick={onDelete}
        aria-label={`Delete "${item.title}"`}
        className="text-ink/30 opacity-0 transition hover:text-danger focus-visible:opacity-100 group-hover:opacity-100"
      >
        <Trash2 size={14} />
      </button>
    </li>
  );
}

export default function Checklist({ assignment, compact = false }) {
  const { addSubtask, updateSubtask, deleteSubtask, reorderSubtasks } = useData();
  const [draft, setDraft] = useState("");
  const [order, setOrder] = useState(null); // optimistic order while a reorder saves
  const items = assignment.subtasks || [];
  const shown = order ? order.map((id) => items.find((s) => s.id === id)).filter(Boolean) : items;
  const doneCount = items.filter((s) => s.done).length;

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 4 } }),
    useSensor(KeyboardSensor, { coordinates: sortableKeyboardCoordinates })
  );

  const add = async (e) => {
    e.preventDefault();
    const t = draft.trim();
    if (!t) return;
    setDraft("");
    try {
      await addSubtask(assignment.id, t);
    } catch {
      setDraft(t);
      showToast({ error: true, text: "Couldn't add that step. Check your connection." });
    }
  };

  const onDragEnd = async ({ active, over }) => {
    if (!over || active.id === over.id) return;
    const ids = shown.map((s) => s.id);
    const next = arrayMove(ids, ids.indexOf(active.id), ids.indexOf(over.id));
    setOrder(next);
    try {
      await reorderSubtasks(assignment.id, next);
    } catch {
      showToast({ error: true, text: "Couldn't save the new order. Check your connection." });
    } finally {
      setOrder(null);
    }
  };

  return (
    <div>
      {items.length > 0 && (
        <p className="mb-1.5 text-xs font-semibold text-ink/60">
          {doneCount} of {items.length} done
        </p>
      )}
      <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={onDragEnd}>
        <SortableContext items={shown.map((s) => s.id)} strategy={verticalListSortingStrategy}>
          <ul className="-mx-1.5">
            {shown.map((s) => (
              <Item
                key={s.id}
                item={s}
                compact={compact}
                onToggle={() => updateSubtask(assignment.id, s.id, { done: !s.done })}
                onRename={(title) => updateSubtask(assignment.id, s.id, { title })}
                onDelete={() => deleteSubtask(assignment.id, s.id)}
              />
            ))}
          </ul>
        </SortableContext>
      </DndContext>
      <form onSubmit={add} className="mt-1.5 flex items-center gap-2">
        <Plus size={15} className="flex-shrink-0 text-ink/40" />
        <input
          value={draft}
          onChange={(e) => setDraft(e.target.value)}
          placeholder={items.length ? "Add a step" : "Break it into steps (press Enter to add)"}
          aria-label="Add a checklist step"
          className="input h-8 flex-1 py-0 text-sm"
        />
      </form>
    </div>
  );
}
