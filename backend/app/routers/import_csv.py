"""CSV (spreadsheet) import for assignments.

Two ways to import:
  * POST /api/import/class/{class_id}/csv  - every row goes into that class.
  * POST /api/import/csv                   - each row names its class in a "class"
                                             column; unknown classes are created.
  * GET  /api/import/csv-template          - downloadable starter spreadsheet.

Header names are matched loosely (case, spaces and a few aliases), and dates
accept the formats Excel / Google Sheets / Numbers usually export. Rows that
match an existing assignment (same class, title and due date) are skipped, so
re-importing an updated spreadsheet only adds the new rows.
"""
import csv
import datetime
import io
import re

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from fastapi.responses import Response
from sqlalchemy.orm import Session

from .. import models, auth, notes
from ..database import get_db
from .classes import get_owned_class

router = APIRouter(prefix="/api/import", tags=["import"])

ALLOWED_TYPES = {"homework", "reading", "exam", "project", "quiz", "other"}
TYPE_ALIASES = {
    "hw": "homework", "assignment": "homework", "problem set": "homework", "pset": "homework",
    "read": "reading", "readings": "reading",
    "test": "exam", "midterm": "exam", "final": "exam",
    "paper": "project", "essay": "project", "lab": "project",
}
STATUS_ALIASES = {
    "": "not_started", "not started": "not_started", "not_started": "not_started", "todo": "not_started", "to do": "not_started",
    "in progress": "in_progress", "in_progress": "in_progress", "started": "in_progress", "doing": "in_progress",
    "done": "done", "complete": "done", "completed": "done", "finished": "done",
}

# canonical field -> accepted header spellings (already normalized)
HEADER_ALIASES = {
    "class": {"class", "course", "class name", "course name", "subject"},
    "title": {"title", "name", "assignment", "assignment name", "task"},
    "type": {"type", "category", "kind"},
    "due_date": {"due date", "due", "date", "deadline"},
    "due_time": {"due time", "time"},
    "preferred_date": {"preferred date", "preferred due date", "do date", "work date", "planned date", "plan date"},
    "points": {"points", "pts", "point value", "worth"},
    "description": {"description", "notes", "details", "note"},
    "status": {"status"},
    "progress": {"progress", "percent", "percent complete", "progress %", "% complete"},
}

TEMPLATE_HEADERS = ["class", "title", "type", "due_date", "due_time", "preferred_date", "points", "description"]
TEMPLATE_ROWS = [
    ["Intro to Psychology", "Chapter 3 reading", "reading", "2027-01-12", "", "2027-01-10", "", "Pages 60-92"],
    ["Intro to Psychology", "Quiz 1", "quiz", "2027-01-14", "11:59 PM", "", "20", "Covers chapters 1-3"],
    ["Calculus 1", "Problem set 2", "homework", "1/16/2027", "23:59", "1/14/2027", "50", ""],
    ["Calculus 1", "Midterm exam", "exam", "2027-02-20", "9:00 AM", "", "100", "Testing center"],
]

DATE_FORMATS = ("%Y-%m-%d", "%m/%d/%Y", "%m/%d/%y", "%Y/%m/%d", "%m-%d-%Y", "%b %d %Y", "%B %d %Y", "%d %b %Y", "%a %b %d %Y")


def _norm_header(h: str) -> str:
    h = (h or "").strip().lower().replace("_", " ").replace("-", " ")
    return re.sub(r"\s+", " ", h)


def _map_headers(fieldnames):
    mapping = {}
    for raw in fieldnames or []:
        n = _norm_header(raw)
        for field, aliases in HEADER_ALIASES.items():
            if n in aliases and field not in mapping:
                mapping[field] = raw
                break
    return mapping


