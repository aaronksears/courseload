"""One person's schedule by day: classes, calendar events, planned times and work.

This is the only place that decides what family sees of each other. For someone else's
schedule it returns titles, times and places of the parts they turned on, and never ids,
notes, points, progress or finished work.
"""
import datetime
import hashlib

from sqlalchemy.orm import Session

from . import calendars, digest, models

VIEWS = ("day", "week")


def shares(user: models.User) -> dict:
    return {"classes": bool(user.share_classes), "week": bool(user.share_week), "day": bool(user.share_day)}


def _place(c: models.ClassModel) -> str:
    return " ".join(x for x in (c.location, c.room) if x)


def events(db: Session, user: models.User, start: datetime.date, end: datetime.date, mine: bool = True,
           viewer: models.User | None = None) -> dict:
    """Calendar events by day. One that runs past midnight is on each day it touches, cut at midnight.
    Leaves out repeating events that this person, or the one looking, has hidden."""
    e, c = models.CalendarEvent, models.Calendar
    q = db.query(e, c).join(c, c.id == e.calendar_id).filter(e.owner_id == user.id, e.start_date <= end, e.end_date >= start)
    if not mine:
        q = q.filter(c.shared.is_(True))
    out = {}
    off = calendars.hidden(db, user.id, (viewer or user).id)
    for ev, cal in q.order_by(e.start_date, e.start_time, e.title):
        if calendars.series_key(ev.uid) in off:
            continue
        hidden = ev.private and not mine
        all_day = not ev.start_time
        day = max(ev.start_date, start)
        while day <= min(ev.end_date, end):
            starts, ends = ev.start_date == day, ev.end_date == day
            last_minute = not all_day and ends and not starts and ev.end_time == "00:00"
            if not last_minute:  # ending at midnight doesn't put it on the next day
                out.setdefault(day, []).append({
                    # The same event on two people's calendars gets the same key.
                    "key": hashlib.sha256(f"{ev.uid}|{ev.start_date}|{ev.start_time}".encode()).hexdigest()[:16],
                    "title": "Busy" if hidden else ev.title, "place": "" if hidden else ev.place,
                    "calendar": cal.name, "color": cal.color, "all_day": all_day, "busy": ev.busy,
                    "start": "" if all_day else ev.start_time if starts else "00:00",
                    "end": "" if all_day else ev.end_time if ends else "24:00",
                })
            day += datetime.timedelta(days=1)
    return out


def build(db: Session, user: models.User, view: str, start: datetime.date, end: datetime.date, mine: bool,
          viewer: models.User | None = None) -> dict:
    on = {"classes": True, "week": True, "day": True} if mine else shares(user)
    show_all, show_classes = on[view], on["classes"] or on[view]
    classes = {c.id: c for c in db.query(models.ClassModel).filter(
        models.ClassModel.owner_id == user.id, models.ClassModel.archived.isnot(True))}
    terms = {t.name: t for t in db.query(models.Term).filter(models.Term.owner_id == user.id)}
    days = [start + datetime.timedelta(days=i) for i in range((end - start).days + 1)]
    out = {d: {"date": d.isoformat(), "meetings": [], "events": [], "blocks": [], "work": []} for d in days}

    if show_classes:
        for d in days:
            out[d]["meetings"] = sorted(
                ({"title": c.name, "color": c.color, "place": _place(c), "start": c.start_time, "end": c.end_time}
                 for c in classes.values()
                 if c.start_time and c.end_time and c.end_time > c.start_time
                 and d.weekday() in digest.meeting_weekdays(c.meeting_days) and not digest._day_off(terms.get(c.term), d)),
                key=lambda m: m["start"])
    if show_all:
        for d, found in events(db, user, start, end, mine, viewer).items():
            out[d]["events"] = found
        work = {a.id: a for a in db.query(models.Assignment).filter(
            models.Assignment.owner_id == user.id, models.Assignment.class_id.in_(classes))}

        def entry(a, due: bool) -> dict:
            c = classes[a.class_id]
            return {"title": a.title, "class": c.name, "color": c.color, "type": a.type, "due": due,
                    "due_date": a.due_date.isoformat(), "due_time": a.due_time or ""}

        for a in sorted(work.values(), key=lambda a: (a.due_date, a.due_time or "99:99", a.title.lower())):
            if a.status == "done":
                continue
            planned = a.scheduled_date or a.preferred_date or a.due_date  # same as the weekly planner
            for d in {planned, a.due_date} & out.keys():
                out[d]["work"].append(entry(a, d == a.due_date))
        if view == "day":
            for b in db.query(models.WorkBlock).filter(
                models.WorkBlock.owner_id == user.id, models.WorkBlock.date >= start, models.WorkBlock.date <= end,
            ).order_by(models.WorkBlock.start):
                a = work.get(b.assignment_id) if b.assignment_id else None
                if b.assignment_id and not a:
                    continue  # for a class that's been archived
                out[b.date]["blocks"].append({
                    "title": a.title if a else b.title, "class": classes[a.class_id].name if a else "",
                    "color": classes[a.class_id].color if a else "", "start": b.start, "minutes": b.minutes})
    return {
        "person": {"id": user.id, "name": user.name}, "shares": on, "days": list(out.values()),
        "classes": [{"name": c.name, "color": c.color, "days": c.meeting_days or "", "start": c.start_time or "",
                     "end": c.end_time or "", "place": _place(c), "term": c.term or ""}
                    for c in sorted(classes.values(), key=lambda c: (c.start_time or "99", c.name))] if on["classes"] else [],
    }
