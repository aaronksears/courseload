import { useEffect, useState } from "react";
import { Check, ListChecks, Paperclip } from "lucide-react";
import { STATUS, typeInfo } from "../lib/constants";
import DueText from "../components/DueText";
import { effectiveProgress } from "../lib/progress";
import CountdownBadge from "../components/CountdownBadge";
import { useQuickView } from "../components/QuickView";

const ORDER = ["not_started", "in_progress", "done"];

// The status ring from the desktop, inside a 44px tap target.
export function TouchStatus({ status, onChange, size = 24, name }) {
  const info = STATUS[status] || STATUS.not_started;
  return (
    <button
      type="button"
      onPointerDown={(e) => e.stopPropagation()}
      onClick={(e) => {
        e.stopPropagation();
        onChange(ORDER[(ORDER.indexOf(status) + 1) % ORDER.length]);
      }}
      data-row-status
      aria-label={`${name ? `${name}, status` : "Status"}: ${info.label}. Tap to change`}
      className="-m-2.5 flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-full active:bg-ink/5"
    >
      <span
        className="relative flex items-center justify-center overflow-hidden rounded-full transition"
        style={{ width: size, height: size, backgroundColor: status === "done" ? info.color : "transparent", border: `2px solid ${info.color}`, color: "white" }}
      >
        {status === "in_progress" && <span className="absolute inset-y-0 left-0 w-1/2" style={{ backgroundColor: info.color }} />}
        {status === "done" && <Check size={size * 0.6} strokeWidth={3} />}
      </span>
    </button>
  );
}

// Three big buttons instead of a ring you tap through.
export function StatusPicker({ status, onChange }) {
  return (
    <div className="grid grid-cols-3 gap-1 rounded-2xl border border-line bg-wash/70 p-1" role="radiogroup" aria-label="Status">
      {ORDER.map((s) => {
        const on = status === s;
        return (
          <button
            key={s}
            type="button"
            role="radio"
            aria-checked={on}
            onClick={() => onChange(s)}
            className={`flex h-11 items-center justify-center gap-1.5 whitespace-nowrap rounded-xl px-1 text-[13px] font-semibold transition sm:text-sm ${on ? "bg-surface text-ink shadow-card" : "text-quiet"}`}
          >
            <span
              className="relative h-3 w-3 flex-shrink-0 overflow-hidden rounded-full"
              style={{ border: `2px solid ${STATUS[s].color}`, backgroundColor: s === "done" ? STATUS[s].color : "transparent" }}
            >
              {s === "in_progress" && <span className="absolute inset-y-0 left-0 w-1/2" style={{ backgroundColor: STATUS[s].color }} />}
            </span>
            {STATUS[s].label}
          </button>
        );
      })}
    </div>
  );
}

// One assignment as a list row: class color on the left, a big status target,
// and an optional action on the right (Move, Add time...). Tapping the row
// opens the details sheet.
export function TouchRow({ assignment: a, klass, onStatus, dateField = "due_date", showDate = true, action, sub }) {
  const quickView = useQuickView();
  const t = typeInfo(a.type);
  const Icon = t.icon;
  const done = a.status === "done";
  const pct = effectiveProgress(a);
  return (
    <div
      data-row
      onClick={(e) => quickView.open(a.id, e.currentTarget)}
      className="row-focus relative flex min-h-[4.25rem] items-center gap-3 overflow-hidden rounded-2xl border border-line bg-surface py-2.5 pl-5 pr-2 transition active:scale-[0.99] active:bg-wash/60"
    >
      <span className="absolute inset-y-0 left-0 w-2.5" style={{ backgroundColor: klass?.color || t.color }} />
      <TouchStatus name={a.title} status={a.status} onChange={(s) => onStatus(a.id, s)} />
      <div className="min-w-0 flex-1">
        <button type="button" data-row-open className={`line-clamp-2 text-left text-[15px] font-semibold leading-snug outline-none ${done ? "text-quiet line-through" : "text-ink"}`}>{a.title}</button>
        <div className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-quiet">
          <span className="inline-flex items-center gap-1" style={{ color: t.text }}>
            <Icon size={12} strokeWidth={2} />
            <span className="font-semibold">{t.label}</span>
          </span>
          {klass && <span className="truncate font-medium text-quiet">{klass.name}</span>}
          <DueText assignment={a} dateField={dateField} showDate={showDate} />
          <CountdownBadge assignment={a} compact />
          {a.subtasks?.length > 0 && (
            <span className="inline-flex items-center gap-0.5 tabular-nums">
              <ListChecks size={12} /> {a.subtasks.filter((s) => s.done).length}/{a.subtasks.length}
            </span>
          )}
          {a.file_count > 0 && (
            <span className="inline-flex items-center gap-0.5">
              <Paperclip size={12} /> {a.file_count}
            </span>
          )}
        </div>
        {sub}
        {pct > 0 && !done && (
          <div className="mt-1.5 h-1 w-full max-w-[10rem] overflow-hidden rounded-full bg-wash">
            <div className="h-full rounded-full" style={{ width: `${pct}%`, backgroundColor: t.color }} />
          </div>
        )}
      </div>
      {action}
    </div>
  );
}

// Round 44px icon button used for row actions and headers.
export function RoundButton({ label, onClick, children, className = "", ...rest }) {
  return (
    <button
      type="button"
      aria-label={label}
      onPointerDown={(e) => e.stopPropagation()}
      onClick={(e) => {
        e.stopPropagation();
        onClick?.(e);
      }}
      className={`inline-flex h-11 w-11 flex-shrink-0 items-center justify-center rounded-full text-quiet transition active:bg-wash ${className}`}
      {...rest}
    >
      {children}
    </button>
  );
}

// Page header used by every touch screen.
export function PageHeader({ eyebrow, title, right }) {
  return (
    <div className="flex items-end justify-between gap-3">
      <div className="min-w-0">
        {eyebrow && <p className="eyebrow over-dots">{eyebrow}</p>}
        <h1 className="over-dots font-display text-[2rem] leading-tight text-ink md:text-4xl">{title}</h1>
      </div>
      {right}
    </div>
  );
}

// Big segmented control (the desktop one is too small to hit reliably).
export function Segmented({ value, onChange, options, className = "" }) {
  return (
    <div className={`grid gap-1 rounded-full border border-line bg-wash/70 p-1 ${className}`} style={{ gridTemplateColumns: `repeat(${options.length}, minmax(0, 1fr))` }}>
      {options.map(([v, label]) => (
        <button
          key={v}
          type="button"
          aria-pressed={value === v}
          onClick={() => onChange(v)}
          className={`h-10 truncate rounded-full px-3 text-sm font-semibold transition ${value === v ? "bg-surface text-ink shadow-card" : "text-quiet"}`}
        >
          {label}
        </button>
      ))}
    </div>
  );
}

// True on tablet-width screens (768px and up), where the touch screens use
// side-by-side layouts instead of the phone's single column.
export function useWide() {
  const q = "(min-width: 768px)";
  const [wide, setWide] = useState(() => window.matchMedia(q).matches);
  useEffect(() => {
    const mq = window.matchMedia(q);
    const on = () => setWide(mq.matches);
    mq.addEventListener("change", on);
    return () => mq.removeEventListener("change", on);
  }, []);
  return wide;
}
