import { useState } from "react";
import { useNavigate, useParams, Link } from "react-router-dom";
import { ArrowLeft, Pencil, Trash2, Calendar, Clock, Star, Award, ExternalLink, Repeat, CalendarDays } from "lucide-react";
import { useData } from "../context/DataContext";
import { typeInfo } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import ProgressSlider from "../components/ProgressSlider";
import RichDescription from "../components/RichDescription";
import AssignmentFiles from "../components/AssignmentFiles";
import Checklist from "../components/Checklist";
import LectureLinks from "../components/LectureLinks";
import StudyPlanCard from "../components/StudyPlanCard";
import StudyGuideCard from "../components/StudyGuideCard";
import CountdownBadge from "../components/CountdownBadge";
import AssignmentFormModal from "../components/AssignmentFormModal";
import Modal from "../components/Modal";
import { useQuickView } from "../components/QuickView";
import { isTest } from "../lib/studyplan";
import { plannedDate } from "./MoveSheet";
import { StatusPicker } from "./ui";
import { useBackdrop } from "../lib/backdrop";

const SOURCE_LABEL = { canvas: "Canvas", learning_suite: "Learning Suite" };

// Full assignment page for touch screens: one column, status as three big
// buttons, and edit / delete at the bottom where a thumb reaches them.
export default function TouchAssignment() {
  const { assignmentId } = useParams();
  const navigate = useNavigate();
  const quickView = useQuickView();
  const { allClasses: classes, allAssignments: assignments, updateAssignment, changeAssignment, deleteAssignment, deleteSeries } = useData();
  const [editOpen, setEditOpen] = useState(false);
  const [deleteOpen, setDeleteOpen] = useState(false);

  const assignment = assignments.find((a) => a.id === assignmentId);
  const klass = classes.find((c) => c.id === assignment?.class_id);
  useBackdrop([klass]);

  if (!assignment || !klass) {
    return (
      <div className="px-4 py-16 text-center text-ink/60">
        Assignment not found. <Link to="/" className="text-accent underline">Back home</Link>
      </div>
    );
  }

  const t = typeInfo(assignment.type);
  const Icon = t.icon;
  const studyFor = assignment.study_for_id ? assignments.find((a) => a.id === assignment.study_for_id) : null;
  const sessionCount = assignments.filter((a) => a.study_for_id === assignment.id).length;
  const series = assignment.series_id ? assignments.filter((a) => a.series_id === assignment.series_id) : [];
  const laterInSeries = series.filter((a) => a.due_date >= assignment.due_date).length;
  const planned = plannedDate(assignment);

  const done = () => navigate(`/classes/${klass.id}`, { replace: true });
  const run = async (fn) => {
    setDeleteOpen(false);
    await fn();
    done();
  };

  const meta = [
    [Calendar, `Due ${formatPretty(assignment.due_date)}`],
    assignment.due_time && [Clock, formatTime(assignment.due_time)],
    planned !== assignment.due_date && [Star, `Planned ${formatPretty(planned)}`],
    assignment.points && [Award, `${assignment.points} pts`],
    assignment.estimated_minutes && [Clock, `${assignment.estimated_minutes} min`],
    series.length > 1 && [Repeat, `${series.findIndex((a) => a.id === assignment.id) + 1} of ${series.length} in a series`],
  ].filter(Boolean);

  return (
    <div className="mx-auto max-w-3xl space-y-4 px-4 pt-3 md:px-6">
      <button onClick={() => navigate(-1)} className="-ml-2 flex h-11 items-center gap-1.5 px-2 text-sm font-semibold text-ink/60">
        <ArrowLeft size={18} /> Back
      </button>

      <div className="card overflow-hidden">
        <div className="h-2" style={{ backgroundColor: klass.color }} />
        <div className="p-5">
          <div className="mb-2.5 flex flex-wrap items-center gap-2">
            <Link to={`/classes/${klass.id}`} className="inline-flex min-h-[2rem] items-center gap-1.5 text-xs font-semibold uppercase tracking-[0.08em] text-ink/70">
              <span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </Link>
            <span className="type-chip inline-flex h-6 items-center gap-1 rounded-full px-2.5 text-[11px] font-semibold uppercase tracking-wide" style={{ backgroundColor: t.soft, color: t.color }}>
              <Icon size={12} /> {t.label}
            </span>
            <CountdownBadge assignment={assignment} />
          </div>
          <h1 className="font-display text-[1.9rem] leading-tight text-ink">{assignment.title}</h1>
          <div className="mt-3 flex flex-wrap gap-x-4 gap-y-1.5 text-sm text-ink/65">
            {meta.map(([I, text], i) => (
              <span key={i} className="flex items-center gap-1.5">
                <I size={15} /> {text}
              </span>
            ))}
          </div>
          {studyFor && (
            <Link to={`/assignments/${studyFor.id}`} className="mt-2 inline-flex min-h-[2.5rem] items-center text-sm font-semibold text-accent">
              Part of the study plan for {studyFor.title}
            </Link>
          )}
          <div className="mt-4 grid grid-cols-2 gap-2">
            <button type="button" onClick={() => quickView.move?.(assignment.id)} className="btn-ghost h-12 !px-3">
              <CalendarDays size={16} /> Plan a day
            </button>
            {assignment.external_url ? (
              <a href={assignment.external_url} target="_blank" rel="noopener noreferrer" className="btn-ghost h-12 !px-3">
                <ExternalLink size={16} /> <span className="truncate">{SOURCE_LABEL[assignment.external_source] || "Source"}</span>
              </a>
            ) : (
              <button type="button" onClick={() => setEditOpen(true)} className="btn-ghost h-12 !px-3">
                <Pencil size={16} /> Edit
              </button>
            )}
          </div>
        </div>
      </div>

      <div className="card space-y-4 p-5">
        <h2 className="font-display text-xl text-ink">Status & progress</h2>
        <StatusPicker status={assignment.status} onChange={(s) => changeAssignment(assignment.id, { status: s })} />
        <ProgressSlider assignment={assignment} onSave={(patch) => changeAssignment(assignment.id, patch)} />
      </div>

      {isTest(assignment) && <StudyPlanCard exam={assignment} />}
      {isTest(assignment) && <StudyGuideCard exam={assignment} />}

      <LectureLinks assignment={assignment} />

      <div className="card p-5">
        <h2 className="mb-3 font-display text-xl text-ink">Checklist</h2>
        <Checklist assignment={assignment} />
      </div>

      <div className="card p-5">
        <h2 className="mb-3 font-display text-xl text-ink">Description</h2>
        <RichDescription value={assignment.description} onSave={(description) => updateAssignment(assignment.id, { description })} />
      </div>

      <div className="card p-5">
        <h2 className="mb-3 font-display text-xl text-ink">Files</h2>
        <AssignmentFiles assignmentId={assignment.id} />
      </div>

      <div className="grid grid-cols-2 gap-2 pt-2">
        <button onClick={() => setEditOpen(true)} className="btn-ghost h-12">
          <Pencil size={16} /> Edit
        </button>
        <button onClick={() => setDeleteOpen(true)} className="btn-danger h-12">
          <Trash2 size={16} /> Delete
        </button>
      </div>

      <AssignmentFormModal
        open={editOpen}
        onClose={() => setEditOpen(false)}
        classes={classes}
        initial={assignment}
        onSubmit={(_, payload) => updateAssignment(assignment.id, payload)}
        onDelete={() => {
          setEditOpen(false);
          setDeleteOpen(true);
        }}
      />

      {/* One sheet for every kind of delete, instead of the desktop's confirm() box. */}
      <Modal open={deleteOpen} onClose={() => setDeleteOpen(false)} title={`Delete ${assignment.title}?`}>
        <div className="flex flex-col gap-2 pb-1">
          {series.length > 1 ? (
            <>
              <p className="mb-2 text-sm text-ink/70">It's part of a series of {series.length}.</p>
              <button className="btn-ghost h-12 justify-start" onClick={() => run(() => deleteAssignment(assignment.id))}>
                Just this one
              </button>
              {laterInSeries > 1 && laterInSeries < series.length && (
                <button className="btn-ghost h-12 justify-start" onClick={() => run(() => deleteSeries(assignment.series_id, assignment.due_date))}>
                  This one and the {laterInSeries - 1} after it
                </button>
              )}
              <button className="btn-danger h-12 justify-start" onClick={() => run(() => deleteSeries(assignment.series_id, null))}>
                <Trash2 size={16} /> All {series.length} in the series
              </button>
            </>
          ) : sessionCount > 0 ? (
            <>
              <p className="mb-2 text-sm text-ink/70">
                It has {sessionCount} study {sessionCount === 1 ? "session" : "sessions"} on your planner.
              </p>
              <button className="btn-danger h-12 justify-start" onClick={() => run(() => deleteAssignment(assignment.id, { withSessions: true }))}>
                <Trash2 size={16} /> Delete the test and its sessions
              </button>
              <button className="btn-ghost h-12 justify-start" onClick={() => run(() => deleteAssignment(assignment.id))}>
                Delete the test, keep the sessions
              </button>
            </>
          ) : (
            <>
              <p className="mb-2 text-sm text-ink/70">This can't be undone.</p>
              <button className="btn-danger h-12" onClick={() => run(() => deleteAssignment(assignment.id))}>
                <Trash2 size={16} /> Delete
              </button>
            </>
          )}
          <button className="btn-ghost h-12" onClick={() => setDeleteOpen(false)}>
            Cancel
          </button>
        </div>
      </Modal>
    </div>
  );
}
