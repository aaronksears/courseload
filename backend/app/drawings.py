"""Handwriting: a page of its own, one for a class meeting, or on a page of a file.

The writing is Apple's drawing data plus a PDF of it, both made by the iPad, in
DATA_DIR/ink/<owner>/<drawing id>/. Everything but the iPad's editor shows the PDF.

It works like notes.py: every change takes the next number from User.drawings_rev, a device
asks for what's after the last number it saw, and a save that started from an older version is
kept beside the page as another copy.

The text read from the handwriting is for searching and Obsidian. It must never go to Claude:
nothing in study_guides, summaries, topics or explain may read this table (test_drawings.py checks).
"""
from __future__ import annotations

import datetime
import hashlib
import os
import shutil
import uuid

from sqlalchemy import event
from sqlalchemy import text as sql
from sqlalchemy.orm import Session

from . import models, notes
from .database import DATA_DIR
from .notes import Stale

INK_DIR = os.path.join(DATA_DIR, "ink")
MAX_BYTES = int(os.environ.get("MAX_UPLOAD_MB", "25")) * 1024 * 1024
MAX_TEXT = 200_000
KINDS = ("page", "lecture", "file")
PAPERS = ("grid", "plain", "lined", "dotted")
FILES = {"assignment": models.AssignmentFile, "material": models.ClassMaterial}
OTHER = " (other copy)"


class DrawingError(Exception):
    """Something wrong with what was sent."""


def next_rev(db: Session, user_id: str) -> int:
    """The next change number. Other writers wait until this one commits, so read after calling it."""
    db.flush()
    db.execute(sql("UPDATE users SET drawings_rev = COALESCE(drawings_rev, 0) + 1 WHERE id = :u"), {"u": user_id})
    db.expire_all()
    return current_rev(db, user_id)


def current_rev(db: Session, user_id: str) -> int:
    return db.execute(sql("SELECT COALESCE(drawings_rev, 0) FROM users WHERE id = :u"), {"u": user_id}).scalar() or 0


# ---------- the files ----------

def _folder(d: models.Drawing) -> str:
    return os.path.join(INK_DIR, d.owner_id, d.id)


def path(d: models.Drawing, ext: str) -> str | None:
    """The drawing (ink) or its PDF. After an old database backup is put back, the version it names may
    have been replaced since; the newest one is still there, so that's used."""
    folder = _folder(d)
    exact = os.path.join(folder, f"{d.stored}.{ext}")
    if d.stored and os.path.exists(exact):
        return exact
    try:
        found = [os.path.join(folder, f) for f in os.listdir(folder) if f.endswith("." + ext)]
    except FileNotFoundError:
        return None
    return max(found, key=os.path.getmtime, default=None)


