import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Plus, List, CalendarRange, BookOpen } from "lucide-react";
import { useData } from "../context/DataContext";
import { useAuth } from "../context/AuthContext";
import CalendarMonth from "../components/CalendarMonth";
import AssignmentRow from "../components/AssignmentRow";
import ClassFormModal from "../components/ClassFormModal";
import AssignmentFormModal from "../components/AssignmentFormModal";
import SortBar from "../components/SortBar";
import { addDays, toISODate, isWithinInterval, startOfDay } from "../lib/dates";
import { sortAssignments } from "../lib/sort";

export default function Dashboard() {
  const { classes, assignments, createClass, createAssignment, updateAssignment } = useData();
  const { user } = useAuth();
  const navigate = useNavigate();

  const [view, setView] = useState("list"); // list | calendar
  const [classModalOpen, setClassModalOpen] = useState(false);
  const [assignmentModalOpen, setAssignmentModalOpen] = useState(false);
  const [dateMode, setDateMode] = useState("due_date"); // due_date | preferred_date
  const [sortKey, setSortKey] = useState("due_date");
  const [sortDir, setSortDir] = useState("asc");

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);

  const upcoming = useMemo(() => {
    const today = startOfDay(new Date());
    const weekEnd = addDays(today, 7);
    return assignments
      .filter((a) => {
        const d = new Date((a[dateMode] || a.due_date) + "T00:00:00");
        return isWithinInterval(d, { start: today, end: weekEnd });
      })
      .sort((a, b) => (a[dateMode] || a.due_date).localeCompare(b[dateMode] || b.due_date));
  }, [assignments, dateMode]);

  const sortedAll = useMemo(
    () => sortAssignments(assignments, sortKey, sortDir),
    [assignments, sortKey, sortDir]
  );

  const handleStatus = (id, status) => updateAssignment(id, { status });

  return (
    <div className="mx-auto max-w-7xl space-y-8 px-4 py-8 sm:px-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="font-display text-2xl font-extrabold text-ink sm:text-3xl">
            Hey {user?.name?.split(" ")[0]} 👋
          </h1>
          <p className="text-sm text-ink/50">Here's everything across all your classes, in one place.</p>
        </div>
        <div className="flex gap-2">
          <button onClick={() => setAssignmentModalOpen(true)} className="btn-ghost" disabled={classes.length === 0}>
            <Plus size={16} /> Assignment
          </button>
          <button onClick={() => setClassModalOpen(true)} className="btn-primary">
            <Plus size={16} /> Add class
          </button>
        </div>
      </div>

      {/* Class chips */}
      {classes.length === 0 ? (
        <div className="card flex flex-col items-center gap-3 p-12 text-center">
          <BookOpen className="text-violet-400" size={36} />
          <p className="font-display text-lg font-bold text-ink">No classes yet</p>
          <p className="max-w-sm text-sm text-ink/50">
            Add your first class to start tracking readings, homework, and exams for it.
          </p>
          <button onClick={() => setClassModalOpen(true)} className="btn-primary mt-2">
            <Plus size={16} /> Add your first class
          </button>
        </div>
      ) : (
        <div className="flex flex-wrap gap-3">
          {classes.map((c) => (
            <button
              key={c.id}
              onClick={() => navigate(`/classes/${c.id}`)}
              className="flex items-center gap-2 rounded-2xl border border-purple-100 bg-white px-4 py-2.5 text-sm font-semibold text-ink shadow-card transition hover:-translate-y-0.5"
            >
              <span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: c.color }} />
              {c.name}
              <span className="text-xs font-normal text-ink/35">
                {assignments.filter((a) => a.class_id === c.id && a.status !== "done").length} open
              </span>
            </button>
          ))}
        </div>
      )}

      {/* Due this week */}
      {classes.length > 0 && (
        <section className="card p-5">
          <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
            <h2 className="font-display text-lg font-bold text-ink">Due this upcoming week</h2>
            <div className="flex items-center gap-1 rounded-xl bg-purple-50 p-1 text-xs font-bold">
              <button
                onClick={() => setDateMode("due_date")}
                className={`rounded-lg px-3 py-1.5 transition ${dateMode === "due_date" ? "bg-white text-violet-700 shadow" : "text-ink/40"}`}
              >
                Actual due date
              </button>
              <button
                onClick={() => setDateMode("preferred_date")}
                className={`rounded-lg px-3 py-1.5 transition ${dateMode === "preferred_date" ? "bg-white text-violet-700 shadow" : "text-ink/40"}`}
              >
                My preferred date
              </button>
            </div>
          </div>
          {upcoming.length === 0 ? (
            <p className="py-6 text-center text-sm text-ink/40">Nothing due this week. Enjoy it 🎉</p>
          ) : (
            <div className="space-y-2">
              {upcoming.map((a) => (
                <AssignmentRow key={a.id} assignment={a} klass={classesById[a.class_id]} onStatusChange={handleStatus} dateField={dateMode} />
              ))}
            </div>
          )}
        </section>
      )}

      {/* All assignments */}
      {classes.length > 0 && (
        <section>
          <div className="mb-4 flex items-center justify-between">
            <h2 className="font-display text-lg font-bold text-ink">All assignments</h2>
            <div className="flex flex-wrap items-center gap-2">
              {view === "list" && (
                <SortBar sortKey={sortKey} setSortKey={setSortKey} sortDir={sortDir} setSortDir={setSortDir} />
              )}
              <div className="flex items-center gap-1 rounded-xl bg-purple-50 p-1">
                <button
                  onClick={() => setView("list")}
                  className={`flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-bold transition ${
                    view === "list" ? "bg-white text-violet-700 shadow" : "text-ink/40"
                  }`}
                >
                  <List size={14} /> List
                </button>
                <button
                  onClick={() => setView("calendar")}
                  className={`flex items-center gap-1.5 rounded-lg px-3 py-1.5 text-xs font-bold transition ${
                    view === "calendar" ? "bg-white text-violet-700 shadow" : "text-ink/40"
                  }`}
                >
                  <CalendarRange size={14} /> Calendar
                </button>
              </div>
            </div>
          </div>

          {view === "list" ? (
            sortedAll.length === 0 ? (
              <p className="py-6 text-center text-sm text-ink/40">No assignments yet.</p>
            ) : (
              <div className="space-y-2">
                {sortedAll.map((a) => (
                  <AssignmentRow key={a.id} assignment={a} klass={classesById[a.class_id]} onStatusChange={handleStatus} />
                ))}
              </div>
            )
          ) : (
            <CalendarMonth assignments={assignments} classesById={classesById} />
          )}
        </section>
      )}

      <ClassFormModal open={classModalOpen} onClose={() => setClassModalOpen(false)} onSubmit={createClass} />
      <AssignmentFormModal
        open={assignmentModalOpen}
        onClose={() => setAssignmentModalOpen(false)}
        classes={classes}
        onSubmit={createAssignment}
      />
    </div>
  );
}
