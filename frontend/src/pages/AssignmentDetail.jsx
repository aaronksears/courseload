import { useEffect, useState } from "react";
import { useNavigate, useParams, Link } from "react-router-dom";
import { ArrowLeft, Pencil, Trash2, Calendar, Clock, Star, Award } from "lucide-react";
import { useData } from "../context/DataContext";
import { typeInfo, STATUS } from "../lib/constants";
import { formatPretty, formatTime } from "../lib/dates";
import { effectiveProgress } from "../lib/progress";
import StatusButton from "../components/StatusButton";
import AssignmentFormModal from "../components/AssignmentFormModal";

export default function AssignmentDetail() {
  const { assignmentId } = useParams();
  const navigate = useNavigate();
  const { allClasses: classes, allAssignments: assignments, updateAssignment, deleteAssignment } = useData();

  const assignment = assignments.find((a) => a.id === assignmentId);
  const klass = classes.find((c) => c.id === assignment?.class_id);

  const [description, setDescription] = useState(assignment?.description || "");
  const [editOpen, setEditOpen] = useState(false);
  const [savedFlash, setSavedFlash] = useState(false);

  useEffect(() => {
    setDescription(assignment?.description || "");
  }, [assignment?.id]);

  if (!assignment || !klass) {
    return (
      <div className="mx-auto max-w-3xl px-4 py-16 text-center text-ink/50">
        Assignment not found. <Link to="/" className="text-accent underline">Back to dashboard</Link>
      </div>
    );
  }

  const t = typeInfo(assignment.type);
  const Icon = t.icon;

  const saveDescription = async () => {
    if (description === assignment.description) return;
    await updateAssignment(assignment.id, { description });
    setSavedFlash(true);
    setTimeout(() => setSavedFlash(false), 1500);
  };

  const handleDelete = async () => {
    if (!confirm(`Delete "${assignment.title}"?`)) return;
    await deleteAssignment(assignment.id);
    navigate(`/classes/${klass.id}`);
  };

  // Keep status and progress in step: 100% means done, anything above 0% means started.
  const handleProgress = (value) => {
    const progress = Number(value);
    const patch = { progress };
    if (progress === 100) patch.status = "done";
    else if (progress > 0 && assignment.status !== "in_progress") patch.status = "in_progress";
    else if (progress === 0 && assignment.status === "done") patch.status = "not_started";
    updateAssignment(assignment.id, patch);
  };
  const shownProgress = effectiveProgress(assignment);

  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-8 sm:px-6">
      <button onClick={() => navigate(-1)} className="flex items-center gap-1.5 text-sm font-semibold text-ink/50 hover:text-ink">
        <ArrowLeft size={16} /> Back
      </button>

      <div className="card overflow-hidden">
        <div className="h-2" style={{ backgroundColor: klass.color }} />
        <div className="p-6">
          <div className="mb-3 flex items-center gap-2">
            <Link to={`/classes/${klass.id}`} className="flex items-center gap-1.5 text-xs font-bold uppercase tracking-wide" style={{ color: klass.color }}>
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass.color }} />
              {klass.name}
            </Link>
            <span className="rounded-full px-2.5 py-0.5 text-[11px] font-bold" style={{ backgroundColor: t.soft, color: t.color }}>
              <Icon size={11} className="mr-1 inline -mt-0.5" /> {t.label}
            </span>
          </div>

          <div className="flex flex-wrap items-start justify-between gap-4">
            <h1 className="font-display text-4xl leading-tight text-ink">{assignment.title}</h1>
            <div className="flex gap-2">
              <button onClick={() => setEditOpen(true)} className="btn-ghost"><Pencil size={15} /> Edit</button>
              <button onClick={handleDelete} className="flex items-center gap-1.5 rounded-2xl border border-danger/20 bg-surface px-4 py-2.5 text-sm font-semibold text-danger transition hover:bg-danger/10">
                <Trash2 size={15} />
              </button>
            </div>
          </div>

          <div className="mt-4 flex flex-wrap gap-x-6 gap-y-2 text-sm text-ink/60">
            <span className="flex items-center gap-1.5"><Calendar size={15} /> Due {formatPretty(assignment.due_date)}</span>
            {assignment.due_time && <span className="flex items-center gap-1.5"><Clock size={15} /> {formatTime(assignment.due_time)}</span>}
            {assignment.preferred_date && (
              <span className="flex items-center gap-1.5"><Star size={15} /> Preferred {formatPretty(assignment.preferred_date)}</span>
            )}
            {assignment.points && <span className="flex items-center gap-1.5"><Award size={15} /> {assignment.points} pts</span>}
          </div>
        </div>
      </div>

      <div className="card p-6">
        <h2 className="mb-3 font-display text-xl text-ink">Status & progress</h2>
        <div className="flex items-center gap-3">
          <StatusButton status={assignment.status} onChange={(s) => updateAssignment(assignment.id, { status: s })} size={30} />
          <div>
            <p className="text-sm font-semibold text-ink">{STATUS[assignment.status]?.label}</p>
            <p className="text-xs text-ink/55">Click the circle to cycle through statuses, or drag the slider.</p>
          </div>
        </div>
        <div className="mt-4">
          <div className="mb-1.5 flex items-center justify-between text-xs font-semibold text-ink/65">
            <span>Progress</span>
            <span className="tabular-nums">{shownProgress}%</span>
          </div>
          <input
            type="range"
            min={0}
            max={100}
            step={5}
            value={shownProgress}
            onChange={(e) => handleProgress(e.target.value)}
            className="w-full cursor-pointer accent-[rgb(var(--accent))]"
          />
        </div>
      </div>

      <div className="card p-6">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-xl text-ink">Description & notes</h2>
          {savedFlash && <span className="text-xs font-semibold text-success">Saved</span>}
        </div>
        <textarea
          className="input min-h-[160px] resize-y"
          value={description}
          onChange={(e) => setDescription(e.target.value)}
          onBlur={saveDescription}
          placeholder="Add more detail — instructions, links, chapters to read, what 'done' looks like…"
        />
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
