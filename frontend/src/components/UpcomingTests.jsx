import { useMemo } from "react";
import { useNavigate } from "react-router-dom";
import { format, parseISO } from "date-fns";
import { Sparkles } from "lucide-react";
import { countdown, sessionsOf, takeDay, TONE_STYLE } from "../lib/studyplan";
import { typeInfo } from "../lib/constants";

// Dashboard strip: exams and quizzes in the next 14 days, with countdowns and study progress.
export default function UpcomingTests({ assignments, allAssignments, classesById }) {
  const navigate = useNavigate();
  const tests = useMemo(
    () =>
      assignments
        .map((a) => ({ a, c: countdown(a) }))
        .filter(({ c }) => c && c.days <= 14)
        .sort((x, y) => x.c.days - y.c.days),
    [assignments]
  );
  if (tests.length === 0) return null;

  return (
    <section>
      <h2 className="mb-3 font-display text-2xl text-ink">Upcoming tests</h2>
      <div className="flex gap-3 overflow-x-auto pb-1">
        {tests.map(({ a, c }) => {
          const klass = classesById[a.class_id];
          const sessions = sessionsOf(a, allAssignments);
          const done = sessions.filter((s) => s.status === "done").length;
          const t = typeInfo(a.type);
          return (
            <button
              key={a.id}
              onClick={() => navigate(`/assignments/${a.id}`)}
              className="card sheen flex w-60 flex-shrink-0 flex-col gap-2 p-4 text-left transition hover:-translate-y-0.5 hover:shadow-lift"
            >
              <span className="flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-[0.08em] text-ink/65">
                <span className="h-2 w-2 rounded-full" style={{ backgroundColor: klass?.color || t.color }} />
                <span className="truncate">{klass?.name}</span>
              </span>
              <span className="line-clamp-2 text-sm font-semibold text-ink">{a.title}</span>
              <span className="inline-flex w-fit items-center rounded-full px-2 py-0.5 text-[11px] font-semibold" style={TONE_STYLE[c.tone]}>
                {c.label}
              </span>
              {c.closes && <span className="text-[11px] text-ink/55">Window closes {c.closes}</span>}
              {sessions.length > 0 ? (
                <span className="mt-auto">
                  <span className="mb-1 block text-[11px] font-semibold text-ink/60">{done} of {sessions.length} sessions done</span>
                  <span className="block h-1.5 overflow-hidden rounded-full bg-wash">
                    <span className="block h-full rounded-full" style={{ width: `${(100 * done) / sessions.length}%`, backgroundColor: t.color }} />
                  </span>
                </span>
              ) : (
                <span className="mt-auto inline-flex items-center gap-1 text-xs font-semibold text-accent">
                  <Sparkles size={12} /> Make a plan · {format(parseISO(takeDay(a)), "EEE MMM d")}
                </span>
              )}
            </button>
          );
        })}
      </div>
    </section>
  );
}
