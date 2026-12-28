import { createContext, useCallback, useContext, useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useNavigate } from "react-router-dom";
import { X, Maximize2, Calendar, Clock, ExternalLink, ArrowUpRight } from "lucide-react";
import { useData } from "../context/DataContext";
import { typeInfo, STATUS } from "../lib/constants";
import { formatTime } from "../lib/dates";
import StatusButton from "./StatusButton";
import ProgressSlider from "./ProgressSlider";
import RichDescription from "./RichDescription";
import AssignmentFiles from "./AssignmentFiles";
import Checklist from "./Checklist";
import { siteHref } from "../lib/links";
import { dayName } from "../lib/due";

// Clicking an assignment card opens a small panel beside it with the details,
// so you can check or update something without leaving the planner or dashboard.
// "Expand" opens the full assignment page.

export const QuickViewContext = createContext({ open: () => {}, close: () => {} });
export const useQuickView = () => useContext(QuickViewContext);

const WIDTH = 400;
const GAP = 12;
const MARGIN = 12;

function place(anchor, height) {
  const vw = window.innerWidth;
  const vh = window.innerHeight;
  const width = Math.min(WIDTH, vw - MARGIN * 2);
  let left;
  if (anchor.right + GAP + width <= vw - MARGIN) left = anchor.right + GAP;
  else if (anchor.left - GAP - width >= MARGIN) left = anchor.left - GAP - width;
  else left = (vw - width) / 2;
  const top = Math.max(MARGIN, Math.min(anchor.top - 8, vh - height - MARGIN));
  return { left, top, width };
}

