import { Fragment, useEffect, useMemo, useRef, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Search, X, ClipboardList, AudioLines, NotebookPen, Signature } from "lucide-react";
import api from "../lib/api";
import { useData } from "../context/DataContext";
import { useShortcut } from "../lib/shortcuts";
import { formatTimestamp } from "../lib/recordings";
import { formatShortDate } from "../lib/recordingDates";

// "…the [mitochondria] makes…" -> text with the hits in bold.
function Snippet({ text }) {
  return (text || "").split(/(\[[^\]]*\])/).map((part, i) =>
    part.startsWith("[") && part.endsWith("]") ? (
      <strong key={i} className="font-semibold text-ink">{part.slice(1, -1)}</strong>
    ) : (
      <Fragment key={i}>{part}</Fragment>
    )
  );
}

/* One search for assignments, notes and lecture transcripts, in the top bar.
 * Press / to open it anywhere. */
export default function SearchBox({ touch = false }) {
  const navigate = useNavigate();
  const { allClasses } = useData();
  const classesById = useMemo(() => Object.fromEntries(allClasses.map((c) => [c.id, c])), [allClasses]);
  const [open, setOpen] = useState(false);
  const [q, setQ] = useState("");
  const [res, setRes] = useState({ assignments: [], lectures: [], notes: [], drawings: [] });
  const [active, setActive] = useState(0);
  const [state, setState] = useState("searching"); // searching | done | failed
  const [attempt, setAttempt] = useState(0);
  const input = useRef(null);
  const box = useRef(null);

  const show = () => setOpen(true);
  useShortcut("search", show);
  // Focus once the box is on screen (after the "/" keypress has finished, so it isn't typed).
  useEffect(() => {
    if (open) input.current?.focus();
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const close = (e) => !box.current?.contains(e.target) && setOpen(false);
    window.addEventListener("mousedown", close);
    return () => window.removeEventListener("mousedown", close);
  }, [open]);

  useEffect(() => {
    const query = q.trim();
    if (!query) {
      setRes({ assignments: [], lectures: [], notes: [], drawings: [] });
      return;
    }
    let live = true;
    setState("searching");
    const t = setTimeout(() => {
      api.get("/search", { params: { q: query } }).then((r) => {
        if (!live) return;
        setRes(r.data);
        setActive(0);
        setState("done");
      }).catch(() => {
        if (!live) return;
        setRes({ assignments: [], lectures: [], notes: [], drawings: [] });
        setState("failed");
      });
    }, 250);
    return () => { live = false; clearTimeout(t); };
  }, [q, attempt]);

  const items = [
    ...res.assignments.map((a) => ({ kind: "assignment", key: `a${a.id}`, to: `/assignments/${a.id}`, a })),
    ...res.notes.map((n) => ({ kind: "note", key: `n${n.id}`, to: `/notes/${n.id}`, n })),
    ...(res.drawings || []).filter((d) => d.kind !== "file").map((d) => ({ kind: "note", key: `h${d.id}`, to: `/handwriting/${d.id}`, n: d, drawn: true })),
    ...res.lectures.map((l) => ({ kind: "lecture", key: `l${l.line_id}`, to: `/recordings/${l.recording_id}?t=${Math.floor(l.start)}`, l })),
  ];

  const go = (item) => {
    if (!item) return;
    setOpen(false);
    setQ("");
    navigate(item.to);
  };

  const onKey = (e) => {
    if (e.key === "Escape") { e.preventDefault(); setOpen(false); }
    else if (e.key === "ArrowDown") { e.preventDefault(); setActive((i) => Math.min(items.length - 1, i + 1)); }
    else if (e.key === "ArrowUp") { e.preventDefault(); setActive((i) => Math.max(0, i - 1)); }
    else if (e.key === "Enter") { e.preventDefault(); go(items[active]); }
  };

  const row = (item, i, children) => (
    <button
      key={item.key}
      type="button"
      onMouseEnter={() => setActive(i)}
      onClick={() => go(item)}
      className={`flex w-full items-start gap-3 rounded-lg px-3 py-2 text-left text-sm transition ${i === active ? "bg-wash" : ""}`}
    >
      {children}
    </button>
  );

  return (
    <div ref={box} className={touch ? "" : "relative"}>
      <button
        type="button"
        onClick={() => (open ? setOpen(false) : show())}
        aria-label="Search"
        title="Search (/)"
        className={`inline-flex h-8 w-8 items-center justify-center rounded-full transition ${open ? "bg-ink text-paper" : "text-quiet hover:text-ink"}`}
      >
        <Search size={16} />
      </button>
      {open && (
        <div
          className={`z-50 rounded-card border border-line bg-surface p-2 shadow-lift ${
            touch ? "fixed inset-x-3 top-[calc(3.75rem+env(safe-area-inset-top))]" : "absolute right-0 top-11 w-[min(30rem,calc(100vw-2rem))]"
          }`}
        >
          <label className="relative block">
            <Search size={15} className="pointer-events-none absolute left-3 top-1/2 -translate-y-1/2 text-ink/40" />
            <input
              ref={input}
              className="input !pl-9 !pr-9"
              placeholder="Search assignments, notes and lectures"
              value={q}
              onChange={(e) => setQ(e.target.value)}
              onKeyDown={onKey}
            />
            {q && (
              <button type="button" onClick={() => { setQ(""); input.current?.focus(); }} className="absolute right-2 top-1/2 -translate-y-1/2 rounded-full p-1 text-ink/40 hover:text-ink" aria-label="Clear">
                <X size={14} />
              </button>
            )}
          </label>
          {q.trim() && (
            <div className="mt-2 max-h-[60vh] overflow-y-auto">
              {items.length === 0 && (
                <p role="status" className="break-words px-3 py-4 text-center text-sm text-quiet">
                  {state === "searching" ? "Searching…" : state === "done" ? `Nothing found for "${q.trim()}".` : (
                    <>
                      Search didn't work.{" "}
                      <button type="button" onClick={() => setAttempt(attempt + 1)} className="font-semibold text-accent hover:underline">Try again</button>
                    </>
                  )}
                </p>
              )}
              {res.assignments.length > 0 && <p className="px-3 pb-1 pt-2 text-xs font-semibold uppercase tracking-wide text-quiet">Assignments</p>}
              {items.map((item, i) =>
                item.kind !== "assignment" ? null : row(item, i, (
                  <>
                    <ClipboardList size={15} className="mt-0.5 flex-shrink-0" style={{ color: classesById[item.a.class_id]?.color }} />
                    <span className="min-w-0 flex-1">
                      <span className="block truncate font-semibold text-ink">{item.a.title}</span>
                      <span className="block truncate text-xs text-quiet">
                        {[classesById[item.a.class_id]?.name, item.a.due_date && `Due ${formatShortDate(item.a.due_date)}`].filter(Boolean).join(" · ")}
                      </span>
                    </span>
                  </>
                ))
              )}
              {items.some((x) => x.kind === "note") && <p className="px-3 pb-1 pt-3 text-xs font-semibold uppercase tracking-wide text-quiet">Notes</p>}
              {items.map((item, i) =>
                item.kind !== "note" ? null : row(item, i, (
                  <>
                    {item.drawn ? <Signature size={15} className="mt-0.5 flex-shrink-0" style={{ color: classesById[item.n.class_id]?.color }} aria-label="Handwritten" /> : <NotebookPen size={15} className="mt-0.5 flex-shrink-0" style={{ color: classesById[item.n.class_id]?.color }} />}
                    <span className="min-w-0 flex-1">
                      <span className="block truncate font-semibold text-ink">{item.n.title}</span>
                      <span className="block truncate text-xs text-quiet">{[classesById[item.n.class_id]?.name || "General", item.n.snippet].filter(Boolean).join(" · ")}</span>
                    </span>
                  </>
                ))
              )}
              {res.lectures.length > 0 && <p className="px-3 pb-1 pt-3 text-xs font-semibold uppercase tracking-wide text-quiet">Lectures</p>}
              {items.map((item, i) =>
                item.kind !== "lecture" ? null : row(item, i, (
                  <>
                    <AudioLines size={15} className="mt-0.5 flex-shrink-0" style={{ color: classesById[item.l.class_id]?.color }} />
                    <span className="min-w-0 flex-1">
                      <span className="block text-ink/75"><Snippet text={item.l.snippet} /></span>
                      <span className="block truncate text-xs text-quiet">
                        {[item.l.title, formatShortDate(item.l.date), formatTimestamp(item.l.start), item.l.speaker].filter(Boolean).join(" · ")}
                      </span>
                    </span>
                  </>
                ))
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
