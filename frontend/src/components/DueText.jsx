import { dayName, isOverdue, plannedDay } from "../lib/due";
import { formatTime } from "../lib/dates";

// When an assignment is due, on its row: "Late  Yesterday 11:59 PM", or with your own day
// showing, "Plan: Mon, Dec 28 · Due Wed, Dec 30 5:00 PM".
export default function DueText({ assignment: a, dateField = "due_date", showDate = true }) {
  const plan = plannedDay(a, dateField);
  const time = formatTime(a.due_time);
  const strong = "font-semibold text-ink/85";
  return (
    <>
      {isOverdue(a) && <span className="rounded-full bg-danger/10 px-2 py-px text-[11px] font-semibold text-danger">Late</span>}
      {plan && <span className={strong}>Plan: {dayName(plan)}</span>}
      {plan ? <span>Due {dayName(a.due_date, { inside: true })} {time}</span> : (showDate || time) && <span className={strong}>{showDate && dayName(a.due_date)} {time}</span>}
    </>
  );
}
