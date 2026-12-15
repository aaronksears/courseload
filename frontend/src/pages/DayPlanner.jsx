import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { DndContext, DragOverlay, PointerSensor, useDraggable, useDroppable, useSensor, useSensors } from "@dnd-kit/core";
import { ChevronLeft, ChevronRight, Plus, X, GripHorizontal, MapPin, Clock } from "lucide-react";
import { addDays, format, isToday, parseISO } from "date-fns";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { toISODate } from "../lib/dates";
import { typeInfo } from "../lib/constants";
import { useShortcut } from "../lib/shortcuts";
import { useQuickView } from "../components/QuickView";
import DraggableAssignment from "../components/DraggableAssignment";
import StatusButton from "../components/StatusButton";
import { DAY_CODES, formatClock, formatDuration, formatRange, layoutLanes, snap, toHHMM, toMinutes } from "../lib/blocks";

const PX_PER_MIN = 64 / 60; // one hour = 64px
const STEP = 15;
const effectiveDate = (a) => a.scheduled_date || a.preferred_date || a.due_date;
const defaultLength = (a) => Math.max(STEP, snap(a?.estimated_minutes || 60));

/* ---------- Timeline pieces ---------- */

function Block({ block, assignment, klass, top, height, left, width, onResize, onRemove, onStatus, preview }) {
  const quickView = useQuickView();
  const { attributes, listeners, setNodeRef, transform, isDragging } = useDraggable({ id: `block:${block.id}`, disabled: preview });
  const t = typeInfo(assignment?.type);
  const color = klass?.color || "rgb(var(--accent))";
  const done = assignment ? assignment.status === "done" : block.done;
  const start = toMinutes(block.start);
  const short = height < 40;

  // Drag the bottom edge to change the length, in 15 minute steps.
  const startResize = (e) => {
    e.stopPropagation();
    e.preventDefault();
    const y0 = e.clientY;
    const m0 = block.minutes;
    let latest = m0;
    const move = (ev) => {
      latest = Math.max(STEP, snap(m0 + (ev.clientY - y0) / PX_PER_MIN));
      onResize(block.id, latest, false);
    };
    const up = () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", up);
      onResize(block.id, latest, true);
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", up);
  };

  return (
    <div
      ref={setNodeRef}
      {...attributes}
      {...listeners}
      onClick={(e) => assignment && quickView.open(assignment.id, e.currentTarget)}
      className={`group absolute cursor-grab touch-none select-none overflow-hidden rounded-xl border text-left transition-shadow active:cursor-grabbing ${
        isDragging ? "z-30 shadow-lift" : "z-10 hover:z-20 hover:shadow-card"
      } ${preview ? "pointer-events-none border-dashed opacity-70" : ""}`}
      style={{
        top,
        height,
        left: `calc(${left}% + 2px)`,
        width: `calc(${width}% - 4px)`,
        transform: transform ? `translateY(${transform.y}px)` : undefined,
        backgroundColor: `color-mix(in srgb, ${color} 16%, rgb(var(--surface)))`,
        borderColor: `color-mix(in srgb, ${color} 45%, transparent)`,
        borderLeft: `4px solid ${color}`,
      }}
    >
      <div className={`flex h-full gap-2 px-2.5 ${short ? "items-center py-0.5" : "items-start py-1.5"}`}>
        <div className="min-w-0 flex-1">
          <p className={`truncate text-[13px] font-semibold leading-[18px] text-ink ${done ? "line-through opacity-55" : ""}`}>
            {assignment ? assignment.title : block.title}
          </p>
          {!short && (
            <p className="truncate text-[11px] text-ink/65">
              {formatRange(start, block.minutes)}
              {assignment && ` · ${t.label}`}
            </p>
          )}
        </div>
        {!preview && (
          <span className="flex items-center gap-1">
            <button
              onPointerDown={(e) => e.stopPropagation()}
              onClick={(e) => {
                e.stopPropagation();
                onRemove(block.id);
              }}
              aria-label="Take off the timeline"
              title="Take off the timeline"
              className="hidden h-5 w-5 items-center justify-center rounded-full text-ink/55 hover:bg-ink/10 hover:text-ink group-hover:flex"
            >
              <X size={12} />
            </button>
            <StatusButton
              status={assignment ? assignment.status : block.done ? "done" : "not_started"}
              onChange={(s) => onStatus(block, assignment, s)}
              size={16}
            />
          </span>
        )}
      </div>
      {!preview && (
        <div
          onPointerDown={startResize}
          className="absolute inset-x-0 bottom-0 flex h-2.5 cursor-ns-resize items-center justify-center opacity-0 transition group-hover:opacity-100"
          title="Drag to change the length"
        >
          <GripHorizontal size={12} className="text-ink/50" />
        </div>
      )}
    </div>
  );
}

