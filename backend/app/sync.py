"""Pull assignments from Canvas and BYU Learning Suite.

Three kinds of sources:
  * canvas_feed          - Canvas "Calendar Feed" (.ics) link. One feed covers every course.
  * learning_suite_feed  - Learning Suite "Get iCalendar Feed" link. One feed per course.
  * canvas_api           - Canvas base URL + personal access token. Adds points and submitted status.

Every synced assignment gets an external_uid so later syncs update it instead of
duplicating it. Syncing only ever changes the "school" fields (title, due date,
points, description). Your status, progress and planner dates are left alone,
except that a planner date that was never moved follows a changed due date, and
an assignment Canvas reports as submitted is marked done.
"""
import datetime
import html
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request
from zoneinfo import ZoneInfo

from sqlalchemy.orm import Session

from . import models

APP_TZ = ZoneInfo(os.environ.get("APP_TIMEZONE", "America/Denver"))
HTTP_TIMEOUT = 25
USER_AGENT = "HomeworkTracker/1.0 (personal sync)"

KINDS = {"canvas_feed", "learning_suite_feed", "canvas_api"}
CLASS_COLORS = ["#c2410c", "#0f766e", "#a16207", "#7c3aed", "#be185d", "#15803d", "#1d4ed8", "#b45309"]


class SyncError(Exception):
    pass


# ---------------------------------------------------------------- HTTP

def normalize_url(url: str) -> str:
    url = (url or "").strip()
    if url.lower().startswith("webcal://"):
        url = "https://" + url[len("webcal://"):]
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in ("https", "http") or not parsed.netloc:
        raise SyncError("That doesn't look like a web link. Paste the full https:// link.")
    return url


def _http_get(url: str, token: str = ""):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "*/*"})
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(req, timeout=HTTP_TIMEOUT) as resp:
            return resp.read(), resp.headers
    except urllib.error.HTTPError as e:
        if e.code in (401, 403):
            raise SyncError("The school site refused access (it may have expired). Get a fresh link or token.")
        if e.code == 404:
            raise SyncError("The link wasn't found (404). Copy it again from the school site.")
        raise SyncError(f"The school site returned an error ({e.code}).")
    except (urllib.error.URLError, TimeoutError) as e:
        raise SyncError(f"Couldn't reach the school site ({getattr(e, 'reason', e)}).")


# ---------------------------------------------------------------- iCalendar

def parse_ics(text: str):
    """Minimal RFC 5545 reader: returns a list of VEVENT dicts {NAME: (params, value)}."""
    lines = []
    for raw in text.replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if raw[:1] in (" ", "\t") and lines:
            lines[-1] += raw[1:]
        else:
            lines.append(raw)
    events, cur = [], None
    for line in lines:
        if line == "BEGIN:VEVENT":
            cur = {}
        elif line == "END:VEVENT":
            if cur is not None:
                events.append(cur)
            cur = None
        elif cur is not None and ":" in line:
            head, value = line.split(":", 1)
            parts = head.split(";")
            params = {}
            for p in parts[1:]:
                if "=" in p:
                    k, v = p.split("=", 1)
                    params[k.upper()] = v.strip('"')
            cur.setdefault(parts[0].upper(), (params, value))
    return events


def _ics_text(value: str) -> str:
    return (value.replace("\\n", "\n").replace("\\N", "\n").replace("\\,", ",")
            .replace("\\;", ";").replace("\\\\", "\\").strip())


def _ics_datetime(params, value):
    """Return (local date, 'HH:MM' or '')."""
    value = value.strip()
    if params.get("VALUE") == "DATE" or re.fullmatch(r"\d{8}", value):
        return datetime.datetime.strptime(value[:8], "%Y%m%d").date(), ""
    utc = value.endswith("Z")
    dt = datetime.datetime.strptime(value.rstrip("Z")[:15], "%Y%m%dT%H%M%S")
    if utc:
        dt = dt.replace(tzinfo=datetime.timezone.utc).astimezone(APP_TZ)
    elif "TZID" in params:
        try:
            dt = dt.replace(tzinfo=ZoneInfo(params["TZID"])).astimezone(APP_TZ)
        except Exception:
            pass
    return dt.date(), dt.strftime("%H:%M")


