import { useEffect, useMemo, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Flame } from "lucide-react";
import { format, parseISO, addDays, startOfWeek, differenceInCalendarWeeks, max as maxDate, min as minDate } from "date-fns";
import { toISODate } from "../lib/dates";
import { typeInfo } from "../lib/constants";
import { weightOf, levelOf, LEVEL_ALPHA } from "../lib/workload";
import { useAppearance } from "../lib/theme";

const GAP = 4;
const DAY_LABELS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const cellColor = (level) => (level ? `rgb(var(--accent) / ${LEVEL_ALPHA[level]})` : "rgb(var(--wash))");

// Semester view of how much is due each day, with a bar per week on top so the
// heavy weeks stand out. Click any day or week to open it in the weekly planner.
export default function WorkloadHeatmap({ assignments, classesById }) {
  const navigate = useNavigate();
  const { prefs } = useAppearance();
  const [hover, setHover] = useState(null); // { x, y, kind, key }
  const wrapRef = useRef(null);
  const [boxWidth, setBoxWidth] = useState(900);
  useEffect(() => {
    const el = wrapRef.current;
    if (!el) return;
    const ro = new ResizeObserver(([entry]) => setBoxWidth(entry.contentRect.width));
    ro.observe(el);
    return () => ro.disconnect();
  }, [assignments.length > 0]);

  const data = useMemo(() => {
    if (assignments.length === 0) return null;
    const dates = assignments.map((a) => parseISO(a.due_date));
    const today = new Date();
    // The span of the semester's due dates, always including this week.
    const first = startOfWeek(minDate([...dates, today]));
    const last = maxDate([...dates, today]);
    const weeks = Math.min(differenceInCalendarWeeks(last, first) + 1, 30);
    const byDay = {};
    for (const a of assignments) (byDay[a.due_date] ||= []).push(a);
    const days = [];
    const weekTotals = [];
    for (let w = 0; w < weeks; w++) {
      let total = 0;
      let open = 0;
      const items = [];
      for (let d = 0; d < 7; d++) {
        const date = addDays(first, w * 7 + d);
        const iso = toISODate(date);
        const list = byDay[iso] || [];
        const load = list.reduce((s, a) => s + weightOf(a), 0);
        total += load;
        open += list.filter((a) => a.status !== "done").length;
        items.push(...list);
        days.push({ w, d, iso, date, list, load });
      }
      weekTotals.push({ w, start: addDays(first, w * 7), total, count: items.length, open, items });
    }
    const maxDay = Math.max(0, ...days.map((x) => x.load));
    const maxWeek = Math.max(0, ...weekTotals.map((x) => x.total));
    // The three busiest weeks still ahead (or this week) get a "heavy" mark.
    const thisWeek = toISODate(startOfWeek(today));
    const heavy = new Set(
      [...weekTotals]
        .filter((x) => toISODate(x.start) >= thisWeek && x.total > 0)
        .sort((a, b) => b.total - a.total)
        .slice(0, 3)
        .filter((x) => x.total >= maxWeek * 0.6)
        .map((x) => x.w)
    );
    const sundayUsed = days.some((x) => x.d === 0 && x.load > 0);
    return { first, weeks, days, weekTotals, maxDay, maxWeek, heavy, sundayUsed, thisWeek };
  }, [assignments]);

  if (!data) return null;

  const rows = prefs.showSunday || data.sundayUsed ? [0, 1, 2, 3, 4, 5, 6] : [1, 2, 3, 4, 5, 6];
  const LABEL_W = 34;
  // Cells stretch sideways to fill the card (at least 14px); narrow screens scroll.
  const CELL = Math.max(14, Math.min(64, Math.floor((boxWidth - LABEL_W) / data.weeks) - GAP));
  const ROW_H = 18;
  const BAR_H = 52;
  const width = LABEL_W + data.weeks * (CELL + GAP);
  const gridTop = BAR_H + 22;
  const height = gridTop + rows.length * (ROW_H + GAP);
  const xOf = (w) => LABEL_W + w * (CELL + GAP);

  const weekLabel = (start) => format(addDays(start, rows[0]), "MMM d");
  const openWeek = (date) => navigate(`/week?d=${toISODate(date)}`);
  const show = (e, kind, key) => {
    const box = wrapRef.current.getBoundingClientRect();
    const r = e.currentTarget.getBoundingClientRect();
    setHover({ kind, key, x: r.left - box.left + r.width / 2, y: r.top - box.top });
  };

  const tipDay = hover?.kind === "day" ? data.days.find((x) => x.iso === hover.key) : null;
  const tipWeek = hover?.kind === "week" ? data.weekTotals[hover.key] : null;
  const months = [];
  data.weekTotals.forEach((wk, i) => {
    const label = format(wk.start, "MMM");
    if (!months.length || months[months.length - 1].label !== label) months.push({ label, w: i });
  });

  // No room for two labels a week apart: the month that's nearly over gives way.
  if (months.length > 1 && (months[1].w - months[0].w) * (CELL + GAP) < 28) months.shift();

  return (
    <section className="card p-5 sm:p-6">
      <div className="mb-4 flex flex-wrap items-end justify-between gap-3">
        <div>
          <h2 className="font-display text-2xl text-ink">Semester workload</h2>
          <p className="text-sm text-quiet">
            What's due each day, weighted so exams and projects count more. Click a week to plan it.
          </p>
        </div>
        <div className="flex items-center gap-1.5 text-xs font-semibold text-quiet" aria-hidden="true">
          Lighter
          {LEVEL_ALPHA.map((_, l) => (
            <span key={l} className="h-3 w-3 rounded-[4px]" style={{ backgroundColor: cellColor(l) }} />
          ))}
          Heavier
        </div>
      </div>

      <div ref={wrapRef} className="relative" onMouseLeave={() => setHover(null)}>
        <div className="overflow-x-auto pb-1" onScroll={() => setHover(null)}>
        <div className="relative" style={{ width }}>
        <svg width={width} height={height} aria-hidden="true" className="block">
          {/* Week totals */}
          {data.weekTotals.map((wk) => {
            const h = wk.total ? Math.max(3, (wk.total / data.maxWeek) * (BAR_H - 10)) : 0;
            const current = toISODate(wk.start) === data.thisWeek;
            return (
              <g key={wk.w}>
                {h > 0 && (
                  <rect
                    x={xOf(wk.w) + Math.max(1, (CELL - Math.min(CELL, 22)) / 2)}
                    y={BAR_H - h}
                    width={Math.min(CELL - 2, 22)}
                    height={h}
                    rx={3}
                    fill={data.heavy.has(wk.w) ? "rgb(var(--bloom))" : "rgb(var(--accent) / 0.55)"}
                  />
                )}
                {current && <rect x={xOf(wk.w)} y={BAR_H + 3} width={CELL} height={2} rx={1} fill="rgb(var(--ink) / 0.6)" />}
              </g>
            );
          })}
          {/* Month labels */}
          {months.map((m) => (
            <text key={m.w} x={xOf(m.w)} y={BAR_H + 17} className="fill-quiet text-[11px] font-semibold">
              {m.label}
            </text>
          ))}
          {/* Day labels */}
          {rows.map((d, r) =>
            d % 2 === 1 || rows.length === 6 ? (
              <text key={d} x={0} y={gridTop + r * (ROW_H + GAP) + ROW_H - 5} className="fill-quiet text-[11px] font-semibold">
                {DAY_LABELS[d]}
              </text>
            ) : null
          )}
          {/* Days */}
          {data.days
            .filter((x) => rows.includes(x.d))
            .map((x) => {
              const level = levelOf(x.load, data.maxDay);
              const hovered = hover?.kind === "day" && hover.key === x.iso;
              return (
                <rect
                  key={x.iso}
                  x={xOf(x.w)}
                  y={gridTop + rows.indexOf(x.d) * (ROW_H + GAP)}
                  width={CELL}
                  height={ROW_H}
                  rx={4}
                  fill={cellColor(level)}
                  stroke={hovered ? "rgb(var(--ink))" : x.iso === toISODate(new Date()) ? "rgb(var(--ink) / 0.55)" : "none"}
                  strokeWidth={1.5}
                  className="cursor-pointer"
                  onMouseEnter={(e) => show(e, "day", x.iso)}
                  onClick={() => openWeek(x.date)}
                >
                  <title>{`${format(x.date, "EEE, MMM d")}: ${x.list.length} due`}</title>
                </rect>
              );
            })}
        </svg>
        {/* Each week's bar, as a real button. */}
        {data.weekTotals.map((wk) => (
          <button
            key={wk.w}
            type="button"
            aria-label={`Week of ${weekLabel(wk.start)}: ${wk.count} due, ${wk.open} still to do${data.heavy.has(wk.w) ? ", one of your heaviest weeks" : ""}`}
            onMouseEnter={(e) => show(e, "week", wk.w)}
            onFocus={(e) => show(e, "week", wk.w)}
            onBlur={() => setHover(null)}
            onClick={() => openWeek(wk.start)}
            className="absolute top-0 rounded-md outline-none focus-visible:ring-2 focus-visible:ring-accent"
            style={{ left: xOf(wk.w) - 1, width: CELL + 2, height: BAR_H }}
          />
        ))}
        </div>
        </div>

        {(tipDay || tipWeek) && (
          <div
            className="pointer-events-none absolute z-10 w-60 -translate-x-1/2 -translate-y-full rounded-xl border border-line bg-surface p-3 text-left shadow-lift"
            style={{ left: Math.min(Math.max(hover.x, 120), boxWidth - 120), top: hover.y - 8 }}
          >
            {tipDay ? (
              <>
                <p className="text-xs font-semibold text-ink">{format(tipDay.date, "EEEE, MMM d")}</p>
                <TipList items={tipDay.list} classesById={classesById} empty="Nothing due" />
              </>
            ) : (
              <>
                <p className="flex items-center gap-1.5 text-xs font-semibold text-ink">
                  {data.heavy.has(tipWeek.w) && <Flame size={12} className="text-bloom" />}
                  Week of {weekLabel(tipWeek.start)}
                </p>
                <p className="mt-0.5 text-xs text-quiet">
                  {tipWeek.count} due, {tipWeek.open} still to do{data.heavy.has(tipWeek.w) ? ". One of your heaviest weeks." : ""}
                </p>
                <TipList items={tipWeek.items} classesById={classesById} />
              </>
            )}
          </div>
        )}
      </div>

      {data.heavy.size > 0 && (
        <p className="mt-3 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-quiet">
          <span className="inline-flex items-center gap-1.5 font-semibold">
            <span className="h-2.5 w-2.5 rounded-sm bg-bloom" /> Heavy weeks ahead:
          </span>
          {[...data.heavy]
            .sort((a, b) => a - b)
            .map((w) => (
              <button
                key={w}
                onClick={() => openWeek(data.weekTotals[w].start)}
                className="rounded-full border border-line px-2.5 py-0.5 font-semibold text-ink/75 transition hover:border-ink/30 hover:text-ink"
              >
                {weekLabel(data.weekTotals[w].start)}
              </button>
            ))}
        </p>
      )}
    </section>
  );
}

function TipList({ items, classesById, empty }) {
  if (!items.length) return empty ? <p className="mt-1 text-xs text-quiet">{empty}</p> : null;
  const shown = [...items].sort((a, b) => weightOf(b) - weightOf(a)).slice(0, 5);
  return (
    <ul className="mt-2 space-y-1">
      {shown.map((a) => (
        <li key={a.id} className="flex items-center gap-2 text-xs">
          <span className="h-2 w-2 flex-shrink-0 rounded-full" style={{ backgroundColor: classesById[a.class_id]?.color }} />
          <span className={`min-w-0 flex-1 truncate text-ink/80 ${a.status === "done" ? "line-through opacity-60" : ""}`}>{a.title}</span>
          <span className="flex-shrink-0 text-[11px] font-semibold uppercase text-quiet">{typeInfo(a.type).label}</span>
        </li>
      ))}
      {items.length > shown.length && <li className="text-xs text-quiet">and {items.length - shown.length} more</li>}
    </ul>
  );
}
