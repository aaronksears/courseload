import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { format, isToday, parseISO } from "date-fns";
import { DndContext, DragOverlay, MouseSensor, TouchSensor, pointerWithin, rectIntersection, useDraggable, useDroppable, useSensor, useSensors } from "@dnd-kit/core";
import { ChevronLeft, ChevronRight, CalendarClock, CalendarDays, ChevronDown } from "lucide-react";
import { useData } from "../context/DataContext";
import { useAppearance } from "../lib/theme";
import { useShortcut } from "../lib/shortcuts";
import { addDays, addWeeks, startOfWeek, toISODate } from "../lib/dates";
import { averageProgress } from "../lib/progress";
import { typeInfo } from "../lib/constants";
import { useQuickView } from "../components/QuickView";
import { plannedDate } from "./MoveSheet";
import PersonPicker from "../components/PersonPicker";
import SharedWeek from "../components/SharedWeek";
import DayEvents from "../components/DayEvents";
import { DayTodos, DraggableTodo, TodoOverlay, TOUCH_DRAG } from "../components/Todos";
import { draggedTodo, otherTodos } from "../lib/todos";
import { useMyEvents, useWho } from "../lib/useSchedule";

const clearSelection = () => window.getSelection?.()?.removeAllRanges();
import { TouchRow, RoundButton, useWide } from "./ui";
import { useBackdrop } from "../lib/backdrop";

// Weekly planner for touch screens.
// Phone: a row of day buttons at the top and the chosen day's work below; swipe
// sideways to change day. Tablet: every day as a column.
// Moving work: tap the calendar button on a card (or "Plan a day" in its
// details) to pick a day, or press and hold a card and drag it onto a day.

function Draggable({ id, children }) {
  const { attributes, listeners, setNodeRef, isDragging } = useDraggable({ id });
  return (
    <div ref={setNodeRef} {...attributes} {...listeners} className={`touch-drag ${isDragging ? "opacity-30" : ""}`}>
      {children}
    </div>
  );
}

function DayPill({ day, iso, selected, count, pct, onSelect }) {
  const { setNodeRef, isOver } = useDroppable({ id: iso });
  const today = isToday(day);
  // The drop area is the pill plus half the gap on each side, so there's no
  // dead space between days while dragging.
  return (
    <div ref={setNodeRef} className="px-[3px]">
    <button
      type="button"
      onClick={() => onSelect(iso)}
      aria-pressed={selected}
      className={`relative flex h-[4.5rem] w-full flex-col items-center justify-center rounded-2xl border transition ${
        isOver
          ? "scale-105 border-accent bg-accent/20 text-ink"
          : selected
            ? "border-ink bg-ink text-paper"
            : today
              ? "border-accent/60 bg-surface text-ink"
              : "border-line bg-surface/80 text-ink"
      }`}
    >
      <span className={`text-[11px] font-semibold uppercase tracking-[0.08em] ${selected ? "opacity-75" : today ? "text-accent" : "text-ink/55"}`}>
        {format(day, "EEE")}
      </span>
      <span className="font-display text-xl leading-tight">{format(day, "d")}</span>
      <span className="flex h-2 items-center gap-0.5">
        {count > 0 &&
          (count <= 4 ? (
            Array.from({ length: count }, (_, i) => (
              <span key={i} className={`h-1 w-1 rounded-full ${selected ? "bg-paper/80" : pct === 100 ? "bg-success" : "bg-ink/40"}`} />
            ))
          ) : (
            <span className={`text-[10px] font-semibold leading-none tabular-nums ${selected ? "opacity-80" : "text-ink/55"}`}>{count}</span>
          ))}
      </span>
    </button>
    </div>
  );
}

