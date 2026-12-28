import { useState } from "react";
import { useNavigate, useParams, Link } from "react-router-dom";
import { ArrowLeft, Pencil, Trash2, Calendar, Clock, Star, Award, ExternalLink, Repeat } from "lucide-react";
import { useData } from "../context/DataContext";
import { typeInfo, STATUS } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import StatusButton from "../components/StatusButton";
import ProgressSlider from "../components/ProgressSlider";
import RichDescription from "../components/RichDescription";
import AssignmentFiles from "../components/AssignmentFiles";
import Checklist from "../components/Checklist";
import StudyPlanCard from "../components/StudyPlanCard";
import StudyGuideCard from "../components/StudyGuideCard";
import CountdownBadge from "../components/CountdownBadge";
import { isTest } from "../lib/studyplan";
import AssignmentFormModal from "../components/AssignmentFormModal";
import Modal from "../components/Modal";
import LectureLinks from "../components/LectureLinks";
import { useBackdrop } from "../lib/backdrop";

const SOURCE_LABEL = { canvas: "Canvas", learning_suite: "Learning Suite" };

export default function AssignmentDetail() {
  const { assignmentId } = useParams();
  const navigate = useNavigate();
  const { allClasses: classes, allAssignments: assignments, updateAssignment, changeAssignment, deleteAssignment, deleteSeries } = useData();
  const [editOpen, setEditOpen] = useState(false);
  const [seriesDeleteOpen, setSeriesDeleteOpen] = useState(false);
  const [planDeleteOpen, setPlanDeleteOpen] = useState(false);

  const assignment = assignments.find((a) => a.id === assignmentId);
  const klass = classes.find((c) => c.id === assignment?.class_id);
  useBackdrop([klass]);

  if (!assignment || !klass) {
    return (
      <div className="page page-narrow py-16 text-center text-ink/60">
        Assignment not found. <Link to="/" className="text-accent underline">Back to dashboard</Link>
      </div>
    );
  }

  const t = typeInfo(assignment.type);
  const Icon = t.icon;

  const studyFor = assignment.study_for_id ? assignments.find((a) => a.id === assignment.study_for_id) : null;
  const sessionCount = assignments.filter((a) => a.study_for_id === assignment.id).length;

  const series = assignment.series_id ? assignments.filter((a) => a.series_id === assignment.series_id) : [];
  const laterInSeries = series.filter((a) => a.due_date >= assignment.due_date).length;

  const removeSeries = async (fromDate) => {
    setSeriesDeleteOpen(false);
    await deleteSeries(assignment.series_id, fromDate);
    navigate(`/classes/${klass.id}`);
  };

  const handleDelete = async () => {
    if (series.length > 1) {
      setEditOpen(false);
      return setSeriesDeleteOpen(true);
    }
    if (sessionCount > 0) {
      setEditOpen(false);
      return setPlanDeleteOpen(true);
    }
    if (!confirm(`Delete "${assignment.title}"?`)) return;
    await deleteAssignment(assignment.id);
    navigate(`/classes/${klass.id}`);
  };

  return (
    <div className="page page-narrow space-y-6 py-8">
      <button onClick={() => navigate(-1)} className="back-link">
        <ArrowLeft size={16} /> Back
      </button>

      <div className="card">
        <div className="detail-strip" style={{ backgroundColor: klass.color }} />
        <div className="p-6">
          <div className="detail-eyebrow">
            <Link to={`/classes/${klass.id}`} className="inline-flex items-center gap-1.5 text-ink/70 hover:text-ink">
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </Link>
            <span className="type-chip inline-flex h-6 items-center gap-1 rounded-full px-2.5 text-[11px] font-semibold uppercase tracking-wide" style={{ backgroundColor: t.soft, color: t.color }}>
              <Icon size={12} /> {t.label}
            </span>
            <CountdownBadge assignment={assignment} />
          </div>

          <div className="flex flex-wrap items-start justify-between gap-4">
            <h1 className="detail-title">{assignment.title}</h1>
            <div className="flex gap-2">
              <button onClick={() => setEditOpen(true)} className="btn-ghost"><Pencil size={15} /> Edit</button>
              <button onClick={handleDelete} aria-label="Delete assignment" title="Delete" className="btn-danger">
                <Trash2 size={15} />
              </button>
            </div>
          </div>

          <div className="detail-meta">
            <span className="flex items-center gap-1.5"><Calendar size={15} /> Due {formatPretty(assignment.due_date)}</span>
            {assignment.due_time && <span className="flex items-center gap-1.5"><Clock size={15} /> {formatTime(assignment.due_time)}</span>}
            {assignment.preferred_date && (
              <span className="flex items-center gap-1.5"><Star size={15} /> Preferred {formatPretty(assignment.preferred_date)}</span>
            )}
            {assignment.points && <span className="flex items-center gap-1.5"><Award size={15} /> {assignment.points} pts</span>}
            {studyFor && (
              <Link to={`/assignments/${studyFor.id}`} className="flex items-center gap-1.5 font-semibold text-accent hover:underline">
                Part of the study plan for {studyFor.title}
              </Link>
            )}
            {assignment.estimated_minutes && <span className="flex items-center gap-1.5"><Clock size={15} /> {assignment.estimated_minutes} min</span>}
            {series.length > 1 && (
              <span className="flex items-center gap-1.5">
                <Repeat size={15} /> {series.findIndex((a) => a.id === assignment.id) + 1} of {series.length} in a series
              </span>
            )}
            {assignment.external_url && (
              <a href={assignment.external_url} target="_blank" rel="noopener noreferrer" className="flex items-center gap-1.5 font-semibold text-accent hover:underline">
                <ExternalLink size={15} /> Open in {SOURCE_LABEL[assignment.external_source] || "source"}
              </a>
            )}
          </div>
        </div>
      </div>

      <div className="card p-6">
        <h2 className="mb-4 font-display text-xl text-ink">Status & progress</h2>
        <div className="mb-4 flex items-center gap-3">
          <StatusButton status={assignment.status} onChange={(s) => changeAssignment(assignment.id, { status: s })} size={30} />
          <div>
            <p className="text-sm font-semibold text-ink">{STATUS[assignment.status]?.label}</p>
            <p className="text-xs text-ink/60">
              {assignment.subtasks?.length || sessionCount
                ? `Click the circle to change it, or tick off ${assignment.subtasks?.length ? "checklist items" : "study sessions"}.`
                : "Click the circle to change it, or drag the slider."}
            </p>
          </div>
        </div>
        <ProgressSlider assignment={assignment} onSave={(patch) => changeAssignment(assignment.id, patch)} />
      </div>

      {isTest(assignment) && <StudyPlanCard exam={assignment} />}
      {isTest(assignment) && <StudyGuideCard exam={assignment} />}

      <LectureLinks assignment={assignment} />

      <div className="card p-6">
        <h2 className="mb-4 font-display text-xl text-ink">Checklist</h2>
        <Checklist assignment={assignment} />
      </div>

      <div className="card p-6">
        <h2 className="mb-4 font-display text-xl text-ink">Description</h2>
        <RichDescription value={assignment.description} onSave={(description) => updateAssignment(assignment.id, { description })} />
      </div>

      <div className="card p-6">
        <h2 className="mb-4 font-display text-xl text-ink">Files</h2>
        <AssignmentFiles assignmentId={assignment.id} />
      </div>

      <AssignmentFormModal
        open={editOpen}
        onClose={() => setEditOpen(false)}
        classes={classes}
        initial={assignment}
        onSubmit={(_, payload) => updateAssignment(assignment.id, payload)}
        onDelete={handleDelete}
      />

      <Modal open={planDeleteOpen} onClose={() => setPlanDeleteOpen(false)} title="Delete a test with a study plan">
        <p className="mb-5 text-sm text-ink/70">"{assignment.title}" has {sessionCount} study {sessionCount === 1 ? "session" : "sessions"} on your planner.</p>
        <div className="flex flex-col gap-2">
          <button
            className="btn-danger justify-start"
            onClick={async () => {
              setPlanDeleteOpen(false);
              await deleteAssignment(assignment.id, { withSessions: true });
              navigate(`/classes/${klass.id}`);
            }}
          >
            <Trash2 size={15} /> Delete the test and its sessions
          </button>
          <button
            className="btn-ghost justify-start"
            onClick={async () => {
              setPlanDeleteOpen(false);
              await deleteAssignment(assignment.id);
              navigate(`/classes/${klass.id}`);
            }}
          >
            Delete the test, keep the sessions
          </button>
        </div>
      </Modal>

      <Modal open={seriesDeleteOpen} onClose={() => setSeriesDeleteOpen(false)} title="Delete a repeating assignment">
        <p className="mb-5 text-sm text-ink/70">"{assignment.title}" is part of a series of {series.length}.</p>
        <div className="flex flex-col gap-2">
          <button
            className="btn-ghost justify-start"
            onClick={async () => {
              setSeriesDeleteOpen(false);
              await deleteAssignment(assignment.id);
              navigate(`/classes/${klass.id}`);
            }}
          >
            Just this one
          </button>
          {laterInSeries > 1 && laterInSeries < series.length && (
            <button className="btn-ghost justify-start" onClick={() => removeSeries(assignment.due_date)}>
              This one and the {laterInSeries - 1} after it
            </button>
          )}
          <button className="btn-danger justify-start" onClick={() => removeSeries(null)}>
            <Trash2 size={15} /> All {series.length} in the series
          </button>
        </div>
      </Modal>
    </div>
  );
}