def parse_date(value: str):
    """Return a date, or raise ValueError."""
    v = (value or "").strip()
    if not v:
        return None
    v = re.sub(r",", "", v)
    v = v.split("T")[0] if re.match(r"^\d{4}-\d{2}-\d{2}T", v) else v
    v = re.sub(r"\s+\d{1,2}:\d{2}(:\d{2})?\s*([AaPp][Mm])?$", "", v)  # drop trailing time
    for fmt in DATE_FORMATS:
        try:
            return datetime.datetime.strptime(v, fmt).date()
        except ValueError:
            continue
    raise ValueError(value)


def parse_time(value: str) -> str:
    """Return 'HH:MM' (24h) or '' . Raises ValueError for garbage."""
    v = (value or "").strip().lower().replace(".", "")
    if not v:
        return ""
    if v in {"noon"}:
        return "12:00"
    if v in {"midnight"}:
        return "23:59"
    m = re.match(r"^(\d{1,2})(?::(\d{2}))?(?::\d{2})?\s*(am|pm|a|p)?$", v)
    if not m:
        raise ValueError(value)
    hour, minute, ampm = int(m.group(1)), int(m.group(2) or 0), m.group(3)
    if ampm:
        if not 1 <= hour <= 12:
            raise ValueError(value)
        if ampm.startswith("p") and hour != 12:
            hour += 12
        if ampm.startswith("a") and hour == 12:
            hour = 0
    if not (0 <= hour <= 23 and 0 <= minute <= 59):
        raise ValueError(value)
    return f"{hour:02d}:{minute:02d}"


def _parse_type(value: str) -> str:
    v = (value or "").strip().lower()
    if not v:
        return "homework"
    if v in ALLOWED_TYPES:
        return v
    if v.rstrip("s") in ALLOWED_TYPES:
        return v.rstrip("s")
    return TYPE_ALIASES.get(v, "other")


def _parse_progress(value: str):
    v = (value or "").strip().rstrip("%").strip()
    if not v:
        return None
    n = float(v)
    if 0 < n <= 1 and "." in v:  # 0.5 -> 50%
        n *= 100
    return max(0, min(100, int(round(n))))


def _read_rows(raw: bytes):
    if not raw.strip():
        raise HTTPException(status_code=400, detail="The file is empty.")
    text = None
    for enc in ("utf-8-sig", "cp1252", "latin-1"):
        try:
            text = raw.decode(enc)
            break
        except UnicodeDecodeError:
            continue
    try:
        dialect = csv.Sniffer().sniff(text[:4096], delimiters=",;\t")
    except csv.Error:
        dialect = csv.excel
    reader = csv.DictReader(io.StringIO(text), dialect=dialect)
    mapping = _map_headers(reader.fieldnames)
    if "title" not in mapping or "due_date" not in mapping:
        found = ", ".join(h for h in (reader.fieldnames or []) if h) or "none"
        raise HTTPException(
            status_code=400,
            detail=f"The spreadsheet needs a 'title' column and a 'due_date' column (found: {found}). "
                   "Download the template to see the expected layout.",
        )
    rows = []
    for idx, row in enumerate(reader, start=2):  # row 1 is the header
        clean = {f: (row.get(col) or "").strip() for f, col in mapping.items()}
        if not any(clean.values()):
            continue  # blank line
        rows.append((idx, clean))
    return rows


def _existing_keys(db, owner_id):
    """(class_id, lowercased title, due_date) for assignments already saved, to skip duplicates on re-import."""
    q = db.query(models.Assignment.class_id, models.Assignment.title, models.Assignment.due_date).filter(
        models.Assignment.owner_id == owner_id
    )
    return {(cid, (t or "").strip().lower(), d) for cid, t, d in q}


def _add_if_new(db, a, seen, created, skipped):
    key = (a.class_id, a.title.strip().lower(), a.due_date)
    if key in seen:
        skipped.append(a.title)
        return
    seen.add(key)
    db.add(a)
    created.append(a.title)


