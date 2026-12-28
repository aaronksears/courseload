import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { Plus, BookOpen, CalendarPlus, ChevronRight, ChevronDown } from "lucide-react";
import { format, isToday, isTomorrow, parseISO } from "date-fns";
import { useData } from "../context/DataContext";
import { useAuth } from "../context/AuthContext";
import ClassFormModal from "../components/ClassFormModal";
import UpcomingTests from "../components/UpcomingTests";
import WorkloadHeatmap from "../components/WorkloadHeatmap";
import CalendarMonth from "../components/CalendarMonth";
import { useAppearance } from "../lib/theme";
import { toISODate, startOfWeek, endOfWeek } from "../lib/dates";
import { sortAssignments } from "../lib/sort";
import { TouchRow, Segmented } from "./ui";
import LoadState from "../components/LoadState";
import CurrentTermCard from "../components/CurrentTermCard";
import { TodayEvents } from "../components/DayEvents";
import TodoCard from "../components/Todos";
import { useBackdrop } from "../lib/backdrop";

const dayLabel = (iso) => {
  const d = parseISO(iso);
  if (isToday(d)) return "Today";
  if (isTomorrow(d)) return "Tomorrow";
  return format(d, "EEEE, MMM d");
};

// Group a sorted list into [{ iso, items }] by the given date field.
function byDay(list, field) {
  const out = [];
  for (const a of list) {
    const iso = a[field] || a.due_date;
    if (out.length && out[out.length - 1].iso === iso) out[out.length - 1].items.push(a);
    else out.push({ iso, items: [a] });
  }
  return out;
}

