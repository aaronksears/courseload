import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Plus, List, CalendarRange, BookOpen, ChevronRight, CalendarPlus } from "lucide-react";
import { format } from "date-fns";
import { useData } from "../context/DataContext";
import { useAuth } from "../context/AuthContext";
import CalendarMonth from "../components/CalendarMonth";
import AssignmentRow from "../components/AssignmentRow";
import ClassFormModal from "../components/ClassFormModal";
import { openQuickAdd } from "../components/QuickAdd";
import { useShortcuts } from "../lib/shortcuts";
import SortBar from "../components/SortBar";
import WorkloadHeatmap from "../components/WorkloadHeatmap";
import UpcomingTests from "../components/UpcomingTests";
import { useAppearance } from "../lib/theme";
import { toISODate, isWithinInterval, startOfDay, startOfWeek, endOfWeek } from "../lib/dates";
import { sortAssignments } from "../lib/sort";
import PageHeader from "../components/PageHeader";
import LoadState from "../components/LoadState";
import CurrentTermCard from "../components/CurrentTermCard";
import { TodayEvents } from "../components/DayEvents";
import TodoCard from "../components/Todos";
import { useBackdrop } from "../lib/backdrop";

// A choice kept on this device between visits.
function useRemembered(name, initial) {
  const key = `courseload.dashboard.${name}`;
  const [value, setValue] = useState(() => localStorage.getItem(key) || initial);
  const set = (v) => {
    const next = typeof v === "function" ? v(value) : v;
    localStorage.setItem(key, next);
    setValue(next);
  };
  return [value, set];
}

