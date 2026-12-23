"""The morning digest: what's planned today, what's due soon, today's classes
and the next test, as one short notification.

The same text goes to phones as a Web Push notification (push.py) and to the
Mac app, which asks GET /api/digest and shows it itself.
"""
import datetime
import json
import os
import re
from zoneinfo import ZoneInfo

from sqlalchemy.orm import Session

from . import models

APP_TZ = ZoneInfo(os.environ.get("APP_TIMEZONE", "America/Denver"))
TEST_TYPES = {"exam", "quiz", "test", "midterm", "final"}
OVERDUE_DAYS = 14  # older unfinished work is probably done or dropped
SOON_DAYS = 2  # "due soon" is today and the next two days
TEST_DAYS = 7
DAY_CODES = {"su": 6, "m": 0, "tu": 1, "t": 1, "w": 2, "th": 3, "r": 3, "f": 4, "sa": 5, "s": 5}  # Python weekday()


def local_now() -> datetime.datetime:
    return datetime.datetime.now(APP_TZ)


def meeting_weekdays(meeting_days: str) -> set[int]:
    """"M,W,F" or "MWF" / "TTh" -> {0, 2, 4} (Monday is 0), like lectures.js."""
    raw = (meeting_days or "").lower()
    parts = raw.split(",") if "," in raw else re.findall(r"su|sa|tu|th|m|t|w|r|f|s", raw)
    return {DAY_CODES[p.strip()] for p in parts if p.strip() in DAY_CODES}


def _day_off(term: models.Term | None, day: datetime.date) -> bool:
    if not term:
        return False
    if term.start_date and day < term.start_date:
        return True
    if term.end_date and day > term.end_date:
        return True
    try:
        days_off = json.loads(term.days_off or "[]")
    except ValueError:
        days_off = []
    iso = day.isoformat()
    return any(d.get("start", "") <= iso <= (d.get("end") or d.get("start", "")) for d in days_off)


def clock(hhmm: str) -> str:
    """"13:05" -> "1:05pm", "10:00" -> "10am"."""
    try:
        h, m = (int(x) for x in (hhmm or "").split(":")[:2])
    except ValueError:
        return ""
    suffix = "am" if h < 12 else "pm"
    h12 = h % 12 or 12
    return f"{h12}{suffix}" if m == 0 else f"{h12}:{m:02d}{suffix}"


def when(day: datetime.date, today: datetime.date) -> str:
    diff = (day - today).days
    if diff == 0:
        return "today"
    if diff == 1:
        return "tomorrow"
    if diff < 0:
        return f"{-diff} day{'s' if diff != -1 else ''} late"
    if diff < 7:
        return day.strftime("%a")
    return day.strftime("%b %-d")


def _short(titles: list[str], limit: int = 2) -> str:
    shown = ", ".join(titles[:limit])
    return shown + (f" +{len(titles) - limit} more" if len(titles) > limit else "")