function ClassMeeting({ klass, top, height, left, width }) {
  return (
    <div
      className="absolute z-0 overflow-hidden rounded-xl border border-dashed px-2.5 py-1"
      style={{
        top,
        height,
        left: `calc(${left}% + 2px)`,
        width: `calc(${width}% - 4px)`,
        borderColor: `color-mix(in srgb, ${klass.color} 55%, transparent)`,
        background: `repeating-linear-gradient(135deg, color-mix(in srgb, ${klass.color} 10%, transparent) 0 6px, transparent 6px 12px)`,
      }}
      title={`${klass.name} meets`}
    >
      <p className="truncate text-[12px] font-semibold text-ink/75">{klass.name}</p>
      {height > 36 && (
        <p className="flex items-center gap-1 truncate text-[11px] text-ink/55">
          <MapPin size={10} /> Class{klass.location || klass.room ? ` · ${[klass.location, klass.room].filter(Boolean).join(" ")}` : ""}
        </p>
      )}
    </div>
  );
}

function Timeline({ children, dayStart, dayEnd, timelineRef, onEmptyClick, nowMin }) {
  const { setNodeRef, isOver } = useDroppable({ id: "timeline" });
  const hours = [];
  for (let h = dayStart / 60; h < dayEnd / 60; h++) hours.push(h);
  const setRefs = (el) => {
    setNodeRef(el);
    timelineRef.current = el;
  };
  return (
    <div className="flex">
      <div className="w-14 flex-shrink-0 select-none">
        {hours.map((h) => (
          <div key={h} className="relative" style={{ height: 60 * PX_PER_MIN }}>
            <span className="absolute -top-2 right-2 text-[11px] font-semibold tabular-nums text-ink/50">{formatClock(h * 60)}</span>
          </div>
        ))}
      </div>
      <div
        ref={setRefs}
        onClick={(e) => {
          if (e.target !== e.currentTarget) return;
          const y = e.clientY - e.currentTarget.getBoundingClientRect().top;
          onEmptyClick(Math.floor((dayStart + y / PX_PER_MIN) / STEP) * STEP);
        }}
        className={`relative flex-1 cursor-copy rounded-xl border transition ${isOver ? "border-accent/50 bg-accent/5" : "border-line bg-surface/60"}`}
        style={{
          height: (dayEnd - dayStart) * PX_PER_MIN,
          backgroundImage: `linear-gradient(rgb(var(--line) / 0.8) 1px, transparent 1px), linear-gradient(rgb(var(--line) / 0.35) 1px, transparent 1px)`,
          backgroundSize: `100% ${60 * PX_PER_MIN}px, 100% ${30 * PX_PER_MIN}px`,
        }}
      >
        {children}
        {nowMin != null && nowMin >= dayStart && nowMin <= dayEnd && (
          <div className="pointer-events-none absolute inset-x-0 z-20 flex items-center" style={{ top: (nowMin - dayStart) * PX_PER_MIN }}>
            <span className="-ml-1 h-2.5 w-2.5 rounded-full bg-bloom" />
            <span className="h-0.5 flex-1 bg-bloom" />
          </div>
        )}
      </div>
    </div>
  );
}

