"""One search box for assignments and lecture transcripts."""
import json
import re

from fastapi import APIRouter, Depends
from sqlalchemy import or_, text
from sqlalchemy.orm import Session

from .. import auth, models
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


@router.get("/search")
def search(q: str = "", current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    q = (q or "").strip()
    out = {"assignments": [], "lectures": []}
    if not q:
        return out

    like = f"%{q}%"
    for a in db.query(models.Assignment).filter(
        models.Assignment.owner_id == current_user.id,
        or_(models.Assignment.title.ilike(like), models.Assignment.description.ilike(like)),
    ).order_by(models.Assignment.due_date.desc()).limit(LIMIT):
        out["assignments"].append({"id": a.id, "title": a.title, "class_id": a.class_id,
                                   "due_date": a.due_date, "type": a.type, "status": a.status})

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