def build(db: Session, user: models.User, today: datetime.date | None = None) -> dict:
    today = today or local_now().date()
    classes = {c.id: c for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == user.id)}
    terms = {t.name: t for t in db.query(models.Term).filter(models.Term.owner_id == user.id)}
    live = {cid for cid, c in classes.items() if not c.archived}

    todo = (
        db.query(models.Assignment)
        .filter(
            models.Assignment.owner_id == user.id,
            models.Assignment.status != "done",
            models.Assignment.due_date >= today - datetime.timedelta(days=OVERDUE_DAYS),
            models.Assignment.due_date <= today + datetime.timedelta(days=TEST_DAYS),
        )
        .all()
    )
    todo = [a for a in todo if a.class_id in live]
    todo.sort(key=lambda a: (a.due_date, a.due_time or "99:99", a.title.lower()))

    def item(a: models.Assignment, detail: str) -> dict:
        c = classes.get(a.class_id)
        return {"id": a.id, "title": a.title, "class": c.name if c else "", "color": c.color if c else "",
                "detail": detail, "path": f"/assignments/{a.id}"}

    planned_day = lambda a: a.scheduled_date or a.preferred_date or a.due_date  # noqa: E731, same as the weekly planner
    planned = [a for a in todo if planned_day(a) == today]
    planned_ids = {a.id for a in planned}
    overdue = [a for a in todo if a.due_date < today]
    soon = [a for a in todo if today <= a.due_date <= today + datetime.timedelta(days=SOON_DAYS)
            and a.id not in planned_ids]
    tests = [a for a in todo if (a.type or "").lower() in TEST_TYPES and a.due_date >= today]

    meetings = []
    for c in classes.values():
        if c.archived or today.weekday() not in meeting_weekdays(c.meeting_days):
            continue
        if _day_off(terms.get(c.term), today):
            continue
        meetings.append(c)
    meetings.sort(key=lambda c: c.start_time or "99:99")

    from . import schedule  # it uses this module's day helpers
    today_events = schedule.events(db, user, today, today).get(today, [])

    sections = []
    if planned:
        sections.append({"label": "Planned for today", "items": [
            item(a, f"due {when(a.due_date, today)}" + (f" {clock(a.due_time)}" if a.due_time and a.due_date == today else ""))
            for a in planned]})
    if overdue:
        sections.append({"label": "Overdue", "items": [item(a, when(a.due_date, today)) for a in overdue]})
    if soon:
        sections.append({"label": "Due soon", "items": [
            item(a, when(a.due_date, today) + (f" {clock(a.due_time)}" if a.due_time else "")) for a in soon]})
    if meetings:
        sections.append({"label": "Classes today", "items": [
            {"id": c.id, "title": c.name, "class": c.name, "color": c.color,
             "detail": " · ".join(x for x in [clock(c.start_time), c.room or c.location] if x), "path": f"/classes/{c.id}"}
            for c in meetings]})
    if today_events:
        sections.append({"label": "On your calendar", "items": [
            {"id": e["key"], "title": e["title"], "class": e["calendar"], "color": e["color"],
             "detail": " · ".join(x for x in ["all day" if e["all_day"] else clock(e["start"]), e["place"]] if x), "path": "/day"}
            for e in today_events]})
    if tests:
        sections.append({"label": "Tests this week", "items": [item(a, when(a.due_date, today)) for a in tests]})

    lines = []
    if planned:
        lines.append("Today: " + _short([a.title for a in planned]))
    if overdue:
        lines.append(f"Overdue: {_short([a.title for a in overdue], 1)}")
    if soon:
        lines.append("Due soon: " + _short([f"{a.title} ({when(a.due_date, today)})" for a in soon]))
    if meetings:
        lines.append("Classes: " + ", ".join(f"{c.name} {clock(c.start_time)}".strip() for c in meetings[:3]))
    if today_events:
        lines.append("Calendar: " + _short([f"{e['title']} {clock(e['start'])}".strip() for e in today_events]))
    if tests:
        t = tests[0]
        days = (t.due_date - today).days
        lines.append(f"Next test: {t.title} " + ("today" if days == 0 else "tomorrow" if days == 1 else f"in {days} days"))

    count = len(planned)
    weekday = today.strftime("%A")
    if count:
        title = f"{weekday}: {count} thing{'s' if count != 1 else ''} planned"
    elif meetings:
        title = f"{weekday}: {len(meetings)} class{'es' if len(meetings) != 1 else ''}, nothing else planned"
    else:
        title = f"{weekday}: nothing planned"
    body = "\n".join(lines) if lines else "A clear day. Nothing due in the next few days."
    return {"date": today.isoformat(), "title": title, "body": body, "sections": sections, "path": "/day"}


def due_now(user: models.User, now: datetime.datetime) -> bool:
    """True when this user's digest time has come today and it hasn't gone out yet."""
    if not user.digest_enabled:
        return False
    try:
        h, m = (int(x) for x in (user.digest_time or "07:30").split(":")[:2])
    except ValueError:
        h, m = 7, 30
    if (now.hour, now.minute) < (h, m):
        return False
    # Don't send a 7:30 digest at 4pm because the server was off all morning.
    if now.hour * 60 + now.minute > h * 60 + m + 180:
        return False
    return user.digest_sent_on != now.date()