export default function TouchDashboard() {
  const { classes, assignments, allAssignments, createClass, changeAssignment, loaded } = useData();
  useBackdrop(classes);
  const { prefs } = useAppearance();
  const { user } = useAuth();
  const navigate = useNavigate();
  const [dateMode, setDateMode] = useState("due_date");
  const [allView, setAllView] = useState("open"); // open | done | calendar
  const [sortKey] = useState("due_date");
  const [classModalOpen, setClassModalOpen] = useState(false);
  // "This week" can fold away so the heatmap and full list are a short scroll; remembered per device.
  const [weekOpen, setWeekOpenState] = useState(() => localStorage.getItem("courseload.touch.weekOpen") !== "0");
  const setWeekOpen = (v) => {
    localStorage.setItem("courseload.touch.weekOpen", v ? "1" : "0");
    setWeekOpenState(v);
  };

  const classesById = useMemo(() => Object.fromEntries(classes.map((c) => [c.id, c])), [classes]);
  const onStatus = (id, status) => changeAssignment(id, { status });

  // What's due in the current calendar week (the week the weekly planner shows).
  const upcoming = useMemo(() => {
    const from = toISODate(startOfWeek(new Date()));
    const to = toISODate(endOfWeek(new Date()));
    return assignments
      .filter((a) => {
        const d = a[dateMode] || a.due_date;
        return d >= from && d <= to;
      })
      .sort((a, b) => (a[dateMode] || a.due_date).localeCompare(b[dateMode] || b.due_date) || (a.due_time || "99").localeCompare(b.due_time || "99"));
  }, [assignments, dateMode]);

  const overdue = useMemo(
    () => assignments.filter((a) => a.status !== "done" && a.due_date < toISODate(new Date())).sort((a, b) => a.due_date.localeCompare(b.due_date)),
    [assignments]
  );

  const allList = useMemo(() => {
    const sorted = sortAssignments(assignments, sortKey, "asc");
    return allView === "done" ? sorted.filter((a) => a.status === "done") : sorted.filter((a) => a.status !== "done");
  }, [assignments, sortKey, allView]);

  const openCount = (id) => assignments.filter((a) => a.class_id === id && a.status !== "done").length;
  const hour = new Date().getHours();
  const greeting = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening";

  return (
    <div className="mx-auto max-w-5xl space-y-8 px-4 pt-6 md:px-6">
      <div>
        <p className="eyebrow over-dots">{format(new Date(), "EEEE, MMMM d")}</p>
        <h1 className="over-dots mt-1 font-display text-[2rem] leading-tight text-ink md:text-4xl">
          {greeting}, {user?.name?.split(" ")[0]}
        </h1>
        {classes.length > 0 && (
          <p className="over-dots mt-1 text-sm text-quiet">
            {upcoming.filter((a) => a.status !== "done").length} left this week
            {overdue.length > 0 && <span className="font-semibold text-danger"> · {overdue.length} overdue</span>}
          </p>
        )}
      </div>

      <TodayEvents />

      {!loaded ? <LoadState /> : classes.length === 0 ? (
        <div className="card flex flex-col items-center gap-3 px-6 py-12 text-center">
          <BookOpen className="text-accent" size={36} strokeWidth={1.6} />
          <p className="font-display text-2xl text-ink">No classes yet</p>
          <p className="max-w-sm text-sm text-quiet">Add your first class to start tracking readings, homework and exams for it.</p>
          <div className="mt-2 flex w-full flex-col gap-2 sm:w-auto sm:flex-row">
            <button onClick={() => navigate("/setup")} className="btn-primary h-12">
              <CalendarPlus size={16} /> Set up a semester
            </button>
            <button onClick={() => setClassModalOpen(true)} className="btn-ghost h-12">
              <Plus size={16} /> Add one class
            </button>
          </div>
        </div>
      ) : (
        <>
        <CurrentTermCard compact />
        <section>
          <h2 className="over-dots mb-3 font-display text-2xl text-ink">Your classes</h2>
          <div className="-mx-4 flex snap-x snap-mandatory scroll-px-4 gap-2.5 overflow-x-auto px-4 pb-1 md:mx-0 md:grid md:grid-cols-3 md:overflow-visible md:px-0 lg:grid-cols-4">
            {classes.map((c) => (
              <button
                key={c.id}
                onClick={() => navigate(`/classes/${c.id}`)}
                className="card flex w-[14rem] flex-shrink-0 snap-start items-center gap-3 p-4 text-left transition active:scale-[0.98] md:w-auto"
              >
                <span className="h-10 w-1.5 flex-shrink-0 rounded-full" style={{ backgroundColor: c.color }} />
                <span className="min-w-0 flex-1">
                  <span className="line-clamp-2 text-sm font-semibold leading-snug text-ink">{c.name}</span>
                  <span className="mt-0.5 block text-xs text-quiet">{openCount(c.id)} open</span>
                </span>
                <ChevronRight size={16} className="flex-shrink-0 text-ink/40" />
              </button>
            ))}
            <button
              onClick={() => setClassModalOpen(true)}
              className="flex w-[8.5rem] flex-shrink-0 snap-start items-center justify-center gap-1.5 rounded-card border border-dashed border-ink/20 p-4 text-sm font-semibold text-quiet active:bg-wash md:w-auto"
            >
              <Plus size={16} /> Add class
            </button>
          </div>
        </section>
        </>
      )}

      <TodoCard />

      {classes.length > 0 && prefs.showUpcomingTests && (
        <div className="touch-hscroll">
          <UpcomingTests assignments={assignments} allAssignments={allAssignments} classesById={classesById} />
        </div>
      )}

      {overdue.length > 0 && (
        <section>
          <h2 className="over-dots mb-3 font-display text-2xl text-danger">Overdue</h2>
          <div className="space-y-2">
            {overdue.map((a) => (
              <TouchRow key={a.id} assignment={a} klass={classesById[a.class_id]} onStatus={onStatus} />
            ))}
          </div>
        </section>
      )}

      {classes.length > 0 && (
        <section>
          <button
            type="button"
            onClick={() => setWeekOpen(!weekOpen)}
            aria-expanded={weekOpen}
            className="-my-1 mb-2 flex min-h-[2.75rem] w-full items-center justify-between gap-3 text-left"
          >
            <h2 className="over-dots font-display text-2xl text-ink">This week</h2>
            <span className="flex items-center gap-1.5 text-sm font-semibold text-quiet">
              {weekOpen ? "Hide" : `${upcoming.filter((a) => a.status !== "done").length} to do`}
              <ChevronDown size={20} className={`transition ${weekOpen ? "rotate-180" : ""}`} />
            </span>
          </button>
          {weekOpen && (
          <>
          <Segmented
            className="mb-4"
            value={dateMode}
            onChange={setDateMode}
            options={[
              ["due_date", "Due date"],
              ["preferred_date", "My planned date"],
            ]}
          />
          {upcoming.length === 0 ? (
            <p className="card py-10 text-center text-sm text-quiet">Nothing due this week. Enjoy the breather.</p>
          ) : (
            <div className="space-y-5">
              {byDay(upcoming, dateMode).map(({ iso, items }) => (
                <div key={iso}>
                  <p className="mb-2 text-xs font-semibold uppercase tracking-[0.1em] text-quiet">{dayLabel(iso)}</p>
                  <div className="space-y-2">
                    {items.map((a) => (
                      <TouchRow key={a.id} assignment={a} klass={classesById[a.class_id]} onStatus={onStatus} showDate={false} />
                    ))}
                  </div>
                </div>
              ))}
            </div>
          )}
          </>
          )}
        </section>
      )}

      {classes.length > 0 && assignments.length > 0 && (
        <div className="touch-hscroll">
          <WorkloadHeatmap assignments={assignments} classesById={classesById} />
        </div>
      )}

      {classes.length > 0 && (
        <section>
          <h2 className="over-dots mb-3 font-display text-2xl text-ink">All assignments</h2>
          <Segmented
            className="mb-4"
            value={allView}
            onChange={setAllView}
            options={[
              ["open", "To do"],
              ["done", "Done"],
              ["calendar", "Calendar"],
            ]}
          />
          {allView === "calendar" ? (
            <CalendarMonth assignments={assignments} classesById={classesById} />
          ) : allList.length === 0 ? (
            <p className="card py-10 text-center text-sm text-quiet">{allView === "done" ? "Nothing finished yet." : "All caught up."}</p>
          ) : (
            <div className="space-y-2">
              {allList.map((a) => (
                <TouchRow key={a.id} assignment={a} klass={classesById[a.class_id]} onStatus={onStatus} />
              ))}
            </div>
          )}
        </section>
      )}

      <ClassFormModal open={classModalOpen} onClose={() => setClassModalOpen(false)} onSubmit={createClass} />
    </div>
  );
}
