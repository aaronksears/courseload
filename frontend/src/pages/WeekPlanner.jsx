import { useMemo, useState } from "react";
import { DndContext, DragOverlay, PointerSensor, useSensor, useSensors, useDroppable } from "@dnd-kit/core";
import { ChevronLeft, ChevronRight } from "lucide-react";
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
      className={`flex gap-2.5 overflow-x-auto rounded-xl p-1 pb-2 transition ${
        isOver ? "bg-accent/10 ring-2 ring-accent/40" : ""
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
    <div className="mx-auto max-w-[88rem] space-y-6 px-4 py-10 sm:px-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <p className="eyebrow">Plan your week</p>
          <h1 className="mt-1 font-display text-4xl leading-tight text-ink sm:text-5xl">Weekly planner</h1>
          <p className="mt-2 text-sm text-ink/60">Drag assignments onto the day you actually want to work on them.</p>
        </div>
        <div className="flex items-center gap-1 rounded-full border border-line bg-surface p-1 shadow-card">
          <button onClick={() => setCursor((c) => addWeeks(c, -1))} aria-label="Previous week" className="icon-btn">
            <ChevronLeft size={18} />
          </button>
          <span className="min-w-[8.5rem] px-1 text-center text-sm font-semibold tabular-nums text-ink">
            {format(weekStart, "MMM d")} to {format(addDays(weekStart, 6), "MMM d")}
          </span>
          <button onClick={() => setCursor((c) => addWeeks(c, 1))} aria-label="Next week" className="icon-btn">
            <ChevronRight size={18} />
          </button>
          <button onClick={() => setCursor(new Date())} className="rounded-full px-3.5 py-1.5 text-xs font-semibold text-accent transition hover:bg-wash">
            This week
          </button>
        </div>
      </div>

      <div className="card sheen flex flex-wrap items-center gap-x-8 gap-y-4 p-5">
        <div className="flex items-baseline gap-3">
          <p className="font-display text-5xl leading-none tabular-nums text-ink">{weekPct}%</p>
          <p className="text-sm font-semibold text-ink/60">of this week's work</p>
        </div>
        <div className="min-w-[14rem] flex-1">
          <div className="h-2.5 w-full overflow-hidden rounded-full bg-wash">
            <div className="h-full rounded-full bg-accent transition-all duration-500" style={{ width: `${weekPct}%` }} />
          </div>
          <p className="mt-2 text-xs text-ink/60">
            {weekDone} of {weekItems.length} {weekItems.length === 1 ? "assignment" : "assignments"} done
          </p>
        </div>
      </div>

      <DndContext
        autoScroll={{ threshold: { x: 0.15, y: 0.15 } }}
        sensors={sensors}
        onDragStart={(e) => setActiveId(e.active.id)}
        onDragEnd={handleDragEnd}
        onDragCancel={() => setActiveId(null)}
      >
        <div className="card p-4 sm:p-5">
          <div className="mb-3 flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
            <h2 className="font-display text-xl text-ink">Bring in from other weeks</h2>
            <span className="text-xs text-ink/60">Drag one onto a day below to work on it early. Drag it back here to reset it.</span>
          </div>
          {otherWeeks.length === 0 ? (
            <OtherWeeksDrop>
              <p className="w-full py-4 text-center text-xs text-ink/55">Nothing else pending.</p>
            </OtherWeeksDrop>
          ) : (
            <OtherWeeksDrop>
              {otherWeeks.map((a) => (
                <div key={a.id} className="w-56 flex-shrink-0">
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
            <div className="w-56">
              <DraggableAssignment overlay assignment={activeAssignment} klass={classesById[activeAssignment.class_id]} onStatusChange={() => {}} />
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>
    </div>
  );
}