function DayColumn({ day, iso, items, events, render }) {
  const { setNodeRef, isOver } = useDroppable({ id: iso });
  const today = isToday(day);
  const pct = averageProgress(items);
  return (
    <div ref={setNodeRef} className={`flex flex-col rounded-card border p-2.5 transition ${isOver ? "border-accent bg-accent/10" : "border-line bg-surface/60"}`}>
      <div className="mb-2 flex items-center justify-between px-1.5">
        <div>
          <p className={`text-[11px] font-semibold uppercase tracking-[0.1em] ${today ? "text-accent" : "text-ink/55"}`}>{today ? "Today" : format(day, "EEEE")}</p>
          <p className="font-display text-xl leading-tight text-ink">{format(day, "MMM d")}</p>
        </div>
        <div className="flex items-center gap-1">
          {items.length > 0 && <span className="text-xs font-semibold tabular-nums text-ink/55">{pct}%</span>}
          <Link to={`/day?d=${iso}`} aria-label={`Plan the hours of ${format(day, "EEEE")}`} className="inline-flex h-11 w-11 items-center justify-center rounded-full text-ink/55 active:bg-wash">
            <CalendarClock size={18} />
          </Link>
        </div>
      </div>
      <div className="flex flex-1 flex-col gap-2">
        <DayEvents events={events} />
        <DayTodos iso={iso} handle={TOUCH_DRAG} />
        {items.map(render)}
        {items.length === 0 && <p className="flex flex-1 items-center justify-center rounded-2xl border border-dashed border-line py-6 text-xs text-ink/45">Nothing planned</p>}
      </div>
    </div>
  );
}

