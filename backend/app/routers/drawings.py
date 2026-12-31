"""Handwritten pages (see ../drawings.py)."""
import datetime
import re
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from .. import auth, drawings, models, notes
from ..database import get_db

router = APIRouter(prefix="/api/drawings", tags=["drawings"])

_ID = re.compile(r"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")


def _run(db: Session, fn):
    try:
        return fn()
    except LookupError:
        db.rollback()
        raise HTTPException(status_code=404, detail="Page not found")
    except drawings.DrawingError as e:
        db.rollback()
        raise HTTPException(status_code=400, detail=str(e))
    except drawings.Stale:
        db.rollback()
        raise HTTPException(status_code=409, detail="This page was changed somewhere else.")


def _saved(db: Session, user: models.User, d: models.Drawing, copy: Optional[models.Drawing] = None) -> dict:
    db.commit()
    rows = drawings.out(db, user.id, [d] + ([copy] if copy else []))
    return {"drawing": rows[0], "copy": rows[1] if copy else None}


@router.get("")
def list_drawings(class_id: Optional[str] = None, deleted: bool = False,
                  current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every page, or the ones deleted in the last 30 days."""
    m = models.Drawing
    q = db.query(m).filter(m.owner_id == current_user.id)
    if class_id:
        q = q.filter(m.class_id == class_id)
    if deleted:
        since = datetime.datetime.utcnow() - datetime.timedelta(days=notes.KEEP_DAYS)
        q = q.filter(m.deleted_at >= since, m.blank.isnot(True)).order_by(m.deleted_at.desc())
    else:
        q = q.filter(m.deleted_at.is_(None)).order_by(m.date, m.created_at)
    return {"drawings": drawings.out(db, current_user.id, q.all())}


@router.get("/changes")
def changes(since: int = 0, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every page changed after `since`. `reset` means the server is behind the device (a backup was restored),
    so everything is sent."""
    rev = drawings.current_rev(db, current_user.id)
    reset = since > rev
    if since < 0 or reset:
        since = 0
    m = models.Drawing
    rows = [] if since == rev else db.query(m).filter(m.owner_id == current_user.id, m.rev > since).order_by(m.rev).all()
    if since == 0 and not reset:  # a new device has nothing to delete
        rows = [d for d in rows if not d.deleted_at]
    return {"user": current_user.id, "rev": rev, "reset": reset, "full": since == 0, "drawings": drawings.out(db, current_user.id, rows)}


def _read(f: UploadFile, what: str) -> bytes:
    data = f.file.read(drawings.MAX_BYTES + 1)
    if len(data) > drawings.MAX_BYTES:
        raise HTTPException(status_code=413, detail=f"This page is larger than {drawings.MAX_BYTES // (1024 * 1024)} MB.")
    if not data:
        raise HTTPException(status_code=400, detail=f"The {what} is empty.")
    return data


@router.put("/{drawing_id}")
def save_drawing(
    drawing_id: str, ink: UploadFile = File(...), pdf: UploadFile = File(...), base_rev: int = Form(...),  # the ink_rev it started from; 0 = new
    client: str = Form("", max_length=80), blank: bool = Form(False), kind: str = Form("page"), class_id: Optional[str] = Form(None),
    term: Optional[str] = Form(None), date: Optional[datetime.date] = Form(None), title: str = Form("", max_length=300), paper: Optional[str] = Form(None),
    file_kind: Optional[str] = Form(None), file_id: Optional[str] = Form(None), file_page: int = Form(1),
    current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db),
):
    """Save a page's drawing and its PDF, making the page if it's new. The id is made by the device, so a save sent twice makes one."""
    if not _ID.fullmatch(drawing_id):
        raise HTTPException(status_code=400, detail="That isn't a page id.")
    drawn, printed = _read(ink, "drawing"), _read(pdf, "PDF")
    if not printed.startswith(b"%PDF"):
        raise HTTPException(status_code=400, detail="That isn't a PDF.")
    d, copy = _run(db, lambda: drawings.save(
        db, current_user.id, drawing_id, ink=drawn, pdf=printed, base=base_rev, client=client, blank=blank, kind=kind,
        class_id=class_id or None, term=term, date=date, title=title, paper=paper, file_kind=file_kind, file_id=file_id, file_page=file_page))
    reply = _saved(db, current_user, d, copy)
    drawings.tidy(copy or d)
    return reply


@router.get("/{drawing_id}")
def get_drawing(drawing_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return drawings.out(db, current_user.id, [_run(db, lambda: drawings.get(db, current_user.id, drawing_id))])[0]


def _send(drawing_id: str, ext: str, rev: Optional[int], media: str, user: models.User, db: Session) -> FileResponse:
    d = _run(db, lambda: drawings.get(db, user.id, drawing_id))
    if rev is not None and rev != d.ink_rev:
        raise HTTPException(status_code=409, detail="This page was changed somewhere else.")
    path = drawings.path(d, ext)
    if path is None:
        raise HTTPException(status_code=404, detail="The page is missing on disk")
    return FileResponse(path, media_type=media, filename=f"{notes.safe(drawings.name_of(db, d))}.{ext}", content_disposition_type="inline" if ext == "pdf" else "attachment",
                        headers={"X-Content-Type-Options": "nosniff", "Cache-Control": "private, no-cache"})


@router.get("/{drawing_id}/ink")
def get_ink(drawing_id: str, rev: Optional[int] = None, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Apple's drawing data. With `rev`, only that version: 409 if it's been replaced."""
    return _send(drawing_id, "ink", rev, "application/octet-stream", current_user, db)


@router.get("/{drawing_id}/pdf")
def get_pdf(drawing_id: str, rev: Optional[int] = None, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _send(drawing_id, "pdf", rev, "application/pdf", current_user, db)


class DrawingPatch(BaseModel):
    title: Optional[str] = Field(default=None, max_length=300)
    paper: Optional[str] = None
    class_id: Optional[str] = None  # move to this class; sent as null = to General
    term: Optional[str] = None  # which semester's General


@router.patch("/{drawing_id}")
def change_drawing(drawing_id: str, payload: DrawingPatch, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    move = (payload.class_id, payload.term) if {"class_id", "term"} & payload.model_fields_set else None
    return _saved(db, current_user, _run(db, lambda: drawings.change(
        db, current_user.id, drawing_id, title=payload.title, paper=payload.paper, move=move)))


class TextIn(BaseModel):
    text: str
    ink_rev: int  # the version it was read from


@router.put("/{drawing_id}/text")
def save_text(drawing_id: str, payload: TextIn, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """What the handwriting says. 409 if the page has changed since it was read."""
    return _saved(db, current_user, _run(db, lambda: drawings.set_text(db, current_user.id, drawing_id, payload.text, payload.ink_rev)))


@router.delete("/{drawing_id}")
def delete_drawing(drawing_id: str, base_rev: Optional[int] = None, current_user: models.User = Depends(auth.get_current_user),
                   db: Session = Depends(get_db)):
    return _saved(db, current_user, _run(db, lambda: drawings.delete(db, current_user.id, drawing_id, base_rev)))


@router.post("/{drawing_id}/restore")
def restore_drawing(drawing_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _saved(db, current_user, _run(db, lambda: drawings.restore(db, current_user.id, drawing_id)))
