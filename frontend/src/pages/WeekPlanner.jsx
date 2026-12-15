import { useMemo, useState } from "react";
import { DndContext, DragOverlay, PointerSensor, useSensor, useSensors, useDroppable } from "@dnd-kit/core";
import { ChevronLeft, ChevronRight, Sparkles } from "lucide-react";
import { format } from "date-fns";
import { useData } from "../context/DataContext";
import { startOfWeek, addDays, addWeeks, toISODate } from "../lib/dates";
import DroppableDay from "../components/DroppableDay";
import DraggableAssignment from "../components/DraggableAssignment";
import { averageProgress } from "../lib/progress";

function OtherWeeksDrop({ children }) {
  const { setNodeRef, isOver } = useDroppable({ id: "sidebar" });
  return (
    <div
      ref={setNodeRef}
      className={`flex gap-2 overflow-x-auto rounded-2xl p-1 transition ${
        isOver ? "bg-violet-50 ring-2 ring-violet-300" : ""
      }`}
    >
      {children}
    </div>
  );
}

export default function WeekPlanner() {
  const { classes, assignments, updateAssignment } = useData();
  const [cursor, setCursor] = useState(new Date());
  const [activeId, setActiveId] = useState(null);

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);

  const weekStart = startOfWeek(cursor);
  const weekDays = Array.from({ length: 7 }, (_, i) => addDays(weekStart, i));
  const weekIsoSet = new Set(weekDays.map(toISODate));

  const effectiveDate = (a) => a.scheduled_date || a.preferred_date || a.due_date;

  const byDay = useMemo(() => {
    const map = {};
    for (const iso of weekIsoSet) map[iso] = [];
    for (const a of assignments) {
      const d = effectiveDate(a);
      if (weekIsoSet.has(d)) map[d].push(a);
    }
    for (const iso of Object.keys(map)) {
      map[iso].sort((a, b) => (a.due_time || "99:99").localeCompare(b.due_time || "99:99"));
    }
    return map;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [assignments, cursor]);

  const otherWeeks = useMemo(
    () =>
      assignments
        .filter((a) => !weekIsoSet.has(effectiveDate(a)) && a.status !== "done")
        .sort((a, b) => effectiveDate(a).localeCompare(effectiveDate(b)))
        .slice(0, 40),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [assignments, cursor]
  );

  const weekItems = Object.values(byDay).flat();
  const weekPct = averageProgress(weekItems);
  const weekDone = weekItems.filter((a) => a.status === "done").length;

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 4 } }));

  const handleStatus = (id, status) => updateAssignment(id, { status });

  const handleDragEnd = (event) => {
    const { active, over } = event;
    setActiveId(null);
    if (!over) return;
    const assignment = assignments.find((a) => a.id === active.id);
    if (!assignment) return;

    if (over.id === "sidebar") {
      updateAssignment(assignment.id, { scheduled_date: assignment.due_date });
      return;
    }
    if (weekIsoSet.has(over.id) && over.id !== assignment.scheduled_date) {
      updateAssignment(assignment.id, { scheduled_date: over.id });
    }
  };

  const activeAssignment = assignments.find((a) => a.id === activeId);

  return (
    <div className="mx-auto max-w-screen-2xl space-y-6 px-4 py-8 sm:px-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="font-display text-2xl font-extrabold text-ink">Weekly planner</h1>
          <p className="text-sm text-ink/50">Drag assignments onto the day you actually want to work on them.</p>
        </div>
        <div className="flex items-center gap-2 rounded-2xl bg-white p-1.5 shadow-card">
          <button onClick={() => setCursor((c) => addWeeks(c, -1))} className="rounded-xl p-2 text-ink/50 hover:bg-purple-50">
            <ChevronLeft size={18} />
          </button>
          <span className="px-2 text-sm font-bold text-ink">
            {format(weekStart, "MMM d")} – {format(addDays(weekStart, 6), "MMM d")}
          </span>
          <button onClick={() => setCursor((c) => addWeeks(c, 1))} className="rounded-xl p-2 text-ink/50 hover:bg-purple-50">
            <ChevronRight size={18} />
          </button>
          <button onClick={() => setCursor(new Date())} className="rounded-xl px-3 py-1.5 text-xs font-bold text-violet-600 hover:bg-purple-50">
            This week
          </button>
        </div>
      </div>

      <div className="card flex flex-wrap items-center gap-4 p-4">
        <div className="min-w-[8rem]">
          <p className="text-xs font-bold uppercase tracking-wide text-ink/40">This week</p>
          <p className="font-display text-2xl font-extrabold tabular-nums text-ink">{weekPct}%</p>
        </div>
        <div className="min-w-[12rem] flex-1">
          <div className="h-2 w-full overflow-hidden rounded-full bg-ink/5">
            <div className="h-full rounded-full bg-violet-500 transition-all" style={{ width: `${weekPct}%` }} />
          </div>
          <p className="mt-1.5 text-xs text-ink/50">
            {weekDone} of {weekItems.length} assignments done
          </p>
        </div>
      </div>

      <DndContext
        sensors={sensors}
        onDragStart={(e) => setActiveId(e.active.id)}
        onDragEnd={handleDragEnd}
        onDragCancel={() => setActiveId(null)}
      >
        <div className="card p-4">
          <div className="mb-2 flex flex-wrap items-baseline gap-x-2 gap-y-1">
            <div className="flex items-center gap-2 text-sm font-bold text-ink">
              <Sparkles size={16} className="text-violet-500" /> Bring in from other weeks
            </div>
            <span className="text-xs text-ink/40">Drag anything here onto a day below to work on it early.</span>
          </div>
          {otherWeeks.length === 0 ? (
            <OtherWeeksDrop>
              <p className="w-full py-4 text-center text-xs text-ink/30">Nothing else pending.</p>
            </OtherWeeksDrop>
          ) : (
            <OtherWeeksDrop>
              {otherWeeks.map((a) => (
                <div key={a.id} className="w-48 flex-shrink-0">
                  <DraggableAssignment assignment={a} klass={classesById[a.class_id]} onStatusChange={handleStatus} />
                </div>
              ))}
            </OtherWeeksDrop>
          )}
        </div>

        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4 xl:grid-cols-7">
          {weekDays.map((day) => {
            const iso = toISODate(day);
            return (
              <DroppableDay key={iso} day={day} iso={iso} items={byDay[iso] || []} classesById={classesById} onStatusChange={handleStatus} />
            );
          })}
        </div>

        <DragOverlay>
          {activeAssignment ? (
            <div className="w-64 rotate-2">
              <DraggableAssignment assignment={activeAssignment} klass={classesById[activeAssignment.class_id]} onStatusChange={() => {}} />
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>
    </div>
  );
}