def _build_assignment(idx, r, class_id, owner_id, errors):
    title = r.get("title", "")
    if not title:
        errors.append(f"Row {idx}: missing title, skipped.")
        return None
    try:
        due = parse_date(r.get("due_date", ""))
    except ValueError:
        errors.append(f"Row {idx} ('{title}'): couldn't read due date '{r.get('due_date')}', skipped.")
        return None
    if not due:
        errors.append(f"Row {idx} ('{title}'): missing due date, skipped.")
        return None
    try:
        preferred = parse_date(r.get("preferred_date", ""))
    except ValueError:
        errors.append(f"Row {idx} ('{title}'): couldn't read preferred date '{r.get('preferred_date')}', left blank.")
        preferred = None
    try:
        due_time = parse_time(r.get("due_time", ""))
    except ValueError:
        errors.append(f"Row {idx} ('{title}'): couldn't read due time '{r.get('due_time')}', left blank.")
        due_time = ""

    status = STATUS_ALIASES.get(r.get("status", "").lower(), "not_started")
    try:
        progress = _parse_progress(r.get("progress", ""))
    except ValueError:
        progress = None
    if progress is None:
        progress = 100 if status == "done" else 0
    elif progress >= 100:
        status = "done"
    elif progress > 0 and status == "not_started":
        status = "in_progress"

    return models.Assignment(
        class_id=class_id,
        owner_id=owner_id,
        title=title,
        type=_parse_type(r.get("type", "")),
        description=r.get("description", ""),
        due_date=due,
        due_time=due_time,
        preferred_date=preferred,
        scheduled_date=preferred or due,
        points=r.get("points", ""),
        status=status,
        progress=progress,
    )


@router.get("/csv-template")
def csv_template():
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(TEMPLATE_HEADERS)
    w.writerows(TEMPLATE_ROWS)
    return Response(
        content=buf.getvalue(),
        media_type="text/csv",
        headers={"Content-Disposition": 'attachment; filename="homework-import-template.csv"'},
    )


@router.post("/class/{class_id}/csv")
async def import_class_csv(
    class_id: str,
    file: UploadFile = File(...),
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    get_owned_class(class_id, db, current_user)
    rows = _read_rows(await file.read())
    seen = _existing_keys(db, current_user.id)
    created, skipped, errors = [], [], []
    for idx, r in rows:
        a = _build_assignment(idx, r, class_id, current_user.id, errors)
        if a is not None:
            _add_if_new(db, a, seen, created, skipped)
    db.commit()
    if classes_created:
        notes.reconcile(db, current_user.id)
    return {"created": len(created), "titles": created, "duplicates_skipped": len(skipped),
            "errors": errors, "classes_created": []}


@router.post("/csv")
async def import_csv_all_classes(
    file: UploadFile = File(...),
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    rows = _read_rows(await file.read())
    if rows and not any(r.get("class") for _, r in rows):
        raise HTTPException(
            status_code=400,
            detail="Add a 'class' column so each row knows which class it belongs to, "
                   "or import from a class page instead.",
        )

    existing = db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id).all()
    lookup = {}
    for c in existing:
        for key in (c.name, c.class_number, f"{c.class_number} {c.name}".strip()):
            if key and key.strip().lower() not in lookup:
                lookup[key.strip().lower()] = c

    seen = _existing_keys(db, current_user.id)
    created, skipped, errors, classes_created = [], [], [], []
    for idx, r in rows:
        cname = r.get("class", "")
        if not cname:
            errors.append(f"Row {idx} ('{r.get('title', '')}'): missing class, skipped.")
            continue
        klass = lookup.get(cname.lower())
        if klass is None:
            klass = models.ClassModel(owner_id=current_user.id, name=cname)
            db.add(klass)
            db.flush()
            lookup[cname.lower()] = klass
            classes_created.append(cname)
        a = _build_assignment(idx, r, klass.id, current_user.id, errors)
        if a is not None:
            _add_if_new(db, a, seen, created, skipped)
    db.commit()
    return {"created": len(created), "titles": created, "duplicates_skipped": len(skipped),
            "errors": errors, "classes_created": classes_created}
