import { useState } from "react";
import { Link } from "react-router-dom";
import { CalendarRange, Pencil, Plus, Download } from "lucide-react";
import { format, parseISO } from "date-fns";
import { useData } from "../context/DataContext";
import { useTerms } from "../lib/terms";
import { toISODate } from "../lib/dates";
import { inDays, pickTerm, termLastDay, termStatus } from "../lib/termStatus";
import TermEditor from "./TermEditor";

const day = (iso) => format(parseISO(iso), "EEE, MMM d");
const short = (iso) => format(parseISO(iso), "MMM d");
const range = (a, b) => (a === b ? short(a) : `${short(a)} to ${short(b)}`);

// Dashboard: the term you're in (or the next one), the week, the next day off,
// finals, and a pencil to edit it.
export default function CurrentTermCard({ compact = false }) {
  const { allClasses, semesterFilter } = useData();
  const terms = useTerms();
  const [editing, setEditing] = useState(undefined); // undefined = closed, null = new term, string = that term
  const today = toISODate(new Date());

  if (terms === null || allClasses.length === 0) return null;
  const term = pickTerm(terms, today, semesterFilter);
  const editor = (
    <TermEditor open={editing !== undefined} name={editing ?? null} onClose={() => setEditing(undefined)} />
  );

  if (!term) {
    return (
      <section className={`card flex flex-wrap items-center gap-4 ${compact ? "p-4" : "p-5 sm:p-6"}`}>
        <CalendarRange className="text-accent" size={24} />
        <div className="min-w-0 flex-1">
          <p className="font-display text-xl text-ink">Put your classes in a term</p>
          <p className="text-sm text-ink/60">Add the term's dates to see what week it is, your next day off and when finals start.</p>
        </div>
        <button className="btn-primary" onClick={() => setEditing(null)}><Plus size={16} /> Add a term</button>
        {editor}
      </section>
    );
  }

  const s = termStatus(term, today);
  const eyebrow = semesterFilter.startsWith("term:")
    ? "Term"
    : s.phase === "before" ? "Next term" : s.phase === "after" ? "Last term" : "This term";

  let headline, sub;
  switch (s.phase) {
    case "nodates":
      headline = "No dates yet";
      sub = "Add the first and last day of class to see what week it is.";
      break;
    case "before":
      headline = `Starts ${inDays(s.startsIn)}`;
      sub = `First day of class is ${day(term.start_date)}`;
      break;
    case "class":
      headline = `Week ${s.week} of ${s.weeks}`;
      sub = s.classesEndIn === 0 ? "Last day of class is today" : `Classes end ${inDays(s.classesEndIn)}`;
      break;
    case "dayoff":
      headline = s.todayOff.label || "Day off";
      sub = `No class today · week ${s.week} of ${s.weeks}`;
      break;
    case "between":
      headline = "Classes are done";
      sub = `Finals start ${inDays(s.finalsIn)}`;
      break;
    case "finals":
      headline = "Finals";
      sub = s.endsIn === 0 ? "Last day of finals is today" : `Finals end ${inDays(s.endsIn)}`;
      break;
    default:
      headline = "Wrapped up";
      sub = `Ended ${day(termLastDay(term))}`;
  }

  const facts = [];
  if (s.phase !== "nodates" && s.phase !== "after") {
    if (s.nextOff && s.phase !== "dayoff") {
      facts.push(`Next day off: ${s.nextOff.label || "Day off"}, ${range(s.nextOff.start, s.nextOff.end)} (${inDays(s.nextOff.in)})`);
    } else if (!s.nextOff && !(term.days_off || []).length) {
      facts.push("No days off added");
    }
    if (s.phase === "before" || s.phase === "class" || s.phase === "dayoff") facts.push(`Last day of class ${short(term.end_date)}`);
    facts.push(term.finals_start ? `Finals ${range(term.finals_start, term.finals_end)}` : "No finals week set");
  }

  return (
    <section className={`card sheen ${compact ? "p-4" : "p-5 sm:p-6"}`} aria-label={`${eyebrow}: ${term.name}`}>
      <div className="flex flex-wrap items-start gap-x-6 gap-y-3">
        <div className="min-w-0 flex-1">
          <p className="eyebrow">{eyebrow}</p>
          <div className="mt-0.5 flex items-center gap-1.5">
            <h2 className={`truncate font-display text-ink ${compact ? "text-xl" : "text-2xl"}`}>{term.name}</h2>
            <button className="icon-btn" onClick={() => setEditing(term.name)} aria-label={`Edit ${term.name}`} title="Edit term">
              <Pencil size={15} />
            </button>
          </div>
        </div>
        <div className={compact ? "w-full" : "text-right"}>
          <p className={`font-display text-ink ${compact ? "text-lg" : "text-2xl"}`}>{headline}</p>
          <p className="text-sm text-ink/60">{sub}</p>
        </div>
      </div>

      {s.phase === "nodates" ? (
        <button className="btn-ghost mt-4" onClick={() => setEditing(term.name)}><CalendarRange size={16} /> Add dates</button>
      ) : (
        <>
          <TermBar term={term} status={s} />
          {facts.length > 0 && (
            <ul className="mt-3 flex flex-wrap gap-2">
              {(compact ? facts.slice(0, 1) : facts).map((f) => (
                <li key={f} className="rounded-full bg-wash px-3 py-1 text-xs font-semibold text-ink/70">{f}</li>
              ))}
            </ul>
          )}
          {s.phase === "after" && (
            <Link to="/settings#semester-export" className="mt-3 inline-flex items-center gap-1.5 text-sm font-semibold text-accent hover:underline">
              <Download size={14} /> Download this semester
            </Link>
          )}
        </>
      )}
      {editor}
    </section>
  );
}

// First day to last, filled up to today, with days off and finals marked.
function TermBar({ term, status }) {
  const pct = (f) => `${(f * 100).toFixed(2)}%`;
  return (
    <div className="mt-4">
      <div className="relative h-2.5 overflow-hidden rounded-full bg-wash" role="img"
        aria-label={`${Math.round(status.progress * 100)}% of the way through ${term.name}`}>
        <div className="absolute inset-y-0 left-0 rounded-full bg-accent" style={{ width: pct(status.progress) }} />
        {status.segments.map((g, i) => (
          <div
            key={i}
            title={g.label}
            className={`absolute inset-y-0 ${g.kind === "finals" ? "bg-ink/25" : "bg-bloom/70"}`}
            style={{ left: pct(g.from), width: pct(Math.max(0.006, g.to - g.from)) }}
          />
        ))}
      </div>
      <div className="mt-1.5 flex justify-between text-[11px] font-semibold text-ink/50">
        <span>{short(term.start_date)}</span>
        <span className="flex items-center gap-3">
          {status.segments.some((g) => g.kind === "off") && (
            <span className="inline-flex items-center gap-1"><span className="h-2 w-2 rounded-full bg-bloom/70" /> Days off</span>
          )}
          {term.finals_start && (
            <span className="inline-flex items-center gap-1"><span className="h-2 w-2 rounded-full bg-ink/25" /> Finals</span>
          )}
        </span>
        <span>{short(termLastDay(term))}</span>
      </div>
    </div>
  );
}
