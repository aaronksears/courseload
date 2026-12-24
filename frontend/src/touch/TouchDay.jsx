import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { DndContext, MouseSensor, TouchSensor, useDraggable, useSensor, useSensors } from "@dnd-kit/core";
import { ChevronLeft, ChevronRight, Plus, MapPin, Clock, CalendarPlus } from "lucide-react";
import { addDays, format, isToday, parseISO } from "date-fns";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import MeetingRecordingLink, { useDayRecordings } from "../components/MeetingRecordingLink";
import { inTermOn, lectureUrl, useTerms } from "../lib/terms";
import { Link as RouterLink } from "react-router-dom";
import { toISODate } from "../lib/dates";
import PersonPicker from "../components/PersonPicker";
import SharedDay from "../components/SharedDay";
import DayEvents, { TimelineEvent } from "../components/DayEvents";
import { DayTodos } from "../components/Todos";
import { useMyEvents, useWho } from "../lib/useSchedule";
import { typeInfo } from "../lib/constants";
import { useShortcut } from "../lib/shortcuts";
import { useQuickView } from "../components/QuickView";
import { DAY_CODES, formatClock, formatDuration, formatRange, layoutLanes, snap, toHHMM, toMinutes } from "../lib/blocks";
import { plannedDate } from "./MoveSheet";

const clearSelection = () => window.getSelection?.()?.removeAllRanges();
import BlockSheet from "./BlockSheet";
import { TouchRow, RoundButton, Segmented, useWide } from "./ui";
import { useBackdrop } from "../lib/backdrop";

// Daily planner for touch screens. Bigger hours than the desktop timeline.
// Tap an open time to add a block, tap a block to change its time, length or
// status, or press and hold a block to drag it. Assignments get time from the
// "To plan" list with the clock button instead of being dragged across.
const PX_PER_MIN = 72 / 60; // one hour = 72px
const defaultLength = (a) => Math.max(15, snap(a?.estimated_minutes || 60));

function TimelineBlock({ block, assignment, klass, geo, onTap }) {
  const { attributes, listeners, setNodeRef, isDragging, transform } = useDraggable({ id: block.id });
  const color = klass?.color || "rgb(var(--accent))";
  const done = assignment ? assignment.status === "done" : block.done;
  const short = geo.height < 46;
  const t = typeInfo(assignment?.type);
  return (
    <button
      ref={setNodeRef}
      type="button"
      {...attributes}
      {...listeners}
      onClick={() => onTap(block)}
      className={`touch-drag absolute overflow-hidden rounded-xl border text-left transition-[box-shadow,opacity] ${isDragging ? "z-30 opacity-40 shadow-lift" : "z-10 active:brightness-95"}`}
      style={{
        top: geo.top,
        height: geo.height,
        left: `calc(${geo.left}% + 3px)`,
        width: `calc(${geo.width}% - 6px)`,
        transform: transform ? `translateY(${transform.y}px)` : undefined,
        backgroundColor: `color-mix(in srgb, ${color} 16%, rgb(var(--surface)))`,
        borderColor: `color-mix(in srgb, ${color} 45%, transparent)`,
        borderLeft: `5px solid ${color}`,
      }}
    >
      <div className={`flex h-full flex-col px-3 ${short ? "justify-center" : "py-2"}`}>
        <p className={`truncate text-sm font-semibold leading-tight text-ink ${done ? "line-through opacity-55" : ""}`}>{assignment ? assignment.title : block.title}</p>
        {!short && (
          <p className="mt-0.5 truncate text-xs text-ink/65">
            {formatRange(toMinutes(block.start), block.minutes)}
            {assignment && ` · ${t.label}`}
          </p>
        )}
      </div>
    </button>
  );
}