function Panel({ id, anchor, onClose }) {
  const navigate = useNavigate();
  const { allAssignments, allClasses, updateAssignment, changeAssignment } = useData();
  const ref = useRef(null);
  const [pos, setPos] = useState(() => place(anchor, 360));
  const a = allAssignments.find((x) => x.id === id);
  const klass = allClasses.find((c) => c.id === a?.class_id);

  // Re-place whenever the panel's height changes (editing, files loading).
  useLayoutEffect(() => {
    if (!ref.current) return;
    const ro = new ResizeObserver(() => setPos(place(anchor, ref.current.offsetHeight)));
    ro.observe(ref.current);
    return () => ro.disconnect();
  }, [anchor]);

  // The keyboard follows into the panel, and goes back to the row when it closes.
  useEffect(() => {
    const from = document.activeElement;
    const panel = ref.current;
    panel?.focus({ preventScroll: true });
    return () => {
      const now = document.activeElement;
      if (from?.isConnected && (!now || now === document.body || panel?.contains(now))) from.focus({ preventScroll: true });
    };
  }, []);

  useEffect(() => {
    const onKey = (e) => e.key === "Escape" && onClose();
    const onDown = (e) => {
      if (ref.current && !ref.current.contains(e.target) && !e.target.closest?.("[data-quickview-keep]")) onClose();
    };
    const onResize = () => onClose();
    window.addEventListener("keydown", onKey);
    document.addEventListener("pointerdown", onDown, true);
    window.addEventListener("resize", onResize);
    return () => {
      window.removeEventListener("keydown", onKey);
      document.removeEventListener("pointerdown", onDown, true);
      window.removeEventListener("resize", onResize);
    };
  }, [onClose]);

  if (!a) return null;
  const t = typeInfo(a.type);
  const courseSite = siteHref(klass?.site_url);
  const assignmentLink = siteHref(a.external_url);
  // The title opens the assignment itself when we know its page (Canvas sync), otherwise the course site.
  const titleLink = assignmentLink || courseSite;

  return createPortal(
    <div
      ref={ref}
      role="dialog"
      tabIndex={-1}
      aria-label={`${a.title} details`}
      className="fixed z-50 flex max-h-[calc(100vh-24px)] outline-none animate-pop flex-col overflow-hidden rounded-card border border-line bg-surface shadow-lift"
      style={{ left: pos.left, top: pos.top, width: pos.width }}
    >
      <div className="h-1.5 flex-shrink-0" style={{ backgroundColor: klass?.color || t.color }} />
      <div className="flex items-start gap-3 px-5 pb-3 pt-4">
        <div className="min-w-0 flex-1">
          <div className="mb-1.5 flex flex-wrap items-center gap-2">
            {klass && (
              <span className="inline-flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-[0.08em] text-quiet">
                <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass.color }} />
                {klass.name}
              </span>
            )}
            <span className="inline-flex h-5 items-center rounded-full px-2 text-[11px] font-semibold uppercase tracking-wide" style={{ backgroundColor: t.soft, color: t.text }}>
              {t.label}
            </span>
          </div>
          <h2 className="font-display text-2xl leading-tight text-ink">
            {titleLink ? (
              <a
                href={titleLink}
                target="_blank"
                rel="noopener noreferrer"
                title={assignmentLink ? "Open this assignment on the course site" : `Open the ${klass.name} course site`}
                className="group rounded-md decoration-accent/60 decoration-2 underline-offset-4 hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/40"
              >
                {a.title}
                <ArrowUpRight size={18} className="ml-1 inline-block -translate-y-0.5 align-middle text-ink/35 transition group-hover:text-accent" aria-hidden="true" />
              </a>
            ) : (
              a.title
            )}
          </h2>
        </div>
        <div className="-mr-2 -mt-1 flex flex-shrink-0">
          <button
            type="button"
            onClick={() => {
              onClose();
              navigate(`/assignments/${a.id}`);
            }}
            aria-label="Open full page"
            title="Open full page"
            className="icon-btn"
          >
            <Maximize2 size={16} />
          </button>
          <button type="button" onClick={onClose} aria-label="Close" title="Close" className="icon-btn">
            <X size={18} />
          </button>
        </div>
      </div>

      <div className="flex-1 space-y-5 overflow-y-auto px-5 pb-5">
        <div className="flex flex-wrap gap-x-4 gap-y-1 text-sm text-quiet">
          <span className="flex items-center gap-1.5"><Calendar size={14} /> Due {dayName(a.due_date, { inside: true })}</span>
          {a.due_time && <span className="flex items-center gap-1.5"><Clock size={14} /> {formatTime(a.due_time)}</span>}
          {assignmentLink && courseSite && (
            <a href={courseSite} target="_blank" rel="noopener noreferrer" className="flex items-center gap-1.5 font-semibold text-accent hover:underline">
              <ExternalLink size={14} /> Course site
            </a>
          )}
        </div>

        <div className="rounded-2xl border border-line bg-wash/40 p-3.5">
          <div className="mb-3 flex items-center gap-2.5">
            <StatusButton name={a.title} status={a.status} onChange={(s) => changeAssignment(a.id, { status: s })} size={22} />
            <span className="text-sm font-semibold text-ink">{STATUS[a.status]?.label}</span>
          </div>
          <ProgressSlider assignment={a} onSave={(patch) => changeAssignment(a.id, patch)} />
        </div>

        <section>
          <h3 className="label">Checklist</h3>
          <Checklist compact assignment={a} />
        </section>

        <section>
          <h3 className="label">Description</h3>
          <RichDescription compact value={a.description} onSave={(description) => updateAssignment(a.id, { description })} />
        </section>

        <section>
          <h3 className="label">Files</h3>
          <AssignmentFiles compact assignmentId={a.id} />
        </section>
      </div>
    </div>,
    document.body
  );
}

export function QuickViewProvider({ children }) {
  const [state, setState] = useState(null); // { id, anchor }
  const open = useCallback((id, el) => {
    const r = el.getBoundingClientRect();
    setState({ id, anchor: { top: r.top, left: r.left, right: r.right, bottom: r.bottom } });
  }, []);
  const close = useCallback(() => setState(null), []);

  return (
    <QuickViewContext.Provider value={{ open, close, openId: state?.id }}>
      {children}
      {state && <Panel key={state.id} id={state.id} anchor={state.anchor} onClose={close} />}
    </QuickViewContext.Provider>
  );
}