function Tray({ children }) {
  const { setNodeRef, isOver } = useDroppable({ id: "tray" });
  return (
    <div ref={setNodeRef} className={`space-y-2 rounded-xl p-1 transition ${isOver ? "bg-accent/10 ring-2 ring-accent/40" : ""}`}>
      {children}
    </div>
  );
}

/* ---------- Add a block (anything that isn't an assignment) ---------- */

function AddBlockForm({ start, onAdd, onCancel }) {
  const [title, setTitle] = useState("");
  const [time, setTime] = useState(toHHMM(start));
  const [length, setLength] = useState(60);
  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        if (title.trim()) onAdd({ title: title.trim(), start: time, minutes: Number(length) });
      }}
      className="card space-y-3 p-4"
    >
      <p className="font-display text-lg text-ink">Add a block</p>
      <input className="input" autoFocus value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Study group, gym, work shift…" />
      <div className="grid grid-cols-2 gap-3">
        <div>
          <label className="label">Starts</label>
          <input type="time" step={900} className="input" value={time} onChange={(e) => setTime(e.target.value)} />
        </div>
        <div>
          <label className="label">Length</label>
          <select className="input" value={length} onChange={(e) => setLength(e.target.value)}>
            {[15, 30, 45, 60, 90, 120, 180, 240].map((m) => (
              <option key={m} value={m}>
                {formatDuration(m)}
              </option>
            ))}
          </select>
        </div>
      </div>
      <div className="flex justify-end gap-2">
        <button type="button" className="btn-ghost !py-2" onClick={onCancel}>
          Cancel
        </button>
        <button className="btn-primary !py-2" disabled={!title.trim()}>
          Add
        </button>
      </div>
    </form>
  );
}

/* ---------- Page ---------- */