export default function TouchWeek() {
  const { classes, assignments, updateAssignment, todos, updateTodo } = useData();
  useBackdrop(classes);
  const { prefs } = useAppearance();
  const quickView = useQuickView();
  const wide = useWide();
  const [params, setParams] = useSearchParams();
  const [cursor, setCursor] = useState(() => (params.get("d") ? parseISO(params.get("d")) : new Date()));
  const [selected, setSelected] = useState(() => toISODate(params.get("d") ? parseISO(params.get("d")) : new Date()));
  const [activeId, setActiveId] = useState(null);
  const [showOther, setShowOther] = useState(false);
  const swipe = useRef(null);

  useEffect(() => {
    if (params.get("d")) {
      setCursor(parseISO(params.get("d")));
      setSelected(params.get("d"));
      setParams({}, { replace: true });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [params]);

  const weekStart = startOfWeek(cursor);
  const weekDays = Array.from({ length: 7 }, (_, i) => addDays(weekStart, i)).slice(prefs.showSunday ? 0 : 1);
  const isos = weekDays.map(toISODate);
  const weekKey = isos.join();
  const events = useMyEvents(isos[0], isos[isos.length - 1]);
  const person = useWho();

  // Keep a day of the shown week selected: today if it's in view, else the first day.
  useEffect(() => {
    if (!isos.includes(selected)) {
      const today = toISODate(new Date());
      setSelected(isos.includes(today) ? today : isos[0]);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [weekKey]);

  const goWeek = (n) => setCursor((c) => addWeeks(c, n));
  useShortcut("prev", () => goWeek(-1));
  useShortcut("next", () => goWeek(1));
  useShortcut("today", () => setCursor(new Date()));

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);

  const byDay = useMemo(() => {
    const map = Object.fromEntries(isos.map((iso) => [iso, []]));
    for (const a of assignments) {
      const d = plannedDate(a);
      if (map[d]) map[d].push(a);
    }
    for (const list of Object.values(map)) list.sort((a, b) => (a.status === "done") - (b.status === "done") || (a.due_time || "99:99").localeCompare(b.due_time || "99:99"));
    return map;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [assignments, weekKey]);

  const otherWeeks = useMemo(
    () =>
      assignments
        .filter((a) => !isos.includes(plannedDate(a)) && a.status !== "done")
        .sort((a, b) => plannedDate(a).localeCompare(plannedDate(b)))
        .slice(0, 40),
    // eslint-disable-next-line react-hooks/exhaustive-deps
    [assignments, weekKey]
  );

  const trayTodos = otherTodos(todos, isos);

  const weekItems = Object.values(byDay).flat();
  const weekPct = averageProgress(weekItems);
  const weekDone = weekItems.filter((a) => a.status === "done").length;

  const onStatus = (id, status) => updateAssignment(id, { status });

  // Hold for a moment to pick a card up, so a normal swipe still scrolls.
  const sensors = useSensors(
    useSensor(TouchSensor, { activationConstraint: { delay: 280, tolerance: 8 } }),
    useSensor(MouseSensor, { activationConstraint: { distance: 4 } })
  );
  const onDragEnd = ({ active, over }) => {
    clearSelection();
    setActiveId(null);
    if (!over) return;
    const todo = draggedTodo(todos, active.id);
    if (todo) {
      if (isos.includes(over.id) && over.id !== todo.date) {
        updateTodo(todo.id, { date: over.id });
        setSelected(over.id);
      }
      return;
    }
    const a = assignments.find((x) => x.id === active.id);
    if (a && isos.includes(over.id) && over.id !== plannedDate(a)) {
      updateAssignment(a.id, { scheduled_date: over.id });
      setSelected(over.id);
    }
  };

  const moveButton = (a) => (
    <RoundButton label={`Move ${a.title} to another day`} onClick={() => quickView.move?.(a.id)}>
      <CalendarDays size={18} />
    </RoundButton>
  );

  const card = (a, showDate = false) => (
    <Draggable key={a.id} id={a.id}>
      <TouchRow assignment={a} klass={classesById[a.class_id]} onStatus={onStatus} showDate={showDate} action={moveButton(a)} />
    </Draggable>
  );

  // Swipe the day list sideways to go to the next or previous day.
  const onTouchStart = (e) => {
    const t = e.touches[0];
    swipe.current = { x: t.clientX, y: t.clientY };
  };
  const onTouchEnd = (e) => {
    if (!swipe.current || activeId) return;
    const t = e.changedTouches[0];
    const dx = t.clientX - swipe.current.x;
    const dy = t.clientY - swipe.current.y;
    swipe.current = null;
    if (Math.abs(dx) < 70 || Math.abs(dx) < Math.abs(dy) * 1.5) return;
    const i = isos.indexOf(selected) + (dx < 0 ? 1 : -1);
    if (i >= 0 && i < isos.length) setSelected(isos[i]);
    else {
      goWeek(dx < 0 ? 1 : -1);
      setSelected(toISODate(addDays(parseISO(selected), dx < 0 ? (prefs.showSunday ? 1 : 2) : prefs.showSunday ? -1 : -2)));
    }
  };

  const activeTodo = draggedTodo(todos, activeId);
  const active = assignments.find((a) => a.id === activeId);
  const selDay = parseISO(selected);
  const selItems = byDay[selected] || [];

  return (
    <div className="mx-auto max-w-6xl space-y-5 px-4 pt-6 md:px-6">
      <div className="flex items-end justify-between gap-3">
        <div className="min-w-0">
          <p className="eyebrow">
            {format(weekDays[0], "MMM d")} to {format(weekDays[weekDays.length - 1], "MMM d")}
          </p>
          <h1 className="font-display text-[2rem] leading-tight text-ink md:text-4xl">Your week</h1>
        </div>
        <div className="flex flex-shrink-0 items-center rounded-full border border-line bg-surface shadow-card">
          <RoundButton label="Previous week" onClick={() => goWeek(-1)}>
            <ChevronLeft size={20} />
          </RoundButton>
          <button type="button" onClick={() => setCursor(new Date())} className="h-11 px-1 text-sm font-semibold text-accent">
            Today
          </button>
          <RoundButton label="Next week" onClick={() => goWeek(1)}>
            <ChevronRight size={20} />
          </RoundButton>
        </div>
      </div>

      <PersonPicker {...person} />
      {person.who !== "me" ? <SharedWeek isos={isos} ids={person.ids} /> : <>
      <div className="card flex items-center gap-4 px-5 py-4">
        <span className="font-display text-4xl leading-none tabular-nums text-ink">{weekPct}%</span>
        <div className="min-w-0 flex-1">
          <div className="h-2 overflow-hidden rounded-full bg-wash">
            <div className="h-full rounded-full bg-accent transition-all duration-500" style={{ width: `${weekPct}%` }} />
          </div>
          <p className="mt-1.5 text-xs font-semibold tabular-nums text-ink/60">
            {weekDone} of {weekItems.length} done this week
          </p>
        </div>
      </div>

      <DndContext
        sensors={sensors}
        // The day under your finger wins (not whichever day the dragged card
        // overlaps most). On a phone the day row is pinned at the top, so the
        // page doesn't scroll while you drag toward it.
        collisionDetection={(args) => {
          const hit = pointerWithin(args);
          return hit.length ? hit : wide ? rectIntersection(args) : [];
        }}
        autoScroll={wide ? { threshold: { x: 0, y: 0.12 } } : false}
        onDragStart={(e) => {
          clearSelection();
          setActiveId(e.active.id);
        }}
        onDragEnd={onDragEnd}
        onDragCancel={() => setActiveId(null)}
      >
        {/* Phone */}
        {!wide && (
        <div>
          <div className="sticky top-[calc(3.5rem+env(safe-area-inset-top))] z-30 -mx-4 bg-paper/90 px-4 py-2 backdrop-blur-md">
            <div className="-mx-[3px] grid" style={{ gridTemplateColumns: `repeat(${weekDays.length}, minmax(0, 1fr))` }}>
              {weekDays.map((d, i) => (
                <DayPill
                  key={isos[i]}
                  day={d}
                  iso={isos[i]}
                  selected={selected === isos[i]}
                  count={byDay[isos[i]].length}
                  pct={averageProgress(byDay[isos[i]])}
                  onSelect={setSelected}
                />
              ))}
            </div>
            {activeId && <p className="pt-2 text-center text-xs font-semibold text-accent">Drop it on a day</p>}
          </div>

          <section className="mt-3 min-h-[40vh]" onTouchStart={onTouchStart} onTouchEnd={onTouchEnd}>
            <div className="mb-3 flex items-center justify-between">
              <div>
                <p className={`text-[11px] font-semibold uppercase tracking-[0.1em] ${isToday(selDay) ? "text-accent" : "text-ink/55"}`}>
                  {isToday(selDay) ? "Today" : format(selDay, "EEEE")}
                </p>
                <h2 className="font-display text-2xl leading-tight text-ink">{format(selDay, "MMMM d")}</h2>
              </div>
              <Link to={`/day?d=${selected}`} className="btn-ghost h-11 !px-4">
                <CalendarClock size={16} /> Plan hours
              </Link>
            </div>
            <DayEvents events={events[selected]} className="mb-3" />
            <DayTodos key={selected} iso={selected} handle={TOUCH_DRAG} className="mb-3" />
            {selItems.length === 0 ? (
              <p className="rounded-2xl border border-dashed border-line px-6 py-10 text-center text-sm text-ink/50">
                Nothing planned. Tap the calendar button on any assignment, or hold one and drag it onto a day.
              </p>
            ) : (
              <div className="space-y-2">{selItems.map((a) => card(a))}</div>
            )}
          </section>
        </div>
        )}

        {/* Tablet */}
        {wide && (
        <div className={`grid gap-3 md:grid-cols-2 lg:grid-cols-3 ${weekDays.length === 7 ? "xl:grid-cols-4" : ""}`}>
          {weekDays.map((d, i) => (
            <DayColumn key={isos[i]} day={d} iso={isos[i]} items={byDay[isos[i]]} events={events[isos[i]]} render={(a) => card(a)} />
          ))}
        </div>
        )}

        <section className="card overflow-hidden">
          <button type="button" onClick={() => setShowOther((v) => !v)} className="flex min-h-[3.5rem] w-full items-center justify-between gap-3 px-5 text-left">
            <span>
              <span className="block font-display text-xl text-ink">Bring in from other weeks</span>
              <span className="block text-xs text-ink/55">{otherWeeks.length + trayTodos.length} still to do</span>
            </span>
            <ChevronDown size={20} className={`flex-shrink-0 text-ink/50 transition ${showOther ? "rotate-180" : ""}`} />
          </button>
          {showOther && (
            <div className="space-y-2 px-3 pb-3">
              {otherWeeks.length + trayTodos.length === 0 ? <p className="py-4 text-center text-xs text-ink/55">Nothing else pending.</p> : otherWeeks.map((a) => card(a, true))}
              {trayTodos.length > 0 && <ul aria-label="To-dos" className="space-y-1.5">{trayTodos.map((t) => <DraggableTodo key={t.id} todo={t} showDate handle={TOUCH_DRAG} />)}</ul>}
            </div>
          )}
        </section>

        <DragOverlay dropAnimation={null}>
          {activeTodo && <TodoOverlay todo={activeTodo} />}
          {active ? (
            <div className="w-48 rotate-2 rounded-2xl border border-line bg-surface px-4 py-3 shadow-lift">
              <p className="truncate text-sm font-semibold text-ink">{active.title}</p>
              <p className="text-xs" style={{ color: typeInfo(active.type).color }}>
                {classesById[active.class_id]?.name}
              </p>
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>
      </>}
    </div>
  );
}
