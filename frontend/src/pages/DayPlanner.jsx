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
import MeetingRecordingLink, { useDayRecordings } from "../components/MeetingRecordingLink";
import { inTermOn, lectureUrl, useTerms } from "../lib/terms";
import { Link as RouterLink } from "react-router-dom";
import { DAY_CODES, formatClock, formatDuration, formatRange, layoutLanes, snap, toHHMM, toMinutes } from "../lib/blocks";
import PageHeader from "../components/PageHeader";
import PersonPicker from "../components/PersonPicker";
import SharedDay from "../components/SharedDay";
import DayEvents, { TimelineEvent } from "../components/DayEvents";
import { DayTodos } from "../components/Todos";
import { useMyEvents, useWho } from "../lib/useSchedule";
import { useBackdrop } from "../lib/backdrop";

const PX_PER_MIN = 56 / 60; // one hour = 56px
const STEP = 15;
const effectiveDate = (a) => a.scheduled_date || a.preferred_date || a.due_date;
const defaultLength = (a) => Math.max(STEP, snap(a?.estimated_minutes || 60));

/* ---------- Timeline pieces ---------- */

function Block({ block, assignment, klass, top, height, left, width, onResize, onRemove, onStatus, preview }) {
  const quickView = useQuickView();
  // The block itself stays put while dragging; a preview shows where it will land.
  const { attributes, listeners, setNodeRef, isDragging } = useDraggable({ id: `block:${block.id}`, disabled: preview });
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
      className={`group absolute touch-none select-none overflow-hidden rounded-xl border text-left transition-[box-shadow,opacity] ${
        preview ? "pointer-events-none z-30 shadow-lift" : isDragging ? "z-10 opacity-35" : "z-10 cursor-grab hover:z-20 hover:shadow-card active:cursor-grabbing"
      }`}
      style={{
        top,
        height,
        left: `calc(${left}% + 2px)`,
        width: `calc(${width}% - 4px)`,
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

function ClassMeeting({ klass, date, top, height, left, width, recordingId }) {
  return (
    <div
      className="pointer-events-none absolute z-0 select-none overflow-hidden rounded-xl border border-dashed px-2.5 py-1"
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
      <MeetingRecordingLink recordingId={recordingId} size={12} />
      {/* The whole block opens this lecture. */}
      <RouterLink
        to={recordingId ? `/recordings/${recordingId}` : lectureUrl(klass.id, date)}
        onPointerDown={(e) => e.stopPropagation()}
        className="pointer-events-auto absolute inset-0 rounded-xl transition hover:bg-ink/5"
        aria-label={`Open ${klass.name} lecture`}
        title="Open this lecture"
      />
      <p className="truncate pr-6 text-[12px] font-semibold text-ink/75">{klass.name}</p>
      {height > 36 && (
        <p className="flex items-center gap-1 truncate text-[11px] text-ink/55">
          <MapPin size={10} /> Class{klass.location || klass.room ? ` · ${[klass.location, klass.room].filter(Boolean).join(" ")}` : ""}
        </p>
      )}
    </div>
  );
}

function Timeline({ children, dayStart, dayEnd, timelineRef, onSlotClick, nowMin, dragging }) {
  const { setNodeRef } = useDroppable({ id: "timeline" });
  const [hoverSlot, setHoverSlot] = useState(null);
  const hours = [];
  for (let h = dayStart / 60; h < dayEnd / 60; h++) hours.push(h);
  const setRefs = (el) => {
    setNodeRef(el);
    timelineRef.current = el;
  };
  // Empty space is marked in half-hour slots; hovering one shows "+ 2:30 PM".
  const slotAt = (e) => {
    const y = e.clientY - e.currentTarget.getBoundingClientRect().top;
    return Math.max(dayStart, Math.min(dayEnd - 30, Math.floor((dayStart + y / PX_PER_MIN) / 30) * 30));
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
        onMouseMove={(e) => setHoverSlot(e.target === e.currentTarget && !dragging ? slotAt(e) : null)}
        onMouseLeave={() => setHoverSlot(null)}
        onClick={(e) => {
          if (e.target !== e.currentTarget) return;
          setHoverSlot(null);
          onSlotClick(slotAt(e));
        }}
        className="relative flex-1 select-none rounded-xl border border-line bg-surface/60"
        style={{
          height: (dayEnd - dayStart) * PX_PER_MIN,
          backgroundImage: `linear-gradient(rgb(var(--line) / 0.8) 1px, transparent 1px), linear-gradient(rgb(var(--line) / 0.35) 1px, transparent 1px)`,
          backgroundSize: `100% ${60 * PX_PER_MIN}px, 100% ${30 * PX_PER_MIN}px`,
        }}
      >
        {hoverSlot != null && (
          <div
            className="pointer-events-none absolute inset-x-1 flex items-center rounded-lg bg-accent/10 px-3 text-xs font-semibold text-accent"
            style={{ top: (hoverSlot - dayStart) * PX_PER_MIN + 1, height: 30 * PX_PER_MIN - 2 }}
          >
            <Plus size={13} className="mr-1" /> {formatClock(hoverSlot)}
          </div>
        )}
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

function AddBlockForm({ start, top, onAdd, onCancel }) {
  const [title, setTitle] = useState("");
  const [time, setTime] = useState(toHHMM(start));
  const [length, setLength] = useState(60);
  const ref = useRef(null);
  useEffect(() => {
    ref.current?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  }, []);
  return (
    <form
      ref={ref}
      onClick={(e) => e.stopPropagation()}
      onKeyDown={(e) => e.key === "Escape" && onCancel()}
      onSubmit={(e) => {
        e.preventDefault();
        if (title.trim()) onAdd({ title: title.trim(), start: time, minutes: Number(length) });
      }}
      className="absolute left-2 right-2 z-40 space-y-3 rounded-2xl border border-line bg-surface p-4 shadow-lift sm:right-auto sm:w-[22rem]"
      style={{ top }}
    >
      <input className="input" autoFocus value={title} onChange={(e) => setTitle(e.target.value)} placeholder="What's this time for? Study group, gym…" />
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
          Add block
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
  const [ghost, setGhost] = useState(null); // { start, minutes } where the dragged item will land
  const grab = useRef(null); // { y, offset }: pointer y when the drag began, minutes from the block's top
  const [adding, setAdding] = useState(null); // start minute for the add form
  const [now, setNow] = useState(new Date());
  const timelineRef = useRef(null);
  const iso = toISODate(day);
  const recordingsByClass = useDayRecordings(iso);
  const events = useMyEvents(iso)[iso] || [];
  const person = useWho();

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

  const terms = useTerms();
  const meetings = useMemo(
    () =>
      classes
        .filter((c) => c.start_time && c.end_time && (c.meeting_days || "").split(",").includes(DAY_CODES[day.getDay()]))
        // Not before the term starts, after it ends, or on a day off (when its dates are set).
        .filter((c) => inTermOn(c, terms, toISODate(day)))
        .map((c) => ({ klass: c, start: toMinutes(c.start_time), end: toMinutes(c.end_time) }))
        .filter((m) => m.end > m.start),
    [classes, day, terms]
  );

  const timedEvents = events.filter((e) => !e.all_day).map((e) => ({ e, start: toMinutes(e.start), end: toMinutes(e.end) }));

  // The visible hours: 7 AM to 11 PM, widened to fit anything outside that.
  // The day's own classes color the background: the ones that meet or have something due.
  useBackdrop(classes.filter((c) => meetings.some((m) => m.klass.id === c.id)
    || assignments.some((a) => a.class_id === c.id && a.due_date === iso)));
  const times = [...visibleBlocks.map((b) => [toMinutes(b.start), toMinutes(b.start) + b.minutes]), ...[...meetings, ...timedEvents].map((m) => [m.start, m.end])];
  const dayStart = Math.min(7 * 60, ...times.map(([s]) => Math.floor(s / 60) * 60));
  const dayEnd = Math.min(24 * 60, Math.max(23 * 60, ...times.map(([, e]) => Math.ceil(e / 60) * 60)));
  const today = isToday(day);
  const nowMin = today ? now.getHours() * 60 + now.getMinutes() : null;

  const layout = useMemo(() => {
    const items = [
      ...meetings.map((m) => ({ kind: "class", m, start: m.start, end: m.end })),
      ...timedEvents.map((x) => ({ kind: "event", ...x })),
      ...visibleBlocks.map((b) => ({ kind: "block", b, start: toMinutes(b.start), end: toMinutes(b.start) + b.minutes })),
    ];
    return { items, lanes: layoutLanes(items) };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [meetings, visibleBlocks, events]);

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
  // Everything follows the pointer: a block lands with the spot you grabbed it by
  // under the cursor; a card from the list starts where the cursor is.
  const landing = (pointerY, minutes, offset) => {
    const tl = timelineRef.current?.getBoundingClientRect();
    if (!tl || pointerY < tl.top - 20 || pointerY > tl.bottom + 20) return null;
    const raw = dayStart + (pointerY - tl.top) / PX_PER_MIN - offset;
    return Math.max(dayStart, Math.min(dayEnd - minutes, snap(raw)));
  };
  const overTimeline = (pointerX) => {
    const tl = timelineRef.current?.getBoundingClientRect();
    return tl && pointerX >= tl.left - 40 && pointerX <= tl.right + 20;
  };

  const onDragStart = ({ active, activatorEvent }) => {
    setActiveId(active.id);
    setAdding(null);
    const id = String(active.id);
    let offset = 0;
    if (id.startsWith("block:")) {
      const block = blocks.find((b) => `block:${b.id}` === id);
      const tl = timelineRef.current.getBoundingClientRect();
      offset = dayStart + (activatorEvent.clientY - tl.top) / PX_PER_MIN - toMinutes(block.start);
    }
    grab.current = { x: activatorEvent.clientX, y: activatorEvent.clientY, offset };
  };

  const target = (active, delta) => {
    const id = String(active.id);
    const block = id.startsWith("block:") ? blocks.find((b) => `block:${b.id}` === id) : null;
    const minutes = block ? block.minutes : defaultLength(assignmentsById[id]);
    const x = grab.current.x + delta.x;
    if (!overTimeline(x)) return { block, minutes, start: null };
    return { block, minutes, start: landing(grab.current.y + delta.y, minutes, grab.current.offset) };
  };

  const onDragMove = ({ active, delta }) => {
    const { minutes, start } = target(active, delta);
    setGhost((g) => (start == null ? null : g && g.start === start && g.minutes === minutes ? g : { start, minutes }));
  };

  const onDragEnd = ({ active, over, delta }) => {
    const { block, minutes, start } = target(active, delta);
    setActiveId(null);
    setGhost(null);
    if (block) {
      if (over?.id === "tray") return removeBlock(block.id);
      if (start != null && toHHMM(start) !== block.start) saveBlock(block.id, { start: toHHMM(start) });
      return;
    }
    if (start != null) addBlock({ assignment_id: String(active.id), start: toHHMM(start), minutes });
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
    <div className="page space-y-6 py-8">
      <PageHeader eyebrow={today ? "Today" : format(day, "EEEE")} title="Daily planner">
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
      </PageHeader>

      <PersonPicker {...person} />
      {person.who !== "me" ? <SharedDay iso={iso} ids={person.ids} /> : <>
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
        autoScroll={{ threshold: { x: 0, y: 0.15 }, acceleration: 6 }}
        onDragStart={onDragStart}
        onDragMove={onDragMove}
        onDragEnd={onDragEnd}
        onDragCancel={() => {
          setActiveId(null);
          setGhost(null);
        }}
      >
        <div className="grid gap-5 lg:grid-cols-[20rem_1fr]">
          <aside className="space-y-5 lg:sticky lg:top-24 lg:max-h-[calc(100vh-7rem)] lg:self-start lg:overflow-y-auto lg:pb-2">
            <div className="card p-4">
              <h2 className="font-display text-xl text-ink">For this day</h2>
              <p className="mb-3 text-xs text-ink/60">From your weekly planner. Drag onto the timeline to set the time.</p>
              <Tray>
                {forToday.length ? forToday.map(trayCard) : <p className="rounded-xl border border-dashed border-line py-6 text-center text-xs text-ink/50">Nothing here yet</p>}
              </Tray>
            </div>
            <section className="card p-4">
              <h2 className="mb-2 font-display text-xl text-ink">To-do</h2>
              <DayTodos key={iso} iso={iso} />
            </section>
            {dueSoon.length > 0 && (
              <div className="card p-4">
                <h2 className="font-display text-xl text-ink">Due soon</h2>
                <p className="mb-3 text-xs text-ink/60">Due in the next three days and planned for another day.</p>
                <div className="space-y-2">{dueSoon.slice(0, 8).map(trayCard)}</div>
              </div>
            )}
            <button className="btn-ghost w-full" onClick={() => setAdding(today ? Math.min(dayEnd - 60, snap(nowMin + 15)) : 9 * 60)}>
              <Plus size={16} /> Add a block
            </button>
          </aside>

          <section className="card p-3 sm:p-4">
            <DayEvents events={events.filter((e) => e.all_day)} className="mb-3 pl-14" />
            <div className="pr-1 pt-2">
              <Timeline dayStart={dayStart} dayEnd={dayEnd} timelineRef={timelineRef} onSlotClick={setAdding} nowMin={nowMin} dragging={!!activeId}>
                {layout.items.map((it, i) => {
                  const { lane, lanes } = layout.lanes.get(it);
                  const geo = {
                    top: (it.start - dayStart) * PX_PER_MIN,
                    height: Math.max(18, (it.end - it.start) * PX_PER_MIN - 2),
                    left: (lane / lanes) * 100,
                    width: 100 / lanes,
                  };
                  if (it.kind === "class") return <ClassMeeting key={`c${it.m.klass.id}`} klass={it.m.klass} date={iso} recordingId={recordingsByClass[it.m.klass.id]} {...geo} />;
                  if (it.kind === "event") return <TimelineEvent key={it.e.key} event={it.e} geo={geo} />;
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
                {ghost && (() => {
                  const id = String(activeId);
                  const moving = id.startsWith("block:") ? blocks.find((b) => `block:${b.id}` === id) : null;
                  const a = assignmentsById[moving ? moving.assignment_id : id];
                  return (
                    <Block
                      preview
                      block={{ id: "ghost", title: moving?.title, start: toHHMM(ghost.start), minutes: ghost.minutes }}
                      assignment={a}
                      klass={classesById[a?.class_id]}
                      top={(ghost.start - dayStart) * PX_PER_MIN}
                      height={Math.max(18, ghost.minutes * PX_PER_MIN - 2)}
                      left={0}
                      width={100}
                    />
                  );
                })()}
                {adding != null && (
                  <AddBlockForm
                    key={adding}
                    start={adding}
                    top={(Math.min(adding, dayEnd - 150) - dayStart) * PX_PER_MIN}
                    onCancel={() => setAdding(null)}
                    onAdd={(p) => {
                      addBlock(p);
                      setAdding(null);
                    }}
                  />
                )}
              </Timeline>
            </div>
            <p className="mt-3 text-center text-xs text-ink/50">
              Click an open time to add a block. Drag a block to move it, its bottom edge to change its length, or onto the list to take it off.
            </p>
          </section>
        </div>

        <DragOverlay dropAnimation={null}>
          {activeAssignment && !ghost ? (
            <div className="w-56 opacity-90">
              <DraggableAssignment overlay assignment={activeAssignment} klass={classesById[activeAssignment.class_id]} onStatusChange={() => {}} />
            </div>
          ) : null}
        </DragOverlay>
      </DndContext>
      </>}
    </div>
  );
}