function Meeting({ klass, date, geo, recordingId }) {
  return (
    <div
      className="pointer-events-none absolute z-0 overflow-hidden rounded-xl border border-dashed px-3 py-1.5"
      style={{
        top: geo.top,
        height: geo.height,
        left: `calc(${geo.left}% + 3px)`,
        width: `calc(${geo.width}% - 6px)`,
        borderColor: `color-mix(in srgb, ${klass.color} 55%, transparent)`,
        background: `repeating-linear-gradient(135deg, color-mix(in srgb, ${klass.color} 10%, transparent) 0 6px, transparent 6px 12px)`,
      }}
    >
      <MeetingRecordingLink recordingId={recordingId} />
      {/* The whole block opens this lecture. */}
      <RouterLink
        to={recordingId ? `/recordings/${recordingId}` : lectureUrl(klass.id, date)}
        onPointerDown={(e) => e.stopPropagation()}
        className="pointer-events-auto absolute inset-0 rounded-xl transition hover:bg-ink/5"
        aria-label={`Open ${klass.name} lecture`}
        title="Open this lecture"
      />
      <p className="truncate pr-7 text-[13px] font-semibold text-ink/75">{klass.name}</p>
      {geo.height > 44 && (
        <p className="flex items-center gap-1 truncate text-xs text-ink/55">
          <MapPin size={11} /> Class{klass.location || klass.room ? ` · ${[klass.location, klass.room].filter(Boolean).join(" ")}` : ""}
        </p>
      )}
    </div>
  );
}