# ---------------------------------------------------------------- helpers

def guess_type(title: str) -> str:
    t = title.lower()
    if re.search(r"\b(exam|midterm|final|test)\b", t):
        return "exam"
    if re.search(r"\bquiz", t):
        return "quiz"
    if re.search(r"\b(read|reading|chapter|ch\.)\b", t):
        return "reading"
    if re.search(r"\b(project|paper|essay|presentation|lab report)\b", t):
        return "project"
    return "homework"


TERM_RE = re.compile(r"\b(winter|spring|summer|fall)\s*(?:semester|term)?\s*'?(20\d\d|\d\d)\b", re.I)


def guess_term(*texts) -> str:
    """'CS 142-001 Winter 2027' -> 'Winter 2027'."""
    for t in texts:
        m = TERM_RE.search(t or "")
        if m:
            year = m.group(2)
            return f"{m.group(1).title()} {'20' + year if len(year) == 2 else year}"
    return ""


def strip_html(s: str, limit: int = 2000) -> str:
    s = re.sub(r"<(br|/p|/div|/li)\s*/?>", "\n", s or "", flags=re.I)
    s = html.unescape(re.sub(r"<[^>]+>", "", s))
    s = re.sub(r"\n{3,}", "\n\n", s).strip()
    return s[:limit]


class ClassFinder:
    """Matches a course name from Canvas to one of the user's classes, creating one if needed."""

    def __init__(self, db: Session, user_id: str):
        self.db, self.user_id = db, user_id
        # Archived classes (past semesters) are never matched, so next semester's
        # course gets its own class even if the course number is the same.
        self.classes = db.query(models.ClassModel).filter(
            models.ClassModel.owner_id == user_id, models.ClassModel.archived.isnot(True)
        ).all()
        self.created = []
        self.term = ""  # set per course when Canvas tells us the term

    @staticmethod
    def _norm(s):
        return re.sub(r"[^a-z0-9]", "", (s or "").lower())

    def find(self, *names):
        names = [n for n in names if n and n.strip()]
        for n in names:
            nn = self._norm(n)
            for c in self.classes:
                if nn and nn in {self._norm(c.name), self._norm(c.class_number),
                                 self._norm(f"{c.class_number} {c.name}")}:
                    return c
        # looser: the class number appears inside the course name (e.g. "CS 142" in "CS 142-001 Winter 2027")
        for n in names:
            nn = self._norm(n)
            for c in self.classes:
                cn = self._norm(c.class_number)
                if cn and len(cn) >= 4 and cn in nn:
                    return c
        if not names:
            return None
        c = models.ClassModel(owner_id=self.user_id, name=names[0].strip(), term=self.term or guess_term(*names),
                              color=CLASS_COLORS[len(self.classes) % len(CLASS_COLORS)])
        self.db.add(c)
        self.db.flush()
        self.classes.append(c)
        self.created.append(c.name)
        return c


