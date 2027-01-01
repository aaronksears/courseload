"""One search box for assignments, notes, handwriting, topics and lecture transcripts."""
import json
import re

from fastapi import APIRouter, Depends
from sqlalchemy import or_, text
from sqlalchemy.orm import Session

from .. import auth, drawings, models, notes
from ..database import get_db
from ..transcript_export import part_offsets, speaker_label

router = APIRouter(prefix="/api", tags=["search"])

LIMIT = 20
_WORD = re.compile(r"[^\w']+", re.UNICODE)


def fts_query(q: str) -> str:
    """Turn what someone typed into a safe FTS5 query: every word must match,
    the last word also matches as a prefix (so results appear while typing)."""
    words = [w.strip("'") for w in _WORD.split(q or "")]
    words = [w for w in words if w]
    if not words:
        return ""
    quoted = [f'"{w}"' for w in words]
    quoted[-1] += "*"
    return " ".join(quoted)


def _notes(q: str, user: models.User, db: Session) -> list[dict]:
    """Notes with every word of the search in their name or text, newest first."""
    words = [w for w in q.split() if w][:12]
    n = models.Note
    rows = db.query(n).filter(n.owner_id == user.id, n.deleted_at.is_(None))
    for w in words:
        rows = rows.filter(or_(n.path.icontains(w, autoescape=True), n.body.icontains(w, autoescape=True)))
    found = []
    for x in rows.order_by(n.date.desc()):
        body = " ".join(re.sub(r"==|\*\*", "", notes.plain(x.body)).split())
        # The database also matched inside highlight tags and other markup.
        if not all(w.lower() in body.lower() or w.lower() in x.path.lower() for w in words):
            continue
        if len(found) == LIMIT:
            break
        at = min((i for i in (body.lower().find(w.lower()) for w in words) if i >= 0), default=0)
        start = max(0, at - 40)
        found.append({"id": x.id, "title": notes.title_of(x.path), "class_id": x.class_id, "date": x.date, "kind": x.kind,
                      "snippet": ("…" if start else "") + body[start:start + 120]})
    return found


def _drawings(q: str, user: models.User, db: Session) -> list[dict]:
    """Handwritten pages with every word of the search in their name or in what the handwriting says, newest first."""
    words = [w for w in q.split() if w][:12]
    d = models.Drawing
    rows = db.query(d).filter(d.owner_id == user.id, d.deleted_at.is_(None))
    for w in words:
        rows = rows.filter(or_(d.title.icontains(w, autoescape=True), d.text.icontains(w, autoescape=True)))
    found, numbered = [], notes.numbers(db, user.id)
    for x in rows.order_by(d.date.desc()).limit(LIMIT):
        text = " ".join((x.text or "").split())
        at = min((i for i in (text.lower().find(w.lower()) for w in words) if i >= 0), default=0)
        start = max(0, at - 40)
        n = drawings.number(x, numbered)
        name = x.title or (f"Lecture {n}" if n else "Lecture notes" if x.kind == "lecture" else "Untitled")
        found.append({"id": x.id, "title": name, "class_id": x.class_id, "date": x.date, "kind": x.kind,
                      "file_kind": x.file_kind, "file_id": x.file_id, "file_page": x.file_page,
                      "snippet": ("…" if start else "") + text[start:start + 120]})
    return found


@router.get("/search")
def search(q: str = "", current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    q = (q or "").strip()
    out = {"assignments": [], "lectures": [], "notes": [], "drawings": [], "topics": []}
    if not q:
        return out

    like = f"%{q}%"
    for a in db.query(models.Assignment).filter(
        models.Assignment.owner_id == current_user.id,
        or_(models.Assignment.title.ilike(like), models.Assignment.description.ilike(like)),
    ).order_by(models.Assignment.due_date.desc()).limit(LIMIT):
        out["assignments"].append({"id": a.id, "title": a.title, "class_id": a.class_id,
                                   "due_date": a.due_date, "type": a.type, "status": a.status})

    out["notes"] = _notes(q, current_user, db)
    out["drawings"] = _drawings(q, current_user, db)

    t = models.Topic
    topics = db.query(t).filter(t.owner_id == current_user.id)
    for w in q.split()[:12]:
        topics = topics.filter(t.name.icontains(w, autoescape=True))
    out["topics"] = [{"id": x.id, "name": x.name, "class_id": x.class_id, "lectures": len(x.tags)}
                     for x in topics.order_by(t.name).limit(LIMIT)]

    match = fts_query(q)
    if not match:
        return out
    rows = db.execute(text(
        "SELECT tl.id, tl.part_id, tl.start, tl.speaker, "
        "snippet(transcript_fts, 0, '[', ']', '…', 14) AS snip "
        "FROM transcript_fts JOIN transcript_lines tl ON tl.id = transcript_fts.rowid "
        "JOIN recording_parts rp ON rp.id = tl.part_id "
        "WHERE transcript_fts MATCH :m AND rp.owner_id = :owner "
        "ORDER BY rank LIMIT :limit"
    ), {"m": match, "owner": current_user.id, "limit": LIMIT}).all()

    recordings: dict[str, models.Recording] = {}
    for line_id, part_id, start, speaker, snip in rows:
        part = db.get(models.RecordingPart, part_id)
        rec = recordings.setdefault(part.recording_id, part.recording)
        offset = dict(zip([p.id for p in rec.parts], part_offsets(rec.parts))).get(part_id, 0)
        names = json.loads(rec.speaker_names or "{}")
        out["lectures"].append({
            "recording_id": rec.id, "part_id": part_id, "line_id": line_id, "title": rec.title,
            "class_id": rec.class_id, "date": rec.date, "start": offset + (start or 0),
            "speaker": speaker_label(names, speaker), "snippet": snip,
        })
    return out
