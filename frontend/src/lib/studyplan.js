import { addDays, differenceInCalendarDays, format, parseISO } from "date-fns";
import { toISODate } from "./dates";

export const isTest = (a) => a && (a.type === "exam" || a.type === "quiz");

// The day you plan to take a test. For flexible tests the due date is the last
// allowed day; the planner day (scheduled_date) is when you'll actually take it.
export function takeDay(a) {
  const s = a.scheduled_date;
  return s && s <= a.due_date ? s : a.due_date;
}

export const todayISO = () => toISODate(new Date());

// { days, label, short, tone } for a test's countdown, or null once it's past or done.
export function countdown(a, today = todayISO()) {
  if (!isTest(a) || a.status === "done") return null;
  const take = takeDay(a);
  const days = differenceInCalendarDays(parseISO(take), parseISO(today));
  if (days < 0) return null;
  const flexible = take !== a.due_date;
  const word = flexible ? "Taking" : a.type === "quiz" ? "Quiz" : "Exam";
  const when = days === 0 ? "today" : days === 1 ? "tomorrow" : flexible ? `${format(parseISO(take), "EEE")} (in ${days} days)` : `in ${days} days`;
  const tone = days <= 1 ? "danger" : days <= 3 ? "warn" : "calm";
  return {
    days,
    tone,
    label: `${word} ${when}`,
    short: days === 0 ? "Today" : days === 1 ? "Tomorrow" : `${days}d`,
    closes: flexible ? format(parseISO(a.due_date), "EEE MMM d") : null,
  };
}

export const TONE_STYLE = {
  danger: { color: "rgb(var(--danger))", backgroundColor: "rgb(var(--danger) / 0.12)" },
  warn: { color: "rgb(var(--type-quiz))", backgroundColor: "#B47F1C24" },
  calm: { color: "rgb(var(--ink) / 0.8)", backgroundColor: "rgb(var(--ink) / 0.06)" },
};

// Plan form defaults: exams start a week out with 5 sessions, quizzes 3 days with 2.
export function planDefaults(exam, today = todayISO()) {
  const quiz = exam.type === "quiz";
  const due = exam.due_date;
  let take = takeDay(exam);
  if (take === due) {
    // Default to the day before the window closes, for a little buffer.
    const before = toISODate(addDays(parseISO(due), -1));
    if (before > today && (!exam.window_start || before >= exam.window_start)) take = before;
  }
  const lead = quiz ? 3 : 7;
  let start = toISODate(addDays(parseISO(take), -lead));
  if (start < today) start = today;
  return {
    take_date: take,
    window_start: exam.window_start || "",
    start_date: start,
    sessions: quiz ? 2 : 5,
    minutes: quiz ? 30 : 45,
    topics: "",
  };
}

export function sessionsOf(exam, all) {
  return all.filter((a) => a.study_for_id === exam.id).sort((a, b) => a.due_date.localeCompare(b.due_date));
}

// A plan needs re-spreading when an unfinished session is in the past or no longer before the test.
export function planNeedsRespread(exam, sessions, today = todayISO()) {
  const take = takeDay(exam);
  return sessions.some((s) => s.status !== "done" && (s.due_date < today || s.due_date >= take));
}
