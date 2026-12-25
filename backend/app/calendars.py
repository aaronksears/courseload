"""Google Calendar and other calendar links (iCal), shown next to classes in the planner.

Events are read-only copies: each refresh replaces a calendar's events with what its
link has now. Repeating events are expanded into one row per date.
"""
import datetime
import re
from collections import Counter
from zoneinfo import ZoneInfo

from dateutil.rrule import rrulestr
from sqlalchemy.orm import Session

from . import digest, models
from .sync import APP_TZ, SyncError, _http_get, _ics_text, normalize_url

DAYS_BACK, DAYS_AHEAD = 90, 400
WEEKDAYS = ("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")
MAX_BYTES = 10 * 1024 * 1024
MAX_EVENTS = 5000  # per calendar
WRONG_LINK = ("That link isn't a calendar feed. In Google Calendar on a computer, open the calendar's settings and "
              "copy \"Secret address in iCal format\". It ends in .ics.")


def _events(text: str):
    """Each VEVENT as {NAME: [(params, value), ...]}, leaving out anything nested in it, such as alarms."""
    lines = []
    for raw in re.split(r"\r\n|\n|\r", text):
        if raw[:1] in (" ", "\t") and lines:
            lines[-1].append(raw[1:])
        else:
            lines.append([raw])
    cur, nested = None, 0
    for line in ("".join(parts) for parts in lines):
        if line == "BEGIN:VEVENT":
            cur, nested = {}, 0
        elif line == "END:VEVENT":
            if cur is not None:
                yield cur
            cur = None
        elif cur is None:
            continue
        elif line.startswith("BEGIN:"):
            nested += 1
        elif line.startswith("END:"):
            nested -= 1
        elif not nested:
            # The value starts at the first colon outside quotes (a parameter can hold a quoted one).
            m = re.match(r'([A-Za-z0-9-]+)((?:;[^=;:]+=(?:"[^"]*"|[^";:]*))*):(.*)$', line, re.S)
            if m:
                params = {k.upper(): v.strip('"') for k, v in re.findall(r';([^=;:]+)=("[^"]*"|[^";:]*)', m.group(2))}
                cur.setdefault(m.group(1).upper(), []).append((params, m.group(3).strip()))


def _zone(params: dict) -> ZoneInfo:
    try:
        return ZoneInfo(params["TZID"])
    except Exception:  # no zone, or a name only that calendar app knows
        return APP_TZ


def _when(params: dict, value: str):
    """A date for all-day events, else a datetime with its time zone."""
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", value):
        return datetime.datetime.strptime(value[:8], "%Y%m%d").date()
    dt = datetime.datetime.strptime(value.rstrip("Z")[:15], "%Y%m%dT%H%M%S")
    return dt.replace(tzinfo=datetime.timezone.utc if value.endswith("Z") else _zone(params))


def _duration(value: str) -> datetime.timedelta:
    m = re.fullmatch(r"([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?", value)
    if not m or m.group(1) == "-":
        return datetime.timedelta()
    w, d, h, mi, s = (int(x or 0) for x in m.groups()[1:])
    return datetime.timedelta(weeks=w, days=d, hours=h, minutes=mi, seconds=s)


def _naive(t, zone) -> datetime.datetime:
    """Wall-clock time in the event's own zone, so a 10:00 class stays at 10:00 when the clocks change."""
    if not isinstance(t, datetime.datetime):
        return datetime.datetime.combine(t, datetime.time())
    return t.astimezone(zone).replace(tzinfo=None)


def _instant(t):
    """The same moment compares equal whichever time zone it was written in."""
    return t.astimezone(datetime.timezone.utc) if isinstance(t, datetime.datetime) else t


def _starts(ev: dict, start, zone, lo: datetime.datetime, hi: datetime.datetime) -> list:
    """The wall-clock start of every date this event falls on between lo and hi."""
    first = _naive(start, zone)
    out = set()
    rule = ev.get("RRULE", [({}, "")])[0][1]
    if not rule:
        out.add(first)
    elif not re.search(r"FREQ=(SECONDLY|MINUTELY|HOURLY)", rule, re.I):
        parts = [p for p in rule.split(";") if p]
        for i, p in enumerate(parts):
            if p.upper().startswith("UNTIL="):  # rules are expanded in wall-clock time, so the end has to be too
                until = p[6:]
                t = _when({}, until)
                if isinstance(t, datetime.datetime):
                    t = _naive(t, zone) if until.endswith("Z") else t.replace(tzinfo=None)
                else:
                    t = datetime.datetime.combine(t, datetime.time(23, 59, 59))
                parts[i] = "UNTIL=" + t.strftime("%Y%m%dT%H%M%S")
        out.update(rrulestr(";".join(parts), dtstart=first).between(lo, hi, inc=True))
        out.add(first)  # the first date always counts, even when it doesn't fit the rule
    for name, change in (("RDATE", out.add), ("EXDATE", out.discard)):
        for params, value in ev.get(name, []):
            for one in value.split(","):
                if params.get("VALUE") != "PERIOD":
                    change(_naive(_when(params, one), zone))
    return sorted(t for t in out if lo <= t <= hi)


