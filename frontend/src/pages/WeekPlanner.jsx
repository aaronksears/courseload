import { useEffect, useMemo, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { parseISO } from "date-fns";
import { DndContext, DragOverlay, PointerSensor, useSensor, useSensors, useDroppable } from "@dnd-kit/core";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { format } from "date-fns";
import { useData } from "../context/DataContext";
import { startOfWeek, addDays, addWeeks, toISODate } from "../lib/dates";
import DroppableDay from "../components/DroppableDay";
import DraggableAssignment from "../components/DraggableAssignment";
import { averageProgress } from "../lib/progress";
import { useAppearance } from "../lib/theme";
import { useShortcut } from "../lib/shortcuts";
import PageHeader from "../components/PageHeader";
import PersonPicker from "../components/PersonPicker";
import SharedWeek from "../components/SharedWeek";
import { DraggableTodo, MOUSE_DRAG, TodoOverlay } from "../components/Todos";
import { draggedTodo, otherTodos } from "../lib/todos";
import { useMyEvents, useWho } from "../lib/useSchedule";
import { useBackdrop } from "../lib/backdrop";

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
  const { classes, assignments, updateAssignment, todos, updateTodo } = useData();
  useBackdrop(classes);
  // ?d=2027-01-12 opens the week holding that date (the workload heatmap links here).
  const [params, setParams] = useSearchParams();
  const [cursor, setCursor] = useState(() => (params.get("d") ? parseISO(params.get("d")) : new Date()));
  useEffect(() => {
    if (params.get("d")) {
      setCursor(parseISO(params.get("d")));
      setParams({}, { replace: true });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [params]);
  const [activeId, setActiveId] = useState(null);

  useShortcut("prev", () => setCursor((c) => addWeeks(c, -1)));
  useShortcut("next", () => setCursor((c) => addWeeks(c, 1)));
  useShortcut("today", () => setCursor(new Date()));

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);

  const { prefs } = useAppearance();
  const weekStart = startOfWeek(cursor);
  // Sunday is hidden unless turned on in Settings; Sunday-dated work then shows
  // in "Bring in from other weeks" so nothing disappears.
  const weekDays = Array.from({ length: 7 }, (_, i) => addDays(weekStart, i)).slice(prefs.showSunday ? 0 : 1);
  const isThisWeek = toISODate(weekStart) === toISODate(startOfWeek(new Date()));
  const weekIsoSet = new Set(weekDays.map(toISODate));
  const isos = [...weekIsoSet];
  const events = useMyEvents(isos[0], isos[isos.length - 1]);
  const person = useWho();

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
  }, [assignments, cursor, prefs.showSunday]);

  const otherWeeks = useMemo(
    () =>
      assignments
        .filter((a) => !weekIsoSet.has(effectiveDate(a)) && a.status !== "done")
        .sort((a, b) => effectiveDate(a).localeCompare(effectiveDate(b)))
        .slice(0, 40),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [assignments, cursor, prefs.showSunday]
  );

  const trayTodos = otherTodos(todos, isos);

  const weekItems = Object.values(byDay).flat();
  const weekPct = averageProgress(weekItems);
  const weekDone = weekItems.filter((a) => a.status === "done").length;

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 4 } }));

  const handleStatus = (id, status) => updateAssignment(id, { status });

  const handleDragEnd = (event) => {
    const { active, over } = event;
    setActiveId(null);
    if (!over) return;
    const todo = draggedTodo(todos, active.id);
    if (todo) {
      if (weekIsoSet.has(over.id) && over.id !== todo.date) updateTodo(todo.id, { date: over.id });
      else if (over.id === "sidebar" && weekIsoSet.has(todo.date)) updateTodo(todo.id, { date: null });
      return;
    }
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

  const activeTodo = draggedTodo(todos, activeId);
  const activeAssignment = assignments.find((a) => a.id === activeId);

  return (
    <div className="page space-y-6 py-8">
      <PageHeader eyebrow={isThisWeek ? "This week" : `Week of ${format(weekDays[0], "MMMM d")}`} title="Weekly planner">
        <div className="flex items-center gap-2">
          <button
            onClick={() => setCursor(new Date())}
            className="inline-flex h-11 items-center rounded-full border border-line bg-surface px-5 text-sm font-semibold text-accent shadow-card transition hover:border-ink/25"
          >
            This week
          </button>
          <div className="flex h-11 items-center rounded-full border border-line bg-surface px-1 shadow-card">
            <button onClick={() => setCursor((c) => addWeeks(c, -1))} aria-label="Previous week" className="icon-btn">
              <ChevronLeft size={18} />
            </button>
            <span className="w-[8.5rem] text-center text-sm font-semibold tabular-nums text-ink">
              {format(weekDays[0], "MMM d")} to {format(weekDays[weekDays.length - 1], "MMM d")}
            </span>
            <button onClick={() => setCursor((c) => addWeeks(c, 1))} aria-label="Next week" className="icon-btn">
              <ChevronRight size={18} />
            </button>
          </div>
        </div>
      </PageHeader>

      <PersonPicker {...person} />
      {person.who !== "me" ? <SharedWeek isos={isos} ids={person.ids} /> : <>
      <div className="card sheen flex flex-wrap items-center gap-x-6 gap-y-3 px-6 py-5">
        <div className="flex items-baseline gap-2.5">
          <span className="font-display text-5xl leading-none tabular-nums text-ink">{weekPct}%</span>
          <span className="text-sm font-semibold text-ink/60">done this week</span>
        </div>
        <div className="h-2.5 min-w-[12rem] flex-1 overflow-hidden rounded-full bg-wash">
          <div className="h-full rounded-full bg-accent transition-all duration-500" style={{ width: `${weekPct}%` }} />
        </div>
        <span className="text-sm font-semibold tabular-nums text-ink/70">
          {weekDone} of {weekItems.length} {weekItems.length === 1 ? "assignment" : "assignments"}
        </span>
      </div>

      <DndContext
        autoScroll={{ threshold: { x: 0.15, y: 0.15 } }}
        sensors={sensors}
        onDragStart={(e) => setActiveId(e.active.id)}
        onDragEnd={handleDragEnd}
        onDragCancel={() => setActiveId(null)}
      >
        <div className="card p-5 sm:p-6">
          <h2 className="mb-4 font-display text-xl text-ink">Bring in from other weeks</h2>
          {otherWeeks.length + trayTodos.length === 0 ? (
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
              {trayTodos.length > 0 && (
                <ul aria-label="To-dos" className="flex items-start gap-2.5">
                  {trayTodos.map((t) => <DraggableTodo key={t.id} todo={t} showDate handle={`w-48 flex-shrink-0 ${MOUSE_DRAG}`} />)}
                </ul>
              )}
            </OtherWeeksDrop>
          )}
        </div>

        <div className={`grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3 ${prefs.showSunday ? "xl:grid-cols-7" : "xl:grid-cols-6"}`}>
          {weekDays.map((day) => {
            const iso = toISODate(day);
            return (
              <DroppableDay key={iso} day={day} iso={iso} items={byDay[iso] || []} events={events[iso]} classesById={classesById} onStatusChange={handleStatus} />
            );
          })}
        </div>

        <DragOverlay>
          {activeTodo && <TodoOverlay todo={activeTodo} />}
          {activeAssignment ? (
            <div className="w-56">
              <DraggableAssignment overlay assignment={activeAssignment} klass={classesById[activeAssignment.class_id]} onStatusChange={() => {}} />
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>
      </>}
    </div>
  );
}
