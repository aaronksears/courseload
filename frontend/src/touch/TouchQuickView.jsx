import { useCallback, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Calendar, Clock, ExternalLink, ArrowUpRight, Maximize2, CalendarDays, X } from "lucide-react";
import { QuickViewContext } from "../components/QuickView";
import { useData } from "../context/DataContext";
import { typeInfo } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import { siteHref } from "../lib/links";
import { dayName } from "../lib/due";
import ProgressSlider from "../components/ProgressSlider";
import RichDescription from "../components/RichDescription";
import AssignmentFiles from "../components/AssignmentFiles";
import Checklist from "../components/Checklist";
import CountdownBadge from "../components/CountdownBadge";
import Sheet from "./Sheet";
import MoveSheet, { plannedDate } from "./MoveSheet";
import { StatusPicker } from "./ui";

// Touch version of the quick view: the same details, in a bottom sheet instead
// of a popover beside the card. It provides the same context as
// components/QuickView.jsx, so any shared component that calls
// useQuickView().open(id) gets the sheet in the touch layout.
function Details({ id, onClose, onMove }) {
  const navigate = useNavigate();
  const { allAssignments, allClasses, updateAssignment, changeAssignment } = useData();
  const a = allAssignments.find((x) => x.id === id);
  if (!a) return null;
  const klass = allClasses.find((c) => c.id === a.class_id);
  const t = typeInfo(a.type);
  const courseSite = siteHref(klass?.site_url);
  const assignmentLink = siteHref(a.external_url);
  const planned = plannedDate(a);

  return (
    <div className="space-y-5">
      <div className="relative pr-10">
        <button type="button" onClick={onClose} aria-label="Close" className="absolute -right-2 -top-1 inline-flex h-11 w-11 items-center justify-center rounded-full text-quiet active:bg-wash">
          <X size={20} />
        </button>
        <div className="mb-2 flex flex-wrap items-center gap-2">
          {klass && (
            <span className="inline-flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-[0.08em] text-quiet">
              <span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </span>
          )}
          <span className="inline-flex h-6 items-center rounded-full px-2.5 text-[11px] font-semibold uppercase tracking-wide" style={{ backgroundColor: t.soft, color: t.text }}>
            {t.label}
          </span>
          <CountdownBadge assignment={a} />
        </div>
        <h2 className="font-display text-[1.65rem] leading-tight text-ink">{a.title}</h2>
        <div className="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-sm text-quiet">
          <span className="flex items-center gap-1.5"><Calendar size={14} /> Due {dayName(a.due_date, { inside: true })}</span>
          {a.due_time && <span className="flex items-center gap-1.5"><Clock size={14} /> {formatTime(a.due_time)}</span>}
        </div>
      </div>

      <div className="grid grid-cols-2 gap-2">
        <button type="button" onClick={onMove} className="btn-ghost h-12 !px-3">
          <CalendarDays size={16} />
          <span className="truncate">{planned === a.due_date ? "Plan a day" : `Planned ${formatPretty(planned)}`}</span>
        </button>
        <button
          type="button"
          onClick={() => {
            onClose();
            navigate(`/assignments/${a.id}`);
          }}
          className="btn-ghost h-12 !px-3"
        >
          <Maximize2 size={16} /> Full page
        </button>
        {(assignmentLink || courseSite) && (
          <a href={assignmentLink || courseSite} target="_blank" rel="noopener noreferrer" className="btn-ghost col-span-2 h-12">
            {assignmentLink ? <ArrowUpRight size={16} /> : <ExternalLink size={16} />}
            {assignmentLink ? "Open on the course site" : `${klass?.name} course site`}
          </a>
        )}
      </div>

      <div className="space-y-4 rounded-2xl border border-line bg-wash/40 p-3.5">
        <StatusPicker status={a.status} onChange={(s) => changeAssignment(a.id, { status: s })} />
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
  );
}

export function TouchQuickViewProvider({ children }) {
  const { allAssignments } = useData();
  const [openId, setOpenId] = useState(null);
  const [moveId, setMoveId] = useState(null);
  const open = useCallback((id) => setOpenId(id), []);
  const close = useCallback(() => setOpenId(null), []);
  const a = allAssignments.find((x) => x.id === openId);
  const moving = allAssignments.find((x) => x.id === moveId);

  return (
    <QuickViewContext.Provider value={{ open, close, openId, move: setMoveId }}>
      {children}
      <Sheet open={!!a} onClose={close} title={a?.title || ""} bare>
        {openId && (
          <Details
            key={openId}
            id={openId}
            onClose={close}
            onMove={() => {
              setMoveId(openId);
              close();
            }}
          />
        )}
      </Sheet>
      <MoveSheet key={moveId || "none"} assignment={moving} onClose={() => setMoveId(null)} />
    </QuickViewContext.Provider>
  );
}