export default function TouchDay() {
  const { classes, assignments, updateAssignment } = useData();
  const quickView = useQuickView();
  const wide = useWide();
  const [params, setParams] = useSearchParams();
  const [day, setDay] = useState(() => (params.get("d") ? parseISO(params.get("d")) : new Date()));
  const [blocks, setBlocks] = useState([]);
  const [error, setError] = useState("");
  const [tab, setTab] = useState("timeline"); // phone only: timeline | list
  const [sheet, setSheet] = useState(null); // BlockSheet target
  const [now, setNow] = useState(new Date());
  const timelineRef = useRef(null);
  const nowRef = useRef(null);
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
    setError("");
    api
      .get("/blocks", { params: { start: iso } })
      .then((res) => live && setBlocks(res.data))
      .catch(() => live && setError("Couldn't load this day's blocks."));
    return () => {
      live = false;
    };
  }, [iso]);

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);
  const assignmentsById = useMemo(() => Object.fromEntries(assignments.map((a) => [a.id, a])), [assignments]);
  const visibleBlocks = blocks.filter((b) => !b.assignment_id || assignmentsById[b.assignment_id]);

  const forToday = useMemo(
    () =>
      assignments
        .filter((a) => plannedDate(a) === iso)
        .sort((a, b) => (a.status === "done") - (b.status === "done") || (a.due_time || "99").localeCompare(b.due_time || "99")),
    [assignments, iso]
  );
  const dueSoon = useMemo(() => {
    const until = toISODate(addDays(day, 3));
    return assignments
      .filter((a) => a.status !== "done" && plannedDate(a) !== iso && a.due_date >= iso && a.due_date <= until)
      .sort((a, b) => a.due_date.localeCompare(b.due_date))
      .slice(0, 8);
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

  // Bring the current time into view when opening today on the timeline.
  useEffect(() => {
    if (today && person.who === "me" && (tab === "timeline" || wide)) setTimeout(() => nowRef.current?.scrollIntoView({ block: "center" }), 150);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [iso, tab]);

  /* ----- Changes ----- */

  const saveBlock = useCallback(async (id, patch) => {
    setBlocks((prev) => prev.map((b) => (b.id === id ? { ...b, ...patch } : b)));
    try {
      const res = await api.put(`/blocks/${id}`, patch);
      setBlocks((prev) => prev.map((b) => (b.id === id ? res.data : b)));
    } catch {
      setError("That change didn't save. Check your connection.");
    }
  }, []);

  const addBlock = async (payload) => {
    try {
      const res = await api.post("/blocks", { date: iso, ...payload });
      setBlocks((prev) => [...prev, res.data]);
    } catch {
      setError("Couldn't add that block. Check your connection.");
    }
  };

  const removeBlock = async (id) => {
    setBlocks((prev) => prev.filter((b) => b.id !== id));
    await api.delete(`/blocks/${id}`).catch(() => {});
  };

  const setStatus = (block, assignment, status) => {
    if (assignment) updateAssignment(assignment.id, { status });
    else saveBlock(block.id, { done: status === "done" });
  };

  // First open spot at or after `from` that fits `minutes`, in 15 minute steps.
  const freeSlot = (minutes) => {
    let s = today ? Math.max(dayStart, snap(nowMin + 7)) : 9 * 60;
    const taken = visibleBlocks.map((b) => [toMinutes(b.start), toMinutes(b.start) + b.minutes]).concat([...meetings, ...timedEvents.filter((x) => x.e.busy)].map((m) => [m.start, m.end]));
    for (let guard = 0; guard < 96; guard++) {
      const clash = taken.find(([a, b]) => s < b && s + minutes > a);
      if (!clash) break;
      s = Math.ceil(clash[1] / 15) * 15;
    }
    return Math.min(s, 24 * 60 - minutes);
  };

  const openSlot = (e) => {
    if (e.target !== e.currentTarget) return;
    const y = e.clientY - e.currentTarget.getBoundingClientRect().top;
    const start = Math.max(dayStart, Math.min(dayEnd - 30, Math.floor((dayStart + y / PX_PER_MIN) / 30) * 30));
    setSheet({ kind: "new", start, minutes: 60 });
  };

  const scheduleFor = (a) => {
    const minutes = defaultLength(a);
    setSheet({ kind: "schedule", assignment: a, start: freeSlot(minutes), minutes });
  };

  const onSheetSave = (patch) => {
    const t = sheet;
    setSheet(null);
    if (t.kind === "edit") saveBlock(t.block.id, { start: patch.start, minutes: patch.minutes });
    else if (t.kind === "schedule") addBlock({ assignment_id: t.assignment.id, start: patch.start, minutes: patch.minutes });
    else addBlock(patch);
  };

  /* ----- Drag a block to move it (hold first) ----- */
  const sensors = useSensors(
    useSensor(TouchSensor, { activationConstraint: { delay: 300, tolerance: 8 } }),
    useSensor(MouseSensor, { activationConstraint: { distance: 4 } })
  );
  const onDragEnd = ({ active, delta }) => {
    clearSelection();
    const b = blocks.find((x) => x.id === active.id);
    if (!b) return;
    const start = Math.max(dayStart, Math.min(dayEnd - b.minutes, snap(toMinutes(b.start) + delta.y / PX_PER_MIN)));
    if (toHHMM(start) !== b.start) saveBlock(b.id, { start: toHHMM(start) });
  };

  const totalPlanned = visibleBlocks.reduce((s, b) => s + b.minutes, 0);
  const withTime = forToday.filter((a) => plannedMinutes(a.id) > 0).length;

  const listRow = (a) => {
    const planned = plannedMinutes(a.id);
    return (
      <TouchRow
        key={a.id}
        assignment={a}
        klass={classesById[a.class_id]}
        onStatus={(id, s) => updateAssignment(id, { status: s })}
        showDate={plannedDate(a) !== iso}
        sub={
          planned > 0 && (
            <p className="mt-1 flex items-center gap-1 text-xs font-semibold text-accent">
              <Clock size={11} /> {formatDuration(planned)} on the timeline
            </p>
          )
        }
        action={
          <RoundButton label={`Set aside time for ${a.title}`} onClick={() => scheduleFor(a)} className="text-accent">
            <CalendarPlus size={19} />
          </RoundButton>
        }
      />
    );
  };

  const hours = [];
  for (let h = dayStart / 60; h < dayEnd / 60; h++) hours.push(h);

  const listPanel = (
    <div className="space-y-6">
      <section>
        <h2 className="font-display text-xl text-ink">For this day</h2>
        <p className="mb-3 text-xs text-ink/60">From your weekly planner. Tap the calendar button to give one a time.</p>
        <div className="space-y-2">
          {forToday.length ? forToday.map(listRow) : <p className="rounded-2xl border border-dashed border-line py-8 text-center text-sm text-ink/50">Nothing planned for this day</p>}
        </div>
      </section>
      {dueSoon.length > 0 && (
        <section>
          <h2 className="font-display text-xl text-ink">Due soon</h2>
          <p className="mb-3 text-xs text-ink/60">Due in the next three days and planned for another day.</p>
          <div className="space-y-2">{dueSoon.map(listRow)}</div>
        </section>
      )}
    </div>
  );

  const timelinePanel = (
    <section className="card p-3">
      <DndContext sensors={sensors} autoScroll={{ threshold: { x: 0, y: 0.12 } }} onDragStart={clearSelection} onDragEnd={onDragEnd}>
        <DayEvents events={events.filter((e) => e.all_day)} className="mb-3" />
        <div className="flex pt-2">
          <div className="w-14 flex-shrink-0 select-none">
            {hours.map((h) => (
              <div key={h} className="relative" style={{ height: 60 * PX_PER_MIN }}>
                <span className="absolute -top-2 right-2 text-xs font-semibold tabular-nums text-ink/50">{formatClock(h * 60)}</span>
              </div>
            ))}
          </div>
          <div
            ref={timelineRef}
            onClick={openSlot}
            className="relative flex-1 select-none rounded-xl border border-line bg-surface/60"
            style={{
              height: (dayEnd - dayStart) * PX_PER_MIN,
              backgroundImage: `linear-gradient(rgb(var(--line) / 0.8) 1px, transparent 1px), linear-gradient(rgb(var(--line) / 0.35) 1px, transparent 1px)`,
              backgroundSize: `100% ${60 * PX_PER_MIN}px, 100% ${30 * PX_PER_MIN}px`,
            }}
          >
            {layout.items.map((it) => {
              const { lane, lanes } = layout.lanes.get(it);
              const geo = {
                top: (it.start - dayStart) * PX_PER_MIN,
                height: Math.max(26, (it.end - it.start) * PX_PER_MIN - 2),
                left: (lane / lanes) * 100,
                width: 100 / lanes,
              };
              if (it.kind === "class") return <Meeting key={`c${it.m.klass.id}`} klass={it.m.klass} date={iso} geo={geo} recordingId={recordingsByClass[it.m.klass.id]} />;
              if (it.kind === "event") return <TimelineEvent key={it.e.key} event={it.e} geo={geo} />;
              const a = assignmentsById[it.b.assignment_id];
              return (
                <TimelineBlock
                  key={it.b.id}
                  block={it.b}
                  assignment={a}
                  klass={classesById[a?.class_id]}
                  geo={geo}
                  onTap={(b) => setSheet({ kind: "edit", block: b, assignment: a, start: toMinutes(b.start), minutes: b.minutes })}
                />
              );
            })}
            {nowMin != null && nowMin >= dayStart && nowMin <= dayEnd && (
              <div ref={nowRef} className="pointer-events-none absolute inset-x-0 z-20 flex items-center" style={{ top: (nowMin - dayStart) * PX_PER_MIN }}>
                <span className="-ml-1 h-3 w-3 rounded-full bg-bloom" />
                <span className="h-0.5 flex-1 bg-bloom" />
              </div>
            )}
          </div>
        </div>
      </DndContext>
      <p className="mt-3 px-2 text-center text-xs text-ink/50">Tap an open time to add a block. Tap a block to change it, or hold and drag to move it.</p>
    </section>
  );

  return (
    <div className="mx-auto max-w-6xl space-y-5 px-4 pt-6 md:px-6">
      <div className="flex items-end justify-between gap-3">
        <div className="min-w-0">
          <p className="eyebrow">{today ? "Today" : format(day, "EEEE")}</p>
          <h1 className="font-display text-[2rem] leading-tight text-ink md:text-4xl">{format(day, "MMM d")}</h1>
        </div>
        <div className="flex flex-shrink-0 items-center rounded-full border border-line bg-surface shadow-card">
          <RoundButton label="Previous day" onClick={() => setDay((d) => addDays(d, -1))}>
            <ChevronLeft size={20} />
          </RoundButton>
          <button type="button" onClick={() => setDay(new Date())} className="h-11 px-1 text-sm font-semibold text-accent">
            Today
          </button>
          <RoundButton label="Next day" onClick={() => setDay((d) => addDays(d, 1))}>
            <ChevronRight size={20} />
          </RoundButton>
        </div>
      </div>

      <PersonPicker {...person} />
      {person.who !== "me" ? <SharedDay iso={iso} ids={person.ids} /> : <>
      <div className="card flex items-center gap-5 px-5 py-4">
        <div className="flex-shrink-0">
          <p className="whitespace-nowrap font-display text-4xl leading-none tabular-nums text-ink">{formatDuration(totalPlanned) || "0m"}</p>
          <p className="mt-1 text-xs font-semibold text-ink/55">planned</p>
        </div>
        <div className="min-w-0 flex-1">
          <div className="h-2 overflow-hidden rounded-full bg-wash">
            <div className="h-full rounded-full bg-accent transition-all duration-500" style={{ width: `${forToday.length ? (100 * withTime) / forToday.length : 0}%` }} />
          </div>
          <p className="mt-1.5 text-xs font-semibold tabular-nums text-ink/60">
            {forToday.length === 0 ? "Nothing planned for this day" : `${withTime} of ${forToday.length} have time set aside`}
          </p>
        </div>
      </div>

      {error && <p className="alert-error">{error}</p>}

      <section className="card p-4">
        <h2 className="mb-2 font-display text-xl text-ink">To-do</h2>
        <DayTodos key={iso} iso={iso} />
      </section>

      {!wide && (
      <div className="flex gap-2">
        <Segmented
          className="flex-1"
          value={tab}
          onChange={setTab}
          options={[
            ["timeline", "Timeline"],
            ["list", `To plan${forToday.length ? ` (${forToday.length - withTime})` : ""}`],
          ]}
        />
        <button type="button" onClick={() => setSheet({ kind: "new", start: freeSlot(60), minutes: 60 })} aria-label="Add a block" className="inline-flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-full border border-line bg-surface shadow-card active:bg-wash">
          <Plus size={20} />
        </button>
      </div>

      )}

      {!wide && (tab === "timeline" ? timelinePanel : listPanel)}

      {wide && (
      <div className="grid gap-5 md:grid-cols-[19rem_1fr] lg:grid-cols-[22rem_1fr]">
        <aside className="space-y-4">
          {listPanel}
          <button type="button" className="btn-ghost h-12 w-full" onClick={() => setSheet({ kind: "new", start: freeSlot(60), minutes: 60 })}>
            <Plus size={16} /> Add a block
          </button>
        </aside>
        {timelinePanel}
      </div>
      )}

      </>}

      <BlockSheet
        target={sheet}
        live={sheet?.assignment ? assignmentsById[sheet.assignment.id] : null}
        onClose={() => setSheet(null)}
        onSave={onSheetSave}
        onRemove={(id) => {
          setSheet(null);
          removeBlock(id);
        }}
        onStatus={(block, a, s) => {
          setStatus(block, a, s);
          if (!a) setSheet((t) => t && { ...t, block: { ...t.block, done: s === "done" } });
        }}
        onOpenAssignment={(id) => {
          setSheet(null);
          quickView.open(id);
        }}
      />
    </div>
  );
}