class Upserter:
    def __init__(self, db: Session, user_id: str, source_name: str):
        self.db, self.user_id, self.source_name = db, user_id, source_name
        rows = db.query(models.Assignment).filter(models.Assignment.owner_id == user_id).all()
        self.by_uid = {a.external_uid: a for a in rows if a.external_uid}
        self.by_key = {(a.class_id, a.title.strip().lower(), a.due_date): a for a in rows if not a.external_uid}
        self.added = self.updated = 0

    def upsert(self, *, uid, klass, title, due_date, due_time="", description="", points="", url="", submitted=False):
        a = self.by_uid.get(uid)
        if a is None:
            # Adopt a matching assignment that was typed in or imported by CSV, instead of duplicating it.
            a = self.by_key.pop((klass.id, title.strip().lower(), due_date), None)
            if a is not None:
                a.external_uid, a.external_source = uid, self.source_name
                self.by_uid[uid] = a
        if a is None:
            a = models.Assignment(
                class_id=klass.id, owner_id=self.user_id, title=title, type=guess_type(title),
                description=description, due_date=due_date, due_time=due_time, scheduled_date=due_date,
                points=points, external_source=self.source_name, external_uid=uid, external_url=url,
                status="done" if submitted else "not_started", progress=100 if submitted else 0,
            )
            self.db.add(a)
            self.by_uid[uid] = a
            self.added += 1
            return
        changed = False
        if a.due_date != due_date:
            if a.scheduled_date in (None, a.due_date) and not a.preferred_date:
                a.scheduled_date = due_date
            a.due_date = due_date
            changed = True
        for field, val in (("title", title), ("due_time", due_time), ("external_url", url)):
            if val and getattr(a, field) != val:
                setattr(a, field, val)
                changed = True
        for field, val in (("description", description), ("points", points)):
            if val and not getattr(a, field):  # fill in, never overwrite your own notes
                setattr(a, field, val)
                changed = True
        if submitted and a.status != "done":
            a.status, a.progress = "done", 100
            changed = True
        if changed:
            self.updated += 1


# ---------------------------------------------------------------- source runners

CANVAS_BRACKET = re.compile(r"^(.*?)\s*\[([^\[\]]+)\]\s*$")


def _sync_canvas_feed(src, db, up, finder):
    body, _ = _http_get(normalize_url(src.url))
    text = body.decode("utf-8", "replace")
    if "BEGIN:VCALENDAR" not in text:
        raise SyncError("That link didn't return a calendar. Use the Calendar Feed link from Canvas.")
    for ev in parse_ics(text):
        uid = ev.get("UID", ({}, ""))[1].strip()
        m = re.search(r"assignment-(\d+)", uid)
        if not m:
            continue  # calendar events (office hours, class meetings), not assignments
        summary = _ics_text(ev.get("SUMMARY", ({}, ""))[1])
        bm = CANVAS_BRACKET.match(summary)
        title, course = (bm.group(1), bm.group(2)) if bm else (summary, "")
        if "DTSTART" not in ev or not title:
            continue
        due_date, due_time = _ics_datetime(*ev["DTSTART"])
        klass = finder.find(course) or finder.find(src.label or "Canvas")
        up.upsert(uid=f"canvas:assignment:{m.group(1)}", klass=klass, title=title.strip(),
                  due_date=due_date, due_time=due_time,
                  description=strip_html(_ics_text(ev.get("DESCRIPTION", ({}, ""))[1])),
                  url=ev.get("URL", ({}, ""))[1].strip())


def _sync_learning_suite_feed(src, db, up, finder):
    body, _ = _http_get(normalize_url(src.url))
    text = body.decode("utf-8", "replace")
    if "BEGIN:VCALENDAR" not in text:
        raise SyncError("That link didn't return a calendar. Use the Get iCalendar Feed link from the course Schedule tab.")
    klass = None
    if src.class_id:
        klass = db.query(models.ClassModel).filter(models.ClassModel.id == src.class_id,
                                                   models.ClassModel.owner_id == src.owner_id).first()
    if klass is None:
        cal_name = re.search(r"^X-WR-CALNAME:(.*)$", text, re.M)
        klass = finder.find(src.label, _ics_text(cal_name.group(1)) if cal_name else "", "Learning Suite course")
    for ev in parse_ics(text):
        summary = _ics_text(ev.get("SUMMARY", ({}, ""))[1])
        if not summary or "DTSTART" not in ev:
            continue
        uid = ev.get("UID", ({}, ""))[1].strip() or f"{summary}|{ev['DTSTART'][1]}"
        due_date, due_time = _ics_datetime(*ev["DTSTART"])
        up.upsert(uid=f"ls:{src.id}:{uid}", klass=klass, title=summary, due_date=due_date, due_time=due_time,
                  description=strip_html(_ics_text(ev.get("DESCRIPTION", ({}, ""))[1])),
                  url=ev.get("URL", ({}, ""))[1].strip())