export default function DayPlanner() {
  const { classes, assignments, updateAssignment } = useData();
  const [params, setParams] = useSearchParams();
  const [day, setDay] = useState(() => (params.get("d") ? parseISO(params.get("d")) : new Date()));
  const [blocks, setBlocks] = useState([]);
  const [loadError, setLoadError] = useState("");
  const [activeId, setActiveId] = useState(null);
  const [ghost, setGhost] = useState(null); // { start, minutes } while dragging from the list
  const [adding, setAdding] = useState(null); // start minute for the add form
  const [now, setNow] = useState(new Date());
  const timelineRef = useRef(null);
  const scrollRef = useRef(null);
  const iso = toISODate(day);

  useEffect(() => {
    if (params.get("d")) {
      setDay(parseISO(params.get("d")));
      setParams({}, { replace: true });
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [params]);

  useShortcut("prev", () => setDay((d) => addDays(d, -1)));
  useShortcut("next", () => setDay((d) => addDays(d, 1)));
  useShortcut("today", () => setDay(new Date()));

  useEffect(() => {
    const t = setInterval(() => setNow(new Date()), 60000);
    return () => clearInterval(t);
  }, []);

  useEffect(() => {
    let live = true;
    setLoadError("");
    api
      .get("/blocks", { params: { start: iso } })
      .then((res) => live && setBlocks(res.data))
      .catch(() => live && setLoadError("Couldn't load this day's blocks."));
    return () => {
      live = false;
    };
  }, [iso]);

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);
  const assignmentsById = useMemo(() => Object.fromEntries(assignments.map((a) => [a.id, a])), [assignments]);
  // Blocks whose assignment is hidden by the semester picker stay out of view.
  const visibleBlocks = blocks.filter((b) => !b.assignment_id || assignmentsById[b.assignment_id]);

  // What the weekly planner put on this day, then what's due in the next few days.
  const forToday = useMemo(
    () =>
      assignments
        .filter((a) => effectiveDate(a) === iso)
        .sort((a, b) => (a.status === "done") - (b.status === "done") || (a.due_time || "99").localeCompare(b.due_time || "99")),
    [assignments, iso]
  );
  const dueSoon = useMemo(() => {
    const until = toISODate(addDays(day, 3));
    return assignments
      .filter((a) => a.status !== "done" && effectiveDate(a) !== iso && a.due_date >= iso && a.due_date <= until)
      .sort((a, b) => a.due_date.localeCompare(b.due_date));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [assignments, iso]);
  const plannedMinutes = (id) => visibleBlocks.filter((b) => b.assignment_id === id).reduce((s, b) => s + b.minutes, 0);

  const meetings = useMemo(
    () =>
      classes
        .filter((c) => c.start_time && c.end_time && (c.meeting_days || "").split(",").includes(DAY_CODES[day.getDay()]))
        .map((c) => ({ klass: c, start: toMinutes(c.start_time), end: toMinutes(c.end_time) }))
        .filter((m) => m.end > m.start),
    [classes, day]
  );

  // The visible hours: 7 AM to 11 PM, widened to fit anything outside that.
  const times = [...visibleBlocks.map((b) => [toMinutes(b.start), toMinutes(b.start) + b.minutes]), ...meetings.map((m) => [m.start, m.end])];
  const dayStart = Math.min(7 * 60, ...times.map(([s]) => Math.floor(s / 60) * 60));
  const dayEnd = Math.min(24 * 60, Math.max(23 * 60, ...times.map(([, e]) => Math.ceil(e / 60) * 60)));
  const today = isToday(day);
  const nowMin = today ? now.getHours() * 60 + now.getMinutes() : null;

  // Open the timeline near the start of the day's plan, or near now.
  useEffect(() => {
    const el = scrollRef.current;
    if (!el) return;
    const first = Math.min(...visibleBlocks.map((b) => toMinutes(b.start)), ...meetings.map((m) => m.start), today ? nowMin : 9 * 60);
    el.scrollTop = Math.max(0, (first - 60 - dayStart) * PX_PER_MIN);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [iso, blocks.length === 0]);

  const layout = useMemo(() => {
    const items = [
      ...meetings.map((m) => ({ kind: "class", m, start: m.start, end: m.end })),
      ...visibleBlocks.map((b) => ({ kind: "block", b, start: toMinutes(b.start), end: toMinutes(b.start) + b.minutes })),
    ];
    if (ghost) items.push({ kind: "ghost", start: ghost.start, end: ghost.start + ghost.minutes });
    return { items, lanes: layoutLanes(items) };
  }, [meetings, visibleBlocks, ghost]);

  /* ----- Changes ----- */

  const saveBlock = useCallback(async (id, patch) => {
    setBlocks((prev) => prev.map((b) => (b.id === id ? { ...b, ...patch } : b)));
    try {
      const res = await api.put(`/blocks/${id}`, patch);
      setBlocks((prev) => prev.map((b) => (b.id === id ? res.data : b)));
    } catch {
      setLoadError("That change didn't save. Check your connection.");
    }
  }, []);

  const addBlock = async (payload) => {
    try {
      const res = await api.post("/blocks", { date: iso, ...payload });
      setBlocks((prev) => [...prev, res.data]);
    } catch {
      setLoadError("Couldn't add that block. Check your connection.");
    }
  };

  const removeBlock = async (id) => {
    setBlocks((prev) => prev.filter((b) => b.id !== id));
    await api.delete(`/blocks/${id}`).catch(() => {});
  };

  const resize = (id, minutes, commit) => {
    if (commit) saveBlock(id, { minutes });
    else setBlocks((prev) => prev.map((b) => (b.id === id ? { ...b, minutes } : b)));
  };

  const setStatus = (block, assignment, status) => {
    if (assignment) updateAssignment(assignment.id, { status });
    else saveBlock(block.id, { done: status === "done" });
  };

  /* ----- Drag and drop ----- */

  const sensors = useSensors(useSensor(PointerSensor, { activationConstraint: { distance: 4 } }));
  const dropStart = (rect, minutes) => {
    const tl = timelineRef.current?.getBoundingClientRect();
    if (!tl || !rect) return null;
    const raw = dayStart + (rect.top - tl.top) / PX_PER_MIN;
    return Math.max(dayStart, Math.min(dayEnd - minutes, snap(raw)));
  };

  const onDragMove = ({ active, over }) => {
    if (String(active.id).startsWith("block:")) return;
    if (over?.id !== "timeline") return setGhost(null);
    const minutes = defaultLength(assignmentsById[active.id]);
    const start = dropStart(active.rect.current.translated, minutes);
    setGhost(start == null ? null : { start, minutes });
  };

  const onDragEnd = ({ active, over, delta }) => {
    setActiveId(null);
    setGhost(null);
    const id = String(active.id);
    if (id.startsWith("block:")) {
      const block = blocks.find((b) => `block:${b.id}` === id);
      if (!block) return;
      if (over?.id === "tray") return removeBlock(block.id);
      const start = Math.max(dayStart, Math.min(dayEnd - block.minutes, snap(toMinutes(block.start) + delta.y / PX_PER_MIN)));
      if (toHHMM(start) !== block.start) saveBlock(block.id, { start: toHHMM(start) });
      return;
    }
    if (over?.id !== "timeline") return;
    const a = assignmentsById[id];
    const minutes = defaultLength(a);
    const start = dropStart(active.rect.current.translated, minutes);
    if (start != null) addBlock({ assignment_id: a.id, start: toHHMM(start), minutes });
  };

  const activeAssignment = activeId && !String(activeId).startsWith("block:") ? assignmentsById[activeId] : null;
  const totalPlanned = visibleBlocks.reduce((s, b) => s + b.minutes, 0);
  const withTime = forToday.filter((a) => plannedMinutes(a.id) > 0).length;

  const trayCard = (a) => {
    const planned = plannedMinutes(a.id);
    return (
      <div key={a.id}>
        <DraggableAssignment assignment={a} klass={classesById[a.class_id]} onStatusChange={(id, status) => updateAssignment(id, { status })} />
        {planned > 0 && (
          <p className="mt-1 flex items-center gap-1 pl-1 text-[11px] font-semibold text-accent">
            <Clock size={11} /> {formatDuration(planned)} on the timeline
          </p>
        )}
      </div>
    );
  };

  return (
    <div className="page space-y-6 py-10">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <p className="eyebrow">{today ? "Today" : format(day, "EEEE")}</p>
          <h1 className="font-display text-4xl leading-tight text-ink sm:text-5xl">Daily planner</h1>
        </div>
        <div className="flex items-center gap-2">
          <button
            onClick={() => setDay(new Date())}
            className="inline-flex h-11 items-center rounded-full border border-line bg-surface px-5 text-sm font-semibold text-accent shadow-card transition hover:border-ink/25"
          >
            Today
          </button>
          <div className="flex h-11 items-center rounded-full border border-line bg-surface px-1 shadow-card">
            <button onClick={() => setDay((d) => addDays(d, -1))} aria-label="Previous day" className="icon-btn">
              <ChevronLeft size={18} />
            </button>
            <span className="w-[9.5rem] text-center text-sm font-semibold tabular-nums text-ink">{format(day, "EEE, MMM d")}</span>
            <button onClick={() => setDay((d) => addDays(d, 1))} aria-label="Next day" className="icon-btn">
              <ChevronRight size={18} />
            </button>
          </div>
        </div>
      </div>

      <div className="card sheen flex flex-wrap items-center gap-x-6 gap-y-3 px-6 py-5">
        <div className="flex items-baseline gap-2.5">
          <span className="font-display text-5xl leading-none tabular-nums text-ink">{formatDuration(totalPlanned) || "0m"}</span>
          <span className="text-sm font-semibold text-ink/60">planned</span>
        </div>
        <span className="text-sm text-ink/65">
          {forToday.length === 0
            ? "Nothing scheduled for this day yet. Drag work onto it in the weekly planner, or pick from what's due soon."
            : `${withTime} of ${forToday.length} ${forToday.length === 1 ? "assignment has" : "assignments have"} time set aside.`}
        </span>
      </div>

      {loadError && <p className="alert-error">{loadError}</p>}

      <DndContext
        sensors={sensors}
        autoScroll={{ threshold: { x: 0, y: 0.12 } }}
        onDragStart={(e) => setActiveId(e.active.id)}
        onDragMove={onDragMove}
        onDragEnd={onDragEnd}
        onDragCancel={() => {
          setActiveId(null);
          setGhost(null);
        }}
      >
        <div className="grid gap-5 lg:grid-cols-[20rem_1fr]">
          <aside className="space-y-5">
            <div className="card p-4">
              <h2 className="font-display text-xl text-ink">For this day</h2>
              <p className="mb-3 text-xs text-ink/60">From your weekly planner. Drag onto the timeline to set the time.</p>
              <Tray>
                {forToday.length ? forToday.map(trayCard) : <p className="rounded-xl border border-dashed border-line py-6 text-center text-xs text-ink/50">Nothing here yet</p>}
              </Tray>
            </div>
            {dueSoon.length > 0 && (
              <div className="card p-4">
                <h2 className="font-display text-xl text-ink">Due soon</h2>
                <p className="mb-3 text-xs text-ink/60">Due in the next three days and planned for another day.</p>
                <div className="space-y-2">{dueSoon.slice(0, 8).map(trayCard)}</div>
              </div>
            )}
            {adding != null ? (
              <AddBlockForm
                start={adding}
                onCancel={() => setAdding(null)}
                onAdd={(p) => {
                  addBlock(p);
                  setAdding(null);
                }}
              />
            ) : (
              <button className="btn-ghost w-full" onClick={() => setAdding(today ? snap(nowMin + 15) : 9 * 60)}>
                <Plus size={16} /> Add a block
              </button>
            )}
          </aside>

          <section className="card p-3 sm:p-4">
            <div ref={scrollRef} className="max-h-[72vh] overflow-y-auto pr-1 pt-2">
              <Timeline dayStart={dayStart} dayEnd={dayEnd} timelineRef={timelineRef} onEmptyClick={setAdding} nowMin={nowMin}>
                {layout.items.map((it, i) => {
                  const { lane, lanes } = layout.lanes.get(it);
                  const geo = {
                    top: (it.start - dayStart) * PX_PER_MIN,
                    height: Math.max(18, (it.end - it.start) * PX_PER_MIN - 2),
                    left: (lane / lanes) * 100,
                    width: 100 / lanes,
                  };
                  if (it.kind === "class") return <ClassMeeting key={`c${it.m.klass.id}`} klass={it.m.klass} {...geo} />;
                  if (it.kind === "ghost") {
                    const a = assignmentsById[activeId];
                    return (
                      <Block
                        key="ghost"
                        preview
                        block={{ id: "ghost", start: toHHMM(it.start), minutes: it.end - it.start }}
                        assignment={a}
                        klass={classesById[a?.class_id]}
                        {...geo}
                      />
                    );
                  }
                  const a = assignmentsById[it.b.assignment_id];
                  return (
                    <Block
                      key={it.b.id}
                      block={it.b}
                      assignment={a}
                      klass={classesById[a?.class_id]}
                      onResize={resize}
                      onRemove={removeBlock}
                      onStatus={setStatus}
                      {...geo}
                    />
                  );
                })}
              </Timeline>
            </div>
            <p className="mt-3 text-center text-xs text-ink/50">
              Click an empty spot to add a block. Drag a block to move it, its bottom edge to resize, or back to the list to remove it.
            </p>
          </section>
        </div>

        <DragOverlay>
          {activeAssignment ? (
            <div className="w-64">
              <DraggableAssignment overlay assignment={activeAssignment} klass={classesById[activeAssignment.class_id]} onStatusChange={() => {}} />
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>
    </div>
  );
}
