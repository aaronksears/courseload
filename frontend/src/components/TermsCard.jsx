import { useState } from "react";
import { CalendarRange, Pencil, Plus } from "lucide-react";
import { format, parseISO } from "date-fns";
import { useTerms } from "../lib/terms";
import { termSortKey } from "../lib/termStatus";
import TermEditor from "./TermEditor";

const short = (iso) => format(parseISO(iso), "MMM d");

function summary(t) {
  const bits = [`${t.classes} ${t.classes === 1 ? "class" : "classes"}`];
  if (t.start_date && t.end_date) bits.push(`${short(t.start_date)} to ${short(t.end_date)}`);
  else bits.push("no dates yet");
  if (t.finals_start) bits.push(`finals ${t.finals_start === t.finals_end ? short(t.finals_start) : `${short(t.finals_start)} to ${short(t.finals_end)}`}`);
  if (t.days_off?.length) bits.push(`${t.days_off.length} ${t.days_off.length === 1 ? "day off" : "breaks and days off"}`);
  return bits.join(" · ");
}

// Settings: every term, with an Edit button for each and a way to add one.
export default function TermsCard() {
  const terms = useTerms();
  const [editing, setEditing] = useState(undefined); // undefined = closed, null = new
  const sorted = [...(terms || [])].sort((a, b) =>
    (b.start_date || "").localeCompare(a.start_date || "") || termSortKey(b.name) - termSortKey(a.name));

  return (
    <div id="terms" className="card scroll-mt-24 space-y-4 p-6">
      <div className="flex flex-wrap items-start gap-3">
        <div className="min-w-0 flex-1">
          <h2 className="mb-1 flex items-center gap-2 font-display text-xl text-ink"><CalendarRange size={17} /> Terms</h2>
          <p className="text-sm text-ink/60">
            Each term's dates set the week shown on your dashboard and the lectures listed on each class page.
          </p>
        </div>
        <button className="btn-ghost" onClick={() => setEditing(null)}><Plus size={16} /> New term</button>
      </div>
      {terms === null ? (
        <p className="text-sm text-ink/50">Loading…</p>
      ) : sorted.length === 0 ? (
        <p className="text-sm text-ink/50">No terms yet. Add one, or give a class a term, and it shows up here.</p>
      ) : (
        <ul className="divide-y divide-line rounded-xl border border-line">
          {sorted.map((t) => (
            <li key={t.name} className="flex items-center gap-3 px-4 py-3">
              <div className="min-w-0 flex-1">
                <p className="flex items-center gap-2 font-semibold text-ink">
                  {t.name}
                  {t.archived && <span className="rounded-full bg-wash px-2 py-0.5 text-[11px] font-semibold text-ink/60">Archived</span>}
                </p>
                <p className="text-sm text-ink/60">{summary(t)}</p>
              </div>
              <button className="btn-ghost !py-1.5" onClick={() => setEditing(t.name)} aria-label={`Edit ${t.name}`}>
                <Pencil size={14} /> Edit
              </button>
            </li>
          ))}
        </ul>
      )}
      <TermEditor open={editing !== undefined} name={editing ?? null} onClose={() => setEditing(undefined)} />
    </div>
  );
}
