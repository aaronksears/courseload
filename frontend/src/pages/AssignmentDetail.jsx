import { useState } from "react";
import { useNavigate, useParams, Link } from "react-router-dom";
import { ArrowLeft, Pencil, Trash2, Calendar, Clock, Star, Award, ExternalLink } from "lucide-react";
import { useData } from "../context/DataContext";
import { typeInfo, STATUS } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import StatusButton from "../components/StatusButton";
import ProgressSlider from "../components/ProgressSlider";
import RichDescription from "../components/RichDescription";
import AssignmentFiles from "../components/AssignmentFiles";
import AssignmentFormModal from "../components/AssignmentFormModal";

const SOURCE_LABEL = { canvas: "Canvas", learning_suite: "Learning Suite" };

export default function AssignmentDetail() {
  const { assignmentId } = useParams();
  const navigate = useNavigate();
  const { allClasses: classes, allAssignments: assignments, updateAssignment, deleteAssignment } = useData();
  const [editOpen, setEditOpen] = useState(false);

  const assignment = assignments.find((a) => a.id === assignmentId);
  const klass = classes.find((c) => c.id === assignment?.class_id);

  if (!assignment || !klass) {
    return (
      <div className="mx-auto max-w-3xl px-4 py-16 text-center text-ink/60">
        Assignment not found. <Link to="/" className="text-accent underline">Back to dashboard</Link>
      </div>
    );
  }

  const t = typeInfo(assignment.type);
  const Icon = t.icon;

  const handleDelete = async () => {
    if (!confirm(`Delete "${assignment.title}"?`)) return;
    await deleteAssignment(assignment.id);
    navigate(`/classes/${klass.id}`);
  };

  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-8 sm:px-6">
      <button onClick={() => navigate(-1)} className="flex items-center gap-1.5 text-sm font-semibold text-ink/60 hover:text-ink">
        <ArrowLeft size={16} /> Back
      </button>

      <div className="card overflow-hidden">
        <div className="h-2" style={{ backgroundColor: klass.color }} />
        <div className="p-6">
          <div className="mb-3 flex flex-wrap items-center gap-2">
            <Link to={`/classes/${klass.id}`} className="inline-flex items-center gap-1.5 text-xs font-semibold uppercase tracking-[0.08em] text-ink/70 hover:text-ink">
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </Link>
            <span className="type-chip inline-flex h-6 items-center gap-1 rounded-full px-2.5 text-[11px] font-semibold uppercase tracking-wide" style={{ backgroundColor: t.soft, color: t.color }}>
              <Icon size={12} /> {t.label}
            </span>
          </div>

          <div className="flex flex-wrap items-start justify-between gap-4">
            <h1 className="font-display text-4xl leading-tight text-ink">{assignment.title}</h1>
            <div className="flex gap-2">
              <button onClick={() => setEditOpen(true)} className="btn-ghost"><Pencil size={15} /> Edit</button>
              <button onClick={handleDelete} aria-label="Delete assignment" title="Delete" className="btn-danger">
                <Trash2 size={15} />
              </button>
            </div>
          </div>

          <div className="mt-4 flex flex-wrap gap-x-6 gap-y-2 text-sm text-ink/65">
            <span className="flex items-center gap-1.5"><Calendar size={15} /> Due {formatPretty(assignment.due_date)}</span>
            {assignment.due_time && <span className="flex items-center gap-1.5"><Clock size={15} /> {formatTime(assignment.due_time)}</span>}
            {assignment.preferred_date && (
              <span className="flex items-center gap-1.5"><Star size={15} /> Preferred {formatPretty(assignment.preferred_date)}</span>
            )}
            {assignment.points && <span className="flex items-center gap-1.5"><Award size={15} /> {assignment.points} pts</span>}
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
          <StatusButton status={assignment.status} onChange={(s) => updateAssignment(assignment.id, { status: s })} size={30} />
          <div>
            <p className="text-sm font-semibold text-ink">{STATUS[assignment.status]?.label}</p>
            <p className="text-xs text-ink/60">Click the circle to change it, or drag the slider.</p>
          </div>
        </div>
        <ProgressSlider assignment={assignment} onSave={(patch) => updateAssignment(assignment.id, patch)} />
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
    </div>
  );
}