def _one(ev: dict, name: str) -> str:
    return ev.get(name, [({}, "")])[0][1]


def expand(text: str, first: datetime.date, last: datetime.date) -> list[dict]:
    """Every event in the feed that touches first..last, one per date it falls on, in local time."""
    if "BEGIN:VCALENDAR" not in text:
        raise SyncError(WRONG_LINK)
    parsed = []
    for ev in _events(text):
        try:
            start = _when(*ev["DTSTART"][0])
            zone = _zone(ev["DTSTART"][0][0]) if "TZID" in ev["DTSTART"][0][0] else APP_TZ
            if "DTEND" in ev:
                length = _naive(_when(*ev["DTEND"][0]), zone) - _naive(start, zone)
            elif "DURATION" in ev:
                length = _duration(_one(ev, "DURATION"))
            else:
                length = datetime.timedelta(0 if isinstance(start, datetime.datetime) else 1)
            moved = _instant(_when(*ev["RECURRENCE-ID"][0])) if "RECURRENCE-ID" in ev else None
        except (KeyError, ValueError):
            continue  # one unreadable event shouldn't hide the rest
        parsed.append((ev, start, zone, max(length, datetime.timedelta()), moved))
    # Dates of a repeating event that were changed or cancelled on their own.
    replaced = {(_one(ev, "UID"), moved) for ev, _, _, _, moved in parsed if moved is not None}

    out = []
    for ev, start, zone, length, moved in parsed:
        if _one(ev, "STATUS").upper() == "CANCELLED":
            continue
        all_day = not isinstance(start, datetime.datetime)
        lo = datetime.datetime.combine(first, datetime.time()) - length - datetime.timedelta(days=1)
        hi = datetime.datetime.combine(last, datetime.time()) + datetime.timedelta(days=2)
        try:
            starts = [_naive(start, zone)] if moved is not None else _starts(ev, start, zone, lo, hi)
        except (ValueError, TypeError):
            starts = [_naive(start, zone)]  # a rule we can't read: at least show the first date
        uid = _one(ev, "UID") or f"{_one(ev, 'SUMMARY')}|{_one(ev, 'DTSTART')}"
        for s in starts:
            if moved is None and (uid, s.date() if all_day else _instant(s.replace(tzinfo=zone))) in replaced:
                continue
            e = s + length
            if all_day:
                e = max(s, e - datetime.timedelta(days=1))  # iCal ends all-day events on the morning after
            else:
                s, e = (t.replace(tzinfo=zone).astimezone(APP_TZ) for t in (s, e))
            if e.date() < first or s.date() > last:
                continue
            out.append({
                "uid": uid, "title": _ics_text(_one(ev, "SUMMARY"))[:300] or "Untitled event",
                "place": _ics_text(_one(ev, "LOCATION"))[:300],
                "start_date": s.date(), "start_time": "" if all_day else s.strftime("%H:%M"),
                "end_date": e.date(), "end_time": "" if all_day else e.strftime("%H:%M"),
                "private": _one(ev, "CLASS").upper() in ("PRIVATE", "CONFIDENTIAL"),
                "busy": _one(ev, "TRANSP").upper() != "TRANSPARENT",
            })
    out.sort(key=lambda x: (x["start_date"], x["start_time"]))
    return out


def series_key(uid: str) -> str:
    """The same for every date of a repeating event. Google gives the later part a new id
    ("abc_R20270301T160000@google.com") when someone changes "this and following events", and a date
    that was split off can have one too ("abc_20270106T210000Z@google.com")."""
    uid = re.sub(r"_R\d{8}(T\d{6}Z?)?(?=@|$)", "", uid or "")
    return re.sub(r"_\d{8}(T\d{6}Z)?(?=@google\.com$)", "", uid)


def hidden(db: Session, *owners: str) -> set:
    """The repeating events these people hid. It counts in all of a person's calendars: an event they
    were invited to can be in several, with the same id in each."""
    return {series_key(s) for (s,) in db.query(models.HiddenSeries.series).join(
        models.Calendar, models.Calendar.id == models.HiddenSeries.calendar_id).filter(models.Calendar.owner_id.in_(owners))}