def _canvas_paged(base, path, token):
    url = f"{base}{path}"
    out = []
    for _ in range(50):  # safety cap
        body, headers = _http_get(url, token)
        try:
            out.extend(json.loads(body))
        except ValueError:
            raise SyncError("Canvas returned something unexpected. Check the Canvas address.")
        nxt = re.search(r'<([^>]+)>;\s*rel="next"', headers.get("Link", "") or "")
        if not nxt:
            break
        url = nxt.group(1)
    return out


def _sync_canvas_api(src, db, up, finder):
    if not src.token:
        raise SyncError("Add your Canvas access token.")
    p = urllib.parse.urlparse(normalize_url(src.url))
    base = f"{p.scheme}://{p.netloc}"
    courses = _canvas_paged(base, "/api/v1/courses?enrollment_state=active&include[]=term&per_page=100", src.token)
    for course in courses:
        if not isinstance(course, dict) or not course.get("id") or course.get("access_restricted_by_date"):
            continue
        term_name = (course.get("term") or {}).get("name", "")
        finder.term = guess_term(term_name) or ("" if term_name.lower().startswith("default") else term_name)
        klass = finder.find(course.get("course_code", ""), course.get("name", ""))
        finder.term = ""
        assignments = _canvas_paged(
            base, f"/api/v1/courses/{course['id']}/assignments?include[]=submission&per_page=100", src.token)
        for a in assignments:
            if not a.get("due_at") or not a.get("published", True):
                continue
            due = datetime.datetime.fromisoformat(a["due_at"].replace("Z", "+00:00")).astimezone(APP_TZ)
            sub = a.get("submission") or {}
            submitted = bool(sub.get("submitted_at")) or sub.get("workflow_state") in ("submitted", "graded", "pending_review")
            pts = a.get("points_possible")
            up.upsert(uid=f"canvas:assignment:{a['id']}", klass=klass, title=a.get("name", "").strip() or "Untitled",
                      due_date=due.date(), due_time=due.strftime("%H:%M"),
                      description=strip_html(a.get("description") or ""),
                      points=("" if pts in (None, 0) else f"{pts:g}"),
                      url=a.get("html_url", ""), submitted=submitted)


RUNNERS = {
    "canvas_feed": ("canvas", _sync_canvas_feed),
    "learning_suite_feed": ("learning_suite", _sync_learning_suite_feed),
    "canvas_api": ("canvas", _sync_canvas_api),
}


def run_source(db: Session, src: models.SyncSource) -> dict:
    source_name, runner = RUNNERS[src.kind]
    up = Upserter(db, src.owner_id, source_name)
    finder = ClassFinder(db, src.owner_id)
    try:
        runner(src, db, up, finder)
    except SyncError as e:
        db.rollback()
        src.last_status = f"Error: {e}"
        src.last_synced_at = datetime.datetime.utcnow()
        db.commit()
        return {"ok": False, "error": str(e)}
    except Exception as e:  # unexpected - keep the app running
        db.rollback()
        src.last_status = f"Error: sync failed ({type(e).__name__})."
        src.last_synced_at = datetime.datetime.utcnow()
        db.commit()
        return {"ok": False, "error": src.last_status[7:]}
    parts = [f"{up.added} new", f"{up.updated} updated"]
    if finder.created:
        parts.append("new classes: " + ", ".join(finder.created))
    src.last_status = "OK: " + ", ".join(parts)
    src.last_synced_at = datetime.datetime.utcnow()
    db.commit()
    return {"ok": True, "added": up.added, "updated": up.updated, "classes_created": finder.created}


def run_all(db: Session, owner_id: str | None = None) -> list:
    q = db.query(models.SyncSource).filter(models.SyncSource.enabled == True)  # noqa: E712
    if owner_id:
        q = q.filter(models.SyncSource.owner_id == owner_id)
    return [dict(id=s.id, **run_source(db, s)) for s in q.all()]
