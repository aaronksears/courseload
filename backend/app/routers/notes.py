"""Your notes, and the feed the Mac and phone apps keep their copies from (see ../notes.py)."""
import datetime
import hashlib
import json
import re
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from .. import auth, drawings as handwriting, models, notes, vault
from ..database import get_db
from .classes import get_owned_class
from .topics import _base_url

router = APIRouter(prefix="/api/notes", tags=["notes"])

_ID = re.compile(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")


def _run(fn):
    try:
        return fn()
    except LookupError:
        raise HTTPException(status_code=404, detail="Note not found")
    except notes.NoteError as e:
        raise HTTPException(status_code=400, detail=str(e))


def _one(db: Session, user: models.User, n: models.Note) -> dict:
    return notes.out(db, user.id, [n], body=True)[0]


def _saved(db: Session, user: models.User, n: models.Note, copy: Optional[models.Note]) -> dict:
    db.commit()
    return {"note": _one(db, user, n), "copy": _one(db, user, copy) if copy else None}


@router.get("")
def list_notes(class_id: Optional[str] = None, date: Optional[datetime.date] = None, deleted: bool = False,
               current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every note without its text, or the ones deleted in the last 30 days."""
    n = models.Note
    q = db.query(n).filter(n.owner_id == current_user.id)
    if class_id:
        q = q.filter(n.class_id == class_id)
    if date:
        q = q.filter(n.date == date)
    if deleted:
        since = datetime.datetime.utcnow() - datetime.timedelta(days=notes.KEEP_DAYS)
        rows = [x for x in q.filter(n.deleted_at >= since).order_by(n.deleted_at.desc()) if not notes.is_blank(x)]
    else:
        rows = q.filter(n.deleted_at.is_(None)).order_by(n.date, n.path).all()
    return {"notes": notes.out(db, current_user.id, rows), "folders": notes.layout(db, current_user.id),
            "current_term": notes.current_term(db, current_user.id)}


@router.get("/changes")
def changes(since: int = 0, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every note changed after `since`, with its text, and where the folders are now.
    `reset` means the server is behind the device (a backup was restored), so everything is sent."""
    rev = notes.current_rev(db, current_user.id)
    reset = since > rev
    if since < 0 or reset:
        since = 0
    rows = [] if since == rev else db.query(models.Note).filter(
        models.Note.owner_id == current_user.id, models.Note.rev > since).order_by(models.Note.rev).all()
    if since == 0 and not reset:  # a new device has nothing to delete
        rows = [n for n in rows if not n.deleted_at]
    return {"user": current_user.id, "rev": rev, "drawings_rev": handwriting.current_rev(db, current_user.id), "reset": reset, "full": since == 0, "folders": notes.layout(db, current_user.id),
            "notes": notes.out(db, current_user.id, rows, body=True)}


@router.get("/vault")
def generated(request: Request, transcripts: bool = False, drawings: bool = False, since: str = "",
              current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """The notes CourseLoad writes into each class's CourseLoad folder, by folder id.
    Pass the last stamp as `since`; if nothing changed, they aren't sent again.
    With `drawings`, handwritten pages too: a note for each, and in `pdfs` which PDF goes beside it."""
    everywhere = notes.layout(db, current_user.id)
    folders = [f for f in everywhere if f["kind"] == "class"]
    v = vault.build_folders(db, current_user, folders, _base_url(request), transcripts)
    pdfs = vault.add_handwriting(db, current_user, v, everywhere) if drawings else {}
    if drawings:
        folders = everywhere
    h = hashlib.sha256()
    for path in sorted(v.files):
        h.update(path.encode() + b"\0" + v.files[path].encode() + b"\0")
    if drawings:
        h.update(json.dumps(pdfs, sort_keys=True).encode())
    stamp = h.hexdigest()[:32]
    if since == stamp:
        return {"stamp": stamp, "changed": False}
    out = {"stamp": stamp, "changed": True, "folders": {
        f["id"]: {p[len(f["path"]) + 1:]: t for p, t in v.files.items() if p.startswith(f"{f['path']}/{vault.ROOT}/")} for f in folders}}
    return {**out, "pdfs": pdfs} if drawings else out


class NoteIn(BaseModel):
    id: Optional[str] = None  # made by the device, so a create sent twice makes one note
    class_id: Optional[str] = None
    term: Optional[str] = None  # for a note without a class; left out = the current semester
    title: str = Field(default="", max_length=300)
    body: str = ""
    client: str = Field(default="", max_length=80)
    folder_id: Optional[str] = None  # the Mac gives a folder and path instead of a class and title
    path: Optional[str] = None


@router.post("")
def create_note(payload: NoteIn, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    if payload.id and not _ID.fullmatch(payload.id):
        raise HTTPException(status_code=400, detail="That isn't a note id.")
    n, copy = _run(lambda: notes.create(
        db, current_user.id, note_id=payload.id, folder_id=payload.folder_id, path=payload.path, class_id=payload.class_id,
        term=payload.term, title=payload.title, body=payload.body, client=payload.client))
    return _saved(db, current_user, n, copy)


class LectureNoteIn(BaseModel):
    class_id: str
    date: datetime.date


@router.post("/lecture")
def lecture_note(payload: LectureNoteIn, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    """The note for a class on a day, made if there isn't one yet."""
    klass = get_owned_class(payload.class_id, db, current_user)
    n = notes.open_lecture(db, klass, payload.date)
    return _saved(db, current_user, n, None)


@router.get("/{note_id}")
def get_note(note_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    n = db.query(models.Note).filter(models.Note.id == note_id, models.Note.owner_id == current_user.id).first()
    if n is None:
        raise HTTPException(status_code=404, detail="Note not found")
    return _one(db, current_user, n)


class NotePatch(BaseModel):
    body: Optional[str] = None
    base_rev: Optional[int] = None  # the body_rev the edit started from
    client: str = Field(default="", max_length=80)
    title: Optional[str] = Field(default=None, max_length=300)
    folder_id: Optional[str] = None
    path: Optional[str] = None
    class_id: Optional[str] = None  # move to this class; sent as null = to General
    term: Optional[str] = None  # which semester's General


@router.patch("/{note_id}")
def save_note(note_id: str, payload: NotePatch, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    if payload.body is not None and payload.base_rev is None:
        raise HTTPException(status_code=400, detail="Say which version this edit started from.")
    move = (payload.class_id, payload.term) if {"class_id", "term"} & payload.model_fields_set else None
    n, copy = _run(lambda: notes.save(
        db, current_user.id, note_id, body=payload.body, base=payload.base_rev, client=payload.client, title=payload.title,
        folder_id=payload.folder_id, path=payload.path, move=move))
    return _saved(db, current_user, n, copy)


@router.delete("/{note_id}")
def delete_note(note_id: str, base_rev: Optional[int] = None, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    try:
        n = _run(lambda: notes.delete(db, current_user.id, note_id, base_rev))
    except notes.Stale:
        db.rollback()
        raise HTTPException(status_code=409, detail="This note was changed somewhere else, so it wasn't deleted.")
    return _saved(db, current_user, n, None)


@router.post("/{note_id}/restore")
def restore_note(note_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    n = _run(lambda: notes.restore(db, current_user.id, note_id))
    return _saved(db, current_user, n, None)