def hides(db: Session, *owners: str):
    """A test for whether an event is hidden. Besides a hidden series' own dates, it covers separate
    copies of one: a single event with the same title and times, which has an id of its own."""
    off = hidden(db, *owners)
    if not off:
        return lambda ev: False
    e = models.CalendarEvent
    dates, copies = Counter(), set()
    for cid, uid, title, start, end in db.query(e.calendar_id, e.uid, e.title, e.start_time, e.end_time).filter(e.owner_id.in_(owners)):
        key = series_key(uid)
        dates[cid, key] += 1
        if key in off:
            copies.add((_plain(title), start, end))

    def test(ev) -> bool:
        key = series_key(ev.uid)
        # Two or more dates make it a series, with its own place in the list to hide it from.
        return key in off or (dates[ev.calendar_id, key] < 2 and (_plain(ev.title), ev.start_time, ev.end_time) in copies)
    return test


def _plain(title: str) -> str:
    return " ".join((title or "").split()).casefold()


def series(db: Session, cal: models.Calendar) -> list[dict]:
    """A calendar's repeating events, the ones at the same time as a class first."""
    today = datetime.datetime.now(APP_TZ).date()
    off = hidden(db, cal.owner_id)
    groups: dict[str, list] = {}
    for e in db.query(models.CalendarEvent).filter(models.CalendarEvent.calendar_id == cal.id).order_by(
            models.CalendarEvent.start_date, models.CalendarEvent.start_time):
        groups.setdefault(series_key(e.uid), []).append(e)
    classes = [(c, digest.meeting_weekdays(c.meeting_days)) for c in db.query(models.ClassModel).filter(
        models.ClassModel.owner_id == cal.owner_id, models.ClassModel.archived.isnot(True)) if c.start_time]
    out = []
    for key, dates in groups.items():
        if len(dates) < 2 and key not in off:
            continue
        ahead = [e for e in dates if e.end_date >= today]
        if not ahead and key not in off:
            continue  # over: nothing left to hide
        now = ahead or dates
        start, end = Counter((e.start_time, e.end_time) for e in now).most_common(1)[0][0]
        days = {e.start_date.weekday() for e in now}
        # Every week or so: name the days. Monthly and yearly ones land on any day, so give the next date.
        gap = (now[-1].start_date - now[0].start_date).days / max(1, len(now) - 1)
        often = len(now) > 1 and gap * len(days) <= 15
        when = (", ".join(WEEKDAYS[d] for d in sorted(days, key=lambda d: (d + 1) % 7)) if often and len(days) < 7
                else "Every day" if often else "Next " + now[0].start_date.strftime("%b ") + str(now[0].start_date.day) if ahead
                else "No dates left")
        if start:
            when += f" · {digest.clock(start)}" + (f" to {digest.clock(end)}" if end and end != start else "")
        same = next((c.name for c, on in classes if start and often and days <= on
                     and abs(_minutes(c.start_time) - _minutes(start)) <= 10), "")
        out.append({"key": key, "title": now[0].title, "when": when, "same_as": same, "hidden": key in off})
    return sorted(out, key=lambda s: (not s["same_as"], s["title"].lower(), s["when"]))


def _minutes(hhmm: str) -> int:
    h, m = hhmm.split(":")[:2]
    return int(h) * 60 + int(m)


def fetch(url: str) -> list[dict]:
    body, _ = _http_get(normalize_url(url), site="the calendar", limit=MAX_BYTES)
    today = datetime.datetime.now(APP_TZ).date()
    events = expand(body.decode("utf-8", "replace"), today - datetime.timedelta(days=DAYS_BACK),
                    today + datetime.timedelta(days=DAYS_AHEAD))
    if len(events) > MAX_EVENTS:  # keep the ones nearest today
        events = sorted(events, key=lambda e: abs((e["start_date"] - today).days))[:MAX_EVENTS]
    return events


def refresh(db: Session, cal: models.Calendar) -> bool:
    """Replace this calendar's events with what its link has now. If that fails, the old ones stay."""
    try:
        events = fetch(cal.url)
        error = ""
    except SyncError as e:
        error = str(e)
    except Exception as e:  # unexpected: keep the app running
        error = f"Couldn't read that calendar ({type(e).__name__})."
    if not error:
        db.query(models.CalendarEvent).filter(models.CalendarEvent.calendar_id == cal.id).delete()
        db.bulk_save_objects([models.CalendarEvent(calendar_id=cal.id, owner_id=cal.owner_id, **e) for e in events])
        cal.last_synced_at = datetime.datetime.utcnow()
    cal.error = error
    db.commit()
    return not error


def refresh_all(db: Session, owner_id: str | None = None) -> None:
    q = db.query(models.Calendar.id)
    if owner_id:
        q = q.filter(models.Calendar.owner_id == owner_id)
    for (cid,) in q.all():
        cal = db.get(models.Calendar, cid)  # it may have been removed while another one was loading
        if cal:
            refresh(db, cal)