export default function Dashboard() {
  const { classes, assignments, allAssignments, createClass, changeAssignment, loaded } = useData();
  useBackdrop(classes);
  const { prefs } = useAppearance();
  const { user } = useAuth();
  const navigate = useNavigate();

  const [view, setView] = useRemembered("view", "list"); // list | calendar
  const [classModalOpen, setClassModalOpen] = useState(false);
  const { keysFor } = useShortcuts();
  const hint = (text, action) => (keysFor(action) ? `${text} (${keysFor(action).toUpperCase()})` : text);
  const [dateMode, setDateMode] = useRemembered("dates", "due_date"); // due_date | preferred_date
  const [sortKey, setSortKey] = useRemembered("sort", "due_date");
  const [sortDir, setSortDir] = useRemembered("direction", "asc");

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);

  // Everything due in the current calendar week, the same week the weekly planner shows.
  const upcoming = useMemo(() => {
    const today = startOfDay(new Date());
    const weekStart = startOfWeek(today);
    const weekEnd = endOfWeek(today);
    return assignments
      .filter((a) => {
        const d = new Date((a[dateMode] || a.due_date) + "T00:00:00");
        return isWithinInterval(d, { start: weekStart, end: weekEnd });
      })
      .sort((a, b) => (a[dateMode] || a.due_date).localeCompare(b[dateMode] || b.due_date) || (a.due_time || "99").localeCompare(b.due_time || "99"));
  }, [assignments, dateMode]);

  const sortedAll = useMemo(
    () => sortAssignments(assignments, sortKey, sortDir),
    [assignments, sortKey, sortDir]
  );

  const handleStatus = (id, status) => changeAssignment(id, { status });

  const openCount = (id) => assignments.filter((a) => a.class_id === id && a.status !== "done").length;
  const hour = new Date().getHours();
  const greeting = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening";

  return (
    <div className="page space-y-8 py-8">
      <PageHeader eyebrow={format(new Date(), "EEEE, MMMM d")} title={`${greeting}, ${user?.name?.split(" ")[0] || ""}`}>
        <button onClick={() => setClassModalOpen(true)} className="btn-ghost" title={hint("Add class", "new-class")}>
          <Plus size={16} /> Class
        </button>
        <button onClick={openQuickAdd} className="btn-primary" disabled={classes.length === 0} title={hint("Add an assignment", "quick-add")}>
          <Plus size={16} /> Assignment
        </button>
      </PageHeader>

      <TodayEvents />

      {!loaded ? <LoadState /> : classes.length === 0 ? (
        <div className="card flex flex-col items-center gap-3 px-6 py-14 text-center">
          <BookOpen className="text-accent" size={36} strokeWidth={1.6} />
          <p className="font-display text-2xl text-ink">No classes yet</p>
          <p className="max-w-sm text-sm text-quiet">
            Add your first class to start tracking readings, homework and exams for it.
          </p>
          <div className="mt-2 flex flex-wrap justify-center gap-2">
            <button onClick={() => navigate("/setup")} className="btn-primary">
              <CalendarPlus size={16} /> Set up a semester
            </button>
            <button onClick={() => setClassModalOpen(true)} className="btn-ghost">
              <Plus size={16} /> Add one class
            </button>
          </div>
        </div>
      ) : (
        <>
        <CurrentTermCard />
        <section>
          <h2 className="over-dots mb-4 font-display text-2xl text-ink">Your classes</h2>
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-4">
            {classes.map((c) => (
              <button
                key={c.id}
                onClick={() => navigate(`/classes/${c.id}`)}
                className="card group flex items-center gap-3 p-4 text-left lift"
              >
                <span className="h-10 w-1.5 flex-shrink-0 rounded-full" style={{ backgroundColor: c.color }} />
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-semibold text-ink">{c.name}</span>
                  <span className="block text-xs text-quiet">
                    {openCount(c.id)} open {openCount(c.id) === 1 ? "assignment" : "assignments"}
                  </span>
                </span>
                <ChevronRight size={16} className="flex-shrink-0 text-quiet transition group-hover:translate-x-0.5 group-hover:text-ink/60" />
              </button>
            ))}
          </div>
        </section>
        </>
      )}

      <TodoCard />

      {classes.length > 0 && prefs.showUpcomingTests && (
        <UpcomingTests assignments={assignments} allAssignments={allAssignments} classesById={classesById} />
      )}

      {classes.length > 0 && (
        <section className="card p-5 sm:p-6">
          <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
            <h2 className="font-display text-2xl text-ink">Due this week</h2>
            <div className="segmented">
              <button aria-pressed={dateMode === "due_date"} onClick={() => setDateMode("due_date")}>
                Due date
              </button>
              <button aria-pressed={dateMode === "preferred_date"} onClick={() => setDateMode("preferred_date")}>
                My planned date
              </button>
            </div>
          </div>
          {upcoming.length === 0 ? (
            <p className="py-8 text-center text-sm text-quiet">Nothing due this week. Enjoy the breather.</p>
          ) : (
            <div className="space-y-2">
              {upcoming.map((a) => (
                <AssignmentRow key={a.id} assignment={a} klass={classesById[a.class_id]} onStatusChange={handleStatus} dateField={dateMode} />
              ))}
            </div>
          )}
        </section>
      )}

      {classes.length > 0 && assignments.length > 0 && (
        <WorkloadHeatmap assignments={assignments} classesById={classesById} />
      )}

      {classes.length > 0 && (
        <section>
          <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
            <h2 className="over-dots font-display text-2xl text-ink">All assignments</h2>
            <div className="flex flex-wrap items-center gap-2">
              {view === "list" && (
                <SortBar sortKey={sortKey} setSortKey={setSortKey} sortDir={sortDir} setSortDir={setSortDir} />
              )}
              <div className="segmented">
                <button aria-pressed={view === "list"} onClick={() => setView("list")}>
                  <List size={14} /> List
                </button>
                <button aria-pressed={view === "calendar"} onClick={() => setView("calendar")}>
                  <CalendarRange size={14} /> Calendar
                </button>
              </div>
            </div>
          </div>

          {view === "list" ? (
            sortedAll.length === 0 ? (
              <p className="py-8 text-center text-sm text-quiet">No assignments yet.</p>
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
    </div>
  );
}