def _store(d: models.Drawing, ink: bytes, pdf: bytes) -> None:
    folder, name = _folder(d), uuid.uuid4().hex
    os.makedirs(folder, exist_ok=True)
    for ext, data in (("ink", ink), ("pdf", pdf)):
        to = os.path.join(folder, f"{name}.{ext}")
        with open(to + ".part", "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        os.replace(to + ".part", to)
    d.stored, d.ink_size, d.pdf_size = name, len(ink), len(pdf)
    d.ink_hash = hashlib.sha256(ink).hexdigest()


def tidy(d: models.Drawing) -> None:
    """Remove earlier versions. Only after the commit, so the database never names a file that's gone."""
    try:
        for f in os.listdir(_folder(d)):
            if f.split(".")[0] != d.stored:
                os.remove(os.path.join(_folder(d), f))
    except OSError:
        pass  # they go next time


# ---------- names ----------

def number(d: models.Drawing, numbered: dict) -> int | None:
    return numbered.get((d.class_id, d.date)) if d.kind == "lecture" else None


def name_of(db: Session, d: models.Drawing) -> str:
    """A name that makes sense on its own, for a file."""
    klass = db.get(models.ClassModel, d.class_id) if d.class_id else None
    if d.kind == "lecture":
        return d.title or f"{d.date.isoformat()} {klass.name if klass else 'Lecture'}"
    if d.kind == "file":
        f = _file(db, d.owner_id, d.file_kind, d.file_id)
        return f"{f.filename if f else 'File'} page {d.file_page}"
    return d.title or "Untitled"


# ---------- finding ----------

def get(db: Session, user_id: str, drawing_id: str) -> models.Drawing:
    d = db.query(models.Drawing).filter(models.Drawing.id == drawing_id, models.Drawing.owner_id == user_id).first()
    if d is None:
        raise LookupError(drawing_id)
    return d


def _file(db: Session, user_id: str, kind: str | None, file_id: str | None):
    model = FILES.get(kind or "")
    return db.query(model).filter(model.id == file_id, model.owner_id == user_id).first() if model and file_id else None


def _class(db: Session, user_id: str, class_id: str) -> models.ClassModel:
    k = db.query(models.ClassModel).filter(models.ClassModel.id == class_id, models.ClassModel.owner_id == user_id).first()
    if k is None:
        raise DrawingError("That class isn't there any more.")
    return k


def _twin(db: Session, d: models.Drawing) -> models.Drawing | None:
    """Another drawing where only one belongs: the same lecture, or the same page of a file."""
    db.flush()
    m = models.Drawing
    q = db.query(m).filter(m.owner_id == d.owner_id, m.kind == d.kind, m.deleted_at.is_(None), m.id != d.id)
    if d.kind == "lecture":
        return q.filter(m.class_id == d.class_id, m.date == d.date).first()
    if d.kind == "file":
        return q.filter(m.file_kind == d.file_kind, m.file_id == d.file_id, m.file_page == d.file_page).first()
    return None


def _to_page(db: Session, d: models.Drawing, more: str = "") -> None:
    """Make it a page of its own, named after what it was."""
    d.title = name_of(db, d)[:280] + more
    d.kind, d.file_kind, d.file_id, d.file_page = "page", None, None, None


# ---------- changing ----------

def _touch(d: models.Drawing, rev: int, ink: bool = False) -> None:
    d.rev = rev
    if ink:
        d.ink_rev, d.updated_at = rev, datetime.datetime.utcnow()


def _put_in(db: Session, d: models.Drawing, class_id: str | None, term: str | None) -> None:
    if class_id:
        d.class_id, d.term = _class(db, d.owner_id, class_id).id, ""
    else:
        d.class_id, d.term = None, notes.current_term(db, d.owner_id) if term is None else " ".join(term.split())[:60]
        notes.term_folder(db, d.owner_id, d.term)  # so Obsidian has somewhere to put it


def _revive(db: Session, d: models.Drawing) -> None:
    d.deleted_at = None
    if d.kind == "file" and _file(db, d.owner_id, d.file_kind, d.file_id) is None or _twin(db, d) is not None:
        _to_page(db, d)


def _save_copy(db: Session, d: models.Drawing, ink: bytes, pdf: bytes, blank: bool, base: int, client: str, rev: int) -> models.Drawing:
    h = hashlib.sha256(ink).hexdigest()
    for c in db.query(models.Drawing).filter(models.Drawing.copy_of == d.id, models.Drawing.deleted_at.is_(None)):
        if c.ink_hash == h:
            return c
        if client and c.last_client == client and c.last_base == base and c.ink_rev == c.first_rev:
            _store(c, ink, pdf)  # sent again because the answer got lost, with more on it
            c.blank = blank
            _touch(c, rev, ink=True)
            c.first_rev = rev
            return c
    c = models.Drawing(owner_id=d.owner_id, class_id=d.class_id, term=d.term, kind="page", date=d.date, paper=d.paper, copy_of=d.id,
                       title=name_of(db, d)[:280] + OTHER, blank=blank, last_client=client, last_base=base, text="", text_rev=0)
    db.add(c)
    db.flush()
    _store(c, ink, pdf)
    _touch(c, rev, ink=True)
    c.first_rev = rev
    return c


def save(db: Session, user_id: str, drawing_id: str, *, ink: bytes, pdf: bytes, base: int, client: str = "", blank: bool = False,
         kind: str = "page", class_id: str | None = None, term: str | None = None, date: datetime.date | None = None, title: str = "",
         paper: str | None = None, file_kind: str | None = None, file_id: str | None = None, file_page: int = 1,
         ) -> tuple[models.Drawing, models.Drawing | None]:
    """Save a drawing, making it if it's new. If it changed after `base`, this one is kept as another copy, which
    is returned too. Saving to a deleted one brings it back. Where it goes is only read when it's new."""
    if kind not in KINDS or paper not in (None, *PAPERS):
        raise DrawingError("That kind of page can't be saved.")
    rev = next_rev(db, user_id)
    d = db.get(models.Drawing, drawing_id)
    if d is not None:
        if d.owner_id != user_id:
            raise DrawingError("That page can't be saved.")
        if d.deleted_at:
            if blank:
                return d, None
            _revive(db, d)
            _touch(d, rev)
        resent = bool(client) and d.last_client == client and d.last_base == base
        if d.ink_hash == hashlib.sha256(ink).hexdigest() and (resent or (d.ink_rev or 0) > base):
            return d, None  # sent twice. From the current version it's new paper, which the PDF shows.
        if (d.ink_rev or 0) > base and not resent and not d.blank:
            return d, None if blank else _save_copy(db, d, ink, pdf, blank, base, client, rev)
    else:
        d = models.Drawing(id=drawing_id, owner_id=user_id, kind=kind, date=date or notes.today(), title=" ".join(title.split())[:300],
                           paper=paper or "grid", text="", text_rev=0)
        if kind == "lecture" and not class_id:
            raise DrawingError("Lecture notes need a class.")
        if kind == "file":
            f = _file(db, user_id, file_kind, file_id)
            if f is None:
                raise DrawingError("That file isn't there any more.")
            class_id = f.class_id if file_kind == "material" else f.assignment.class_id
            d.file_kind, d.file_id, d.file_page = file_kind, f.id, max(1, file_page)
        _put_in(db, d, class_id, term)
        twin = _twin(db, d)
        if twin is not None:  # two devices each started one with no signal
            _to_page(db, d, OTHER)
            d.copy_of = twin.id
        db.add(d)
        db.flush()
    d.blank, d.last_client, d.last_base, d.paper = blank, client, base, paper or d.paper
    _store(d, ink, pdf)
    _touch(d, rev, ink=True)
    return d, None


def change(db: Session, user_id: str, drawing_id: str, *, title: str | None = None, paper: str | None = None,
           move: tuple[str | None, str | None] | None = None) -> models.Drawing:
    rev = next_rev(db, user_id)
    d = get(db, user_id, drawing_id)
    if title is not None and title.strip():
        d.title = " ".join(title.split())[:300]
    if paper is not None:
        if paper not in PAPERS:
            raise DrawingError("There's no paper like that.")
        d.paper = paper
    if move is not None and d.kind == "page":
        _put_in(db, d, *move)
    _touch(d, rev)
    return d


def set_text(db: Session, user_id: str, drawing_id: str, text: str, ink_rev: int) -> models.Drawing:
    """What the handwriting says, as a device read it from version `ink_rev`."""
    rev = next_rev(db, user_id)
    d = get(db, user_id, drawing_id)
    if d.ink_rev != ink_rev:
        raise Stale()
    text = text.encode("utf-8", errors="replace").decode()[:MAX_TEXT].strip()
    if d.text != text or d.text_rev != ink_rev:
        d.text, d.text_rev = text, ink_rev
        _touch(d, rev)
    return d


def delete(db: Session, user_id: str, drawing_id: str, base: int | None = None) -> models.Drawing:
    rev = next_rev(db, user_id)
    d = get(db, user_id, drawing_id)
    if d.deleted_at:
        return d
    if base is not None and (d.ink_rev or 0) > base and not d.blank:
        raise Stale()
    d.deleted_at = datetime.datetime.utcnow()
    _touch(d, rev)
    return d


def restore(db: Session, user_id: str, drawing_id: str) -> models.Drawing:
    rev = next_rev(db, user_id)
    d = get(db, user_id, drawing_id)
    if d.deleted_at:
        if not d.stored:
            raise LookupError(drawing_id)  # over 30 days ago
        _revive(db, d)
        _touch(d, rev)
    return d


def purge(db: Session) -> None:
    """Forget pages deleted over 30 days ago. The marker stays for devices that haven't synced since."""
    old = datetime.datetime.utcnow() - datetime.timedelta(days=notes.KEEP_DAYS)
    rows = db.query(models.Drawing).filter(models.Drawing.deleted_at < old, models.Drawing.stored != "").all()
    folders = [_folder(d) for d in rows]
    for d in rows:
        d.stored, d.text, d.ink_hash, d.ink_size, d.pdf_size = "", "", "", 0, 0
    db.commit()
    for f in folders:
        shutil.rmtree(f, ignore_errors=True)


# ---------- when something else changes ----------

def class_deleted(db: Session, klass: models.ClassModel) -> None:
    """Called before a class is deleted. Its pages move to General."""
    rows = db.query(models.Drawing).filter(models.Drawing.class_id == klass.id).all()
    if not rows:
        return
    rev, name, term = next_rev(db, klass.owner_id), klass.name, klass.term or ""
    for d in rows:
        if d.kind == "lecture":
            d.title = name_of(db, d)
            d.kind = "page"
        d.class_id, d.term = None, term
        _touch(d, rev)
    notes.term_folder(db, klass.owner_id, term)
    db.flush()


def term_renamed(db: Session, user_id: str, old: str, new: str) -> None:
    rows = db.query(models.Drawing).filter(models.Drawing.owner_id == user_id, models.Drawing.class_id.is_(None), models.Drawing.term == old).all()
    if rows:
        rev = next_rev(db, user_id)
        for d in rows:
            d.term = new
            _touch(d, rev)


def _file_deleted(connection, kind: str, target) -> None:
    where = {"k": kind, "f": target.id, "u": target.owner_id}
    if not connection.execute(sql("SELECT 1 FROM drawings WHERE file_kind = :k AND file_id = :f AND deleted_at IS NULL"), where).first():
        return
    connection.execute(sql("UPDATE users SET drawings_rev = COALESCE(drawings_rev, 0) + 1 WHERE id = :u"), {"u": target.owner_id})
    m = models.Drawing.__table__
    rev = connection.execute(sql("SELECT drawings_rev FROM users WHERE id = :u"), {"u": target.owner_id}).scalar()
    connection.execute(m.update().where(m.c.file_kind == kind, m.c.file_id == target.id, m.c.deleted_at.is_(None))
                       .values(deleted_at=datetime.datetime.utcnow(), rev=rev))


@event.listens_for(models.AssignmentFile, "after_delete")
def _assignment_file_deleted(mapper, connection, target):
    _file_deleted(connection, "assignment", target)


@event.listens_for(models.ClassMaterial, "after_delete")
def _material_deleted(mapper, connection, target):
    _file_deleted(connection, "material", target)


# ---------- reading ----------

def out(db: Session, user_id: str, rows: list[models.Drawing]) -> list[dict]:
    numbered = notes.numbers(db, user_id)
    terms = {c.id: c.term or "" for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == user_id)}
    return [{
        "id": d.id, "kind": d.kind, "class_id": d.class_id, "term": terms.get(d.class_id, d.term or ""), "date": d.date,
        "number": number(d, numbered), "title": d.title or "", "paper": d.paper, "blank": bool(d.blank),
        "file_kind": d.file_kind, "file_id": d.file_id, "file_page": d.file_page,
        "text": d.text or "", "text_rev": d.text_rev or 0, "rev": d.rev or 0, "ink_rev": d.ink_rev or 0,
        "ink_size": d.ink_size or 0, "pdf_size": d.pdf_size or 0, "copy_of": d.copy_of,
        "created_at": d.created_at, "updated_at": d.updated_at, "deleted_at": d.deleted_at,
    } for d in rows]


def pages(db: Session, user_id: str) -> list[models.Drawing]:
    """Pages and lecture notes with something on them, for Obsidian and downloads."""
    m = models.Drawing
    return db.query(m).filter(m.owner_id == user_id, m.deleted_at.is_(None), m.kind != "file", m.blank.isnot(True)) \
        .order_by(m.date, m.created_at, m.id).all()
