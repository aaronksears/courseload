"""Notes: one ready-made note per class meeting, and any others you write.

Every note is a Markdown file in a folder, and the Mac app keeps an Obsidian vault in step
with them:

    Winter 2027/                       a semester's folder
      General/Reading list.md          notes that aren't for one class
      Biology 210/                     a class's folder
        Lecture notes/2027-01-06 Biology 210.md
        Exam 1 ideas.md
        CourseLoad/                    summaries and topics, written by vault.py

Every change takes the next number from User.notes_rev. A device asks for everything after
the last number it saw, and says which number its edit started from. If the text changed
since then, the edit is saved beside the note as another copy: nothing is ever overwritten.

A schedule change adds and removes blank lecture notes. It never touches one with writing in it.
"""
from __future__ import annotations

import datetime
import re
import unicodedata

from sqlalchemy import text as sql
from sqlalchemy.orm import Session

from . import digest, models
from .vault import safe as _safe

LECTURES = "Lecture notes"
GENERAL = "General"
GENERATED = "CourseLoad"  # inside a class's folder; vault.py writes it, notes stay out of it
NO_TERM = "No semester"
MAX_BYTES = 1024 * 1024
KEEP_DAYS = 30
MAX_TERM_DAYS = 400  # a mistyped year shouldn't make thousands of notes


class NoteError(Exception):
    """Something wrong with what was sent."""


class Stale(Exception):
    """A delete that started from an older version than the server has."""


def today() -> datetime.date:
    return digest.local_now().date()


def next_rev(db: Session, user_id: str) -> int:
    """The next change number. Taking it also makes other writers wait until this one commits,
    so read what you're about to change after calling it."""
    db.flush()  # expire_all would drop unsaved changes
    db.execute(sql("UPDATE users SET notes_rev = COALESCE(notes_rev, 0) + 1 WHERE id = :u"), {"u": user_id})
    db.expire_all()
    return current_rev(db, user_id)


def current_rev(db: Session, user_id: str) -> int:
    return db.execute(sql("SELECT COALESCE(notes_rev, 0) FROM users WHERE id = :u"), {"u": user_id}).scalar() or 0


# ---------- names ----------

def safe(name: str) -> str:
    """A name for a file or folder. Disks allow 255 bytes, less room for " (other copy)" and the like."""
    s = _safe(name)
    while len(s.encode()) > 200:
        s = s[:-1]
    return s.strip() or "Untitled"


def _key(name: str) -> str:
    """Names that a Mac disk treats as the same file."""
    return unicodedata.normalize("NFC", name).casefold()


def _unique(name: str, taken: set[str], ext: str = "") -> str:
    out, n = name, 2
    while _key(out + ext) in taken:
        out = f"{name} ({n})"
        n += 1
    return out + ext


def clean_path(path: str) -> str:
    """A note's path inside its folder, as the Mac sent it. Refuses anything that could leave the folder."""
    path = unicodedata.normalize("NFC", path or "")
    parts = path.split("/")
    if any(not p.strip() or p.startswith(".") or any(ord(ch) < 32 for ch in p) or "\\" in p for p in parts):
        raise NoteError("That file name can't be used.")
    if len(path) > 600 or any(len(p.encode()) > 250 for p in parts):
        raise NoteError("That file name is too long.")
    if not path.lower().endswith(".md") or _key(parts[-1]) == ".md":
        raise NoteError("Notes are Markdown (.md) files.")
    if len(parts) > 1 and _key(parts[0]) == _key(GENERATED):
        raise NoteError("CourseLoad writes the notes in that folder.")
    return path


def title_of(path: str) -> str:
    return path.rsplit("/", 1)[-1][:-3]


def check_body(body: str) -> str:
    if len(body.encode("utf-8", errors="surrogatepass")) > MAX_BYTES:
        raise NoteError("A note can be up to 1 MB of text.")
    return body.encode("utf-8", errors="replace").decode()


_PROPERTIES = re.compile(r"\A\ufeff?---[ \t]*\r?\n.*?^---[ \t]*(?:\r?\n|\Z)", re.S | re.M)


_MARK = re.compile(r"</?mark\b[^>\n]*>", re.I)


def plain(body: str | None) -> str:
    """The writing in a note, without Obsidian's properties block at the top or a highlight's color."""
    return _MARK.sub("==", _PROPERTIES.sub("", body or "", count=1)).strip()


def is_blank(n: models.Note) -> bool:
    return not (n.body or "").strip()


def preview(body: str | None, size: int = 160) -> str:
    s = re.sub(r"!?\[\[(?:[^\]|]*\|)?([^\]]*)\]\]", r"\1", plain(body)[:2000])
    s = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", s)
    s = re.sub(r"^>[ \t]*\[!\w+\][-+]?", "", s, flags=re.M)
    s = re.sub(r"^[ \t]*(?:#{1,6}|>|[-*+]|\d+[.)])[ \t]+(?:\[.\][ \t]+)?", "", s, flags=re.M)
    s = " ".join(re.sub(r"[*`~=]{1,3}", "", s).split())
    return s if len(s) <= size else s[:size].rsplit(" ", 1)[0] + "…"


# ---------- the schedule ----------

def _terms(db: Session, user_id: str) -> dict[str, models.Term]:
    return {t.name: t for t in db.query(models.Term).filter(models.Term.owner_id == user_id)}


def meetings(klass: models.ClassModel, term: models.Term | None) -> list[datetime.date]:
    """Every class meeting in the term, like lectures.js. A date's place in the list is its lecture number."""
    if not term or not term.start_date or not term.end_date or (term.end_date - term.start_date).days > MAX_TERM_DAYS:
        return []
    days = digest.meeting_weekdays(klass.meeting_days)
    if not days:
        return []
    span = (term.end_date - term.start_date).days
    dates = (term.start_date + datetime.timedelta(days=i) for i in range(span + 1))
    return [d for d in dates if d.weekday() in days and not digest._day_off(term, d)]


def _over(term: models.Term | None) -> bool:
    return bool(term and term.end_date and max(term.end_date, term.finals_end or term.end_date) < today())


def current_term(db: Session, user_id: str) -> str:
    """The semester under way, or the next one, or the last one a class is in."""
    now = today()
    dated = [t for t in _terms(db, user_id).values() if t.start_date and t.end_date]
    open_ = sorted((t for t in dated if not _over(t)), key=lambda t: (t.start_date > now, t.start_date))
    if open_:
        return open_[0].name
    last = db.query(models.ClassModel).filter(models.ClassModel.owner_id == user_id, models.ClassModel.term != "") \
        .order_by(models.ClassModel.archived, models.ClassModel.created_at.desc()).first()
    return last.term if last else ""


# ---------- folders ----------

def _folders(db: Session, user_id: str) -> list[models.NoteFolder]:
    return db.query(models.NoteFolder).filter(models.NoteFolder.owner_id == user_id).all()


def _fits(name: str, wanted: str) -> bool:
    return name == wanted or re.fullmatch(re.escape(wanted) + r" \(\d+\)", name) is not None


def _name_folder(f: models.NoteFolder, wanted: str, taken: set[str]) -> None:
    if not (f.name and _fits(f.name, wanted) and _key(f.name) not in taken):
        f.name = _unique(wanted, taken)


def term_folder(db: Session, user_id: str, term: str) -> models.NoteFolder:
    term = " ".join((term or "").split())
    rows = [f for f in _folders(db, user_id) if f.kind == "term"]
    f = next((f for f in rows if f.term == term), None)
    if f is None:
        f = models.NoteFolder(owner_id=user_id, kind="term", term=term, name="")
        # "CourseLoad" is the folder the older one-way sync writes to.
        _name_folder(f, safe(term) if term else NO_TERM, {_key(x.name) for x in rows} | {_key(GENERATED)})
        db.add(f)
        db.flush()
    return f


def class_folder(db: Session, klass: models.ClassModel) -> models.NoteFolder:
    """The class's folder, made if it has none, with its name and semester brought up to date."""
    parent = term_folder(db, klass.owner_id, klass.term or "")
    rows = [f for f in _folders(db, klass.owner_id) if f.kind == "class"]
    f = next((f for f in rows if f.class_id == klass.id), None)
    if f is None:
        f = models.NoteFolder(owner_id=klass.owner_id, kind="class", class_id=klass.id, name="")
        db.add(f)
    f.term = parent.term
    taken = {_key(x.name) for x in rows if x is not f and x.term == parent.term} | {_key(GENERAL), _key(GENERATED)}
    # Folders you made yourself in the semester's folder.
    taken |= {_key(n.path.split("/")[0]) for n in db.query(models.Note).filter(
        models.Note.folder_id == parent.id, models.Note.deleted_at.is_(None)) if "/" in n.path}
    _name_folder(f, safe(klass.name), taken)
    db.flush()
    return f


def layout(db: Session, user_id: str) -> list[dict]:
    """Every folder with its path in the vault, semesters first."""
    rows = _folders(db, user_id)
    parents = {f.term: f for f in rows if f.kind == "term"}
    out = [{"id": f.id, "kind": "term", "term": f.term, "class_id": None, "path": f.name}
           for f in sorted(parents.values(), key=lambda f: f.name)]
    for f in sorted((f for f in rows if f.kind == "class"), key=lambda f: f.name):
        if f.term in parents:
            out.append({"id": f.id, "kind": "class", "term": f.term, "class_id": f.class_id,
                        "path": f"{parents[f.term].name}/{f.name}"})
    return out


# ---------- changing notes ----------

def _paths(db: Session, folder_id: str, but: str | None = None) -> set[str]:
    db.flush()
    return {_key(n.path) for n in db.query(models.Note).filter(
        models.Note.folder_id == folder_id, models.Note.deleted_at.is_(None)) if n.id != but}


def _place(db: Session, n: models.Note, folder_id: str, path: str) -> None:
    n.folder_id = folder_id
    n.path = _unique(path[:-3], _paths(db, folder_id, n.id), ".md")


def _lecture_path(klass: models.ClassModel, date: datetime.date) -> str:
    return f"{LECTURES}/{safe(f'{date.isoformat()} {klass.name}')}.md"


def _touch(n: models.Note, rev: int, body: bool = False) -> None:
    n.rev = rev
    if body:
        n.body_rev = rev
        n.updated_at = datetime.datetime.utcnow()


def _new_lecture(db: Session, klass: models.ClassModel, folder: models.NoteFolder, date: datetime.date, rev: int) -> models.Note:
    n = models.Note(owner_id=klass.owner_id, folder_id=folder.id, class_id=klass.id, kind="lecture", date=date,
                    path="", auto_named=True, body="")
    db.add(n)
    _place(db, n, folder.id, _lecture_path(klass, date))
    _touch(n, rev, body=True)
    return n


def _remove(n: models.Note, rev: int, off_schedule: bool = False) -> None:
    n.deleted_at, n.off_schedule = datetime.datetime.utcnow(), off_schedule
    _touch(n, rev)


def _revive(db: Session, n: models.Note, rev: int) -> None:
    if n.kind == "lecture" and lecture_note(db, n.owner_id, n.class_id, n.date) is not None:
        n.kind = "note"  # that day has a new one
    n.deleted_at, n.off_schedule = None, False
    _place(db, n, n.folder_id, n.path)
    _touch(n, rev)


def reconcile(db: Session, user_id: str) -> None:
    """Bring folders and blank lecture notes in line with the classes and semesters. Safe to run any time."""
    rev = next_rev(db, user_id)
    terms = _terms(db, user_id)
    classes = db.query(models.ClassModel).filter(models.ClassModel.owner_id == user_id) \
        .order_by(models.ClassModel.created_at, models.ClassModel.id).all()
    has_folder = {f.class_id for f in _folders(db, user_id) if f.kind == "class"}
    for c in classes:
        term = terms.get(c.term)
        live = not c.archived and not _over(term)
        if not live and c.id not in has_folder:
            continue
        folder = class_folder(db, c)
        if not live:
            continue
        due = set(meetings(c, term))
        lectures: dict[datetime.date, list[models.Note]] = {}
        for n in db.query(models.Note).filter(models.Note.owner_id == user_id, models.Note.class_id == c.id,
                                              models.Note.kind == "lecture").all():
            lectures.setdefault(n.date, []).append(n)
        for date, found in lectures.items():
            for n in found:
                if n.deleted_at or not n.auto_named or not is_blank(n):
                    continue
                if date not in due:
                    _remove(n, rev, off_schedule=True)
                elif n.path != (path := _lecture_path(c, date)) and _key(path) not in _paths(db, folder.id, n.id):
                    n.path = path  # the class was renamed
                    _touch(n, rev)
        for date in sorted(due):
            found = lectures.get(date, [])
            if any(not n.deleted_at or not n.off_schedule for n in found):
                continue  # there already, or you deleted it yourself
            if found:
                found[0].folder_id, found[0].path = folder.id, _lecture_path(c, date)
                _revive(db, found[0], rev)
            else:
                _new_lecture(db, c, folder, date, rev)
    _drop_empty_terms(db, user_id, {c.term or "" for c in classes} | set(terms))
    db.commit()


def reconcile_everyone(db: Session) -> None:
    for (user_id,) in db.query(models.User.id).all():
        reconcile(db, user_id)


def _drop_empty_terms(db: Session, user_id: str, used: set[str]) -> None:
    """A semester nothing is in any more, such as one that was merged into another."""
    db.flush()
    rows = _folders(db, user_id)
    for f in rows:
        if f.kind == "term" and f.term not in used and not any(x.kind == "class" and x.term == f.term for x in rows) \
                and not db.query(models.Note.id).filter(models.Note.folder_id == f.id).first() \
                and not db.query(models.Drawing.id).filter(models.Drawing.owner_id == user_id, models.Drawing.class_id.is_(None),
                                                           models.Drawing.term == f.term, models.Drawing.deleted_at.is_(None)).first():
            db.delete(f)


def term_renamed(db: Session, user_id: str, old: str, new: str) -> None:
    """Called with the rename, before it's committed. A semester renamed onto another is merged into it."""
    rev = next_rev(db, user_id)
    rows = {f.term: f for f in _folders(db, user_id) if f.kind == "term"}
    f, target = rows.get(old), rows.get(new)
    if f is None:
        return
    if target is None:
        f.term = new
        taken = {_key(x.name) for x in rows.values() if x is not f} | {_key(GENERATED)}
        _name_folder(f, safe(new), taken)
    else:
        for n in db.query(models.Note).filter(models.Note.folder_id == f.id).all():
            _place(db, n, target.id, n.path)
            _touch(n, rev)
    for c in db.query(models.NoteFolder).filter(models.NoteFolder.owner_id == user_id, models.NoteFolder.kind == "class",
                                                models.NoteFolder.term == old):
        c.term = new
    db.flush()
    if target is not None:
        db.delete(f)
        db.flush()


def class_deleted(db: Session, klass: models.ClassModel) -> None:
    """Called before a class is deleted: its blank notes go, the rest move to the semester's General."""
    f = db.query(models.NoteFolder).filter(models.NoteFolder.class_id == klass.id).first()
    if f is None:
        return
    rev = next_rev(db, klass.owner_id)
    general = term_folder(db, klass.owner_id, f.term)
    for n in db.query(models.Note).filter(models.Note.class_id == klass.id).all():
        if not n.deleted_at and is_blank(n):
            _remove(n, rev, off_schedule=True)
        _place(db, n, general.id, f"{GENERAL}/{f.name}/{n.path}")
        n.class_id, n.kind, n.auto_named = None, "note", False
        _touch(n, rev)
    db.flush()
    db.delete(f)
    db.flush()


def _get(db: Session, user_id: str, note_id: str) -> models.Note | None:
    return db.query(models.Note).filter(models.Note.id == note_id, models.Note.owner_id == user_id).first()


def _get_folder(db: Session, user_id: str, folder_id: str) -> models.NoteFolder:
    f = db.query(models.NoteFolder).filter(models.NoteFolder.id == folder_id, models.NoteFolder.owner_id == user_id).first()
    if f is None:
        raise NoteError("That folder isn't there any more.")
    return f


def _check_place(db: Session, folder: models.NoteFolder, path: str) -> str:
    path = clean_path(path)
    if folder.kind == "term" and "/" in path:
        first = _key(path.split("/")[0])
        if any(f.kind == "class" and f.term == folder.term and _key(f.name) == first for f in _folders(db, folder.owner_id)):
            raise NoteError("That's a class's folder.")
    return path


def _save_copy(db: Session, n: models.Note, body: str, client: str, rev: int) -> models.Note:
    for c in db.query(models.Note).filter(models.Note.copy_of == n.id, models.Note.deleted_at.is_(None)):
        if c.body == body:
            return c  # the same save, sent twice
    c = models.Note(owner_id=n.owner_id, folder_id=n.folder_id, class_id=n.class_id, kind="note", date=n.date, path="",
                    body=body, copy_of=n.id, last_client=client)
    db.add(c)
    _place(db, c, n.folder_id, f"{n.path[:-3]} (other copy).md")
    _touch(c, rev, body=True)
    return c


def _write(db: Session, n: models.Note, body: str, base: int, client: str, rev: int) -> models.Note | None:
    """Save new text, unless the note's text changed after `base` (-1: written without having seen the note). Then it's saved as another copy, which is returned."""
    if body == n.body:
        return None
    resent = bool(client) and n.last_client == client and n.last_base == base and base >= 0
    if (n.body_rev or 0) > base and not resent and not is_blank(n):
        # Nothing to keep if this side is blank.
        return _save_copy(db, n, body, client, rev) if body.strip() else None
    n.body, n.last_client, n.last_base = body, client, base
    _touch(n, rev, body=True)
    return None


_LECTURE_FILE = re.compile(rf"{LECTURES}/(\d{{4}}-\d{{2}}-\d{{2}})\b[^/]*\.md", re.I)


def create(db: Session, user_id: str, *, note_id: str | None = None, folder_id: str | None = None, path: str | None = None,
           class_id: str | None = None, term: str | None = None, title: str = "", body: str = "", client: str = "",
           ) -> tuple[models.Note, models.Note | None]:
    """A new note: at a path in a folder (from the Mac), or with a title in a class or a semester's General."""
    rev = next_rev(db, user_id)
    body = check_body(body)
    if note_id:
        old = db.get(models.Note, note_id)
        if old is not None:
            if old.owner_id != user_id:
                raise NoteError("That note can't be made.")
            return old, _write(db, old, body, old.body_rev if old.last_client == client else 0, client, rev)  # sent twice
    if folder_id:
        folder = _get_folder(db, user_id, folder_id)
        path = _check_place(db, folder, path or "")
        there = next((n for n in db.query(models.Note).filter(
            models.Note.folder_id == folder.id, models.Note.deleted_at.is_(None)) if _key(n.path) == _key(path)), None)
        if there is not None:
            return there, _write(db, there, body, -1, client, rev)  # -1: it started from no version of this note
        exact = True
    else:
        if class_id:
            klass = db.query(models.ClassModel).filter(models.ClassModel.id == class_id, models.ClassModel.owner_id == user_id).first()
            if klass is None:
                raise NoteError("That class isn't there any more.")
            folder, where = class_folder(db, klass), ""
        else:
            folder, where = term_folder(db, user_id, current_term(db, user_id) if term is None else term), GENERAL + "/"
        path, exact = f"{where}{safe(title) if title.strip() else 'Untitled'}.md", False
    n = models.Note(owner_id=user_id, folder_id=folder.id, class_id=folder.class_id, kind="note", date=today(), path="",
                    body=body, last_client=client)
    if note_id:
        n.id = note_id
    if exact and folder.kind == "class" and (m := _LECTURE_FILE.fullmatch(path)):
        try:
            date = datetime.date.fromisoformat(m.group(1))
        except ValueError:
            date = None
        if date and lecture_note(db, user_id, folder.class_id, date) is None:
            n.kind, n.date = "lecture", date
    db.add(n)
    _place(db, n, folder.id, path)
    _touch(n, rev, body=True)
    return n, None


def lecture_note(db: Session, user_id: str, class_id: str, date: datetime.date) -> models.Note | None:
    db.flush()
    return db.query(models.Note).filter(
        models.Note.owner_id == user_id, models.Note.class_id == class_id, models.Note.kind == "lecture",
        models.Note.date == date, models.Note.deleted_at.is_(None)).order_by(models.Note.created_at).first()


def open_lecture(db: Session, klass: models.ClassModel, date: datetime.date) -> models.Note:
    """The note for a class on a day, made if there isn't one (an extra session, or a class from before notes)."""
    n = lecture_note(db, klass.owner_id, klass.id, date)
    if n is not None:
        return n
    rev = next_rev(db, klass.owner_id)
    return lecture_note(db, klass.owner_id, klass.id, date) or _new_lecture(db, klass, class_folder(db, klass), date, rev)


def save(db: Session, user_id: str, note_id: str, *, body: str | None = None, base: int | None = None, client: str = "",
         title: str | None = None, folder_id: str | None = None, path: str | None = None,
         move: tuple[str | None, str | None] | None = None) -> tuple[models.Note, models.Note | None]:
    """Change a note's text, name or place. Returns it, and the other copy if there was a clash.
    Saving to a deleted note brings it back: writing wins over deleting."""
    rev = next_rev(db, user_id)
    n = _get(db, user_id, note_id)
    if n is None:
        raise LookupError(note_id)
    copy = None
    if body is not None:
        body = check_body(body)
        if n.deleted_at:
            if not body.strip():
                return n, None
            _revive(db, n, rev)
        copy = _write(db, n, body, -1 if base is None else base, client, rev)
    before = (n.folder_id, n.path)
    if path is not None:
        folder = _get_folder(db, user_id, folder_id or n.folder_id)
        path = _check_place(db, folder, path)
        if (folder.id, path) != before:
            _place(db, n, folder.id, path)
            _changed_folder(n, folder)
    elif title is not None and title.strip() and safe(title) != title_of(n.path):
        where = n.path.rsplit("/", 1)[0] + "/" if "/" in n.path else ""
        _place(db, n, n.folder_id, f"{where}{safe(title)}.md")
    if move is not None:
        class_id, term = move
        if class_id:
            klass = db.query(models.ClassModel).filter(models.ClassModel.id == class_id, models.ClassModel.owner_id == user_id).first()
            if klass is None:
                raise NoteError("That class isn't there any more.")
            folder, where = class_folder(db, klass), ""
        else:
            folder, where = term_folder(db, user_id, current_term(db, user_id) if term is None else term), GENERAL + "/"
        if folder.id != n.folder_id:
            _place(db, n, folder.id, where + n.path.rsplit("/", 1)[-1])
            _changed_folder(n, folder)
    if (n.folder_id, n.path) != before:
        n.auto_named = False
        _touch(n, rev)
    return n, copy


def _changed_folder(n: models.Note, folder: models.NoteFolder) -> None:
    if n.class_id != folder.class_id:
        n.class_id, n.kind = folder.class_id, "note"


def delete(db: Session, user_id: str, note_id: str, base: int | None = None) -> models.Note:
    rev = next_rev(db, user_id)
    n = _get(db, user_id, note_id)
    if n is None:
        raise LookupError(note_id)
    if n.deleted_at:
        n.off_schedule = False
        return n
    if base is not None and (n.body_rev or 0) > base and not is_blank(n):
        raise Stale()
    _remove(n, rev)
    return n


def restore(db: Session, user_id: str, note_id: str) -> models.Note:
    rev = next_rev(db, user_id)
    n = _get(db, user_id, note_id)
    if n is None:
        raise LookupError(note_id)
    if n.deleted_at:
        _revive(db, n, rev)
    return n


def purge(db: Session) -> None:
    """Forget the text of notes deleted over 30 days ago. The marker stays for Macs that haven't synced since."""
    old = datetime.datetime.utcnow() - datetime.timedelta(days=KEEP_DAYS)
    db.query(models.Note).filter(models.Note.deleted_at < old, models.Note.body != "").update({"body": ""}, synchronize_session=False)
    db.commit()


# ---------- reading ----------

def numbers(db: Session, user_id: str) -> dict[tuple[str, datetime.date], int]:
    """{(class id, date): lecture number} for every class meeting."""
    terms = _terms(db, user_id)
    return {(c.id, d): i for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == user_id)
            for i, d in enumerate(meetings(c, terms.get(c.term)), 1)}


def note_out(n: models.Note, folders: dict[str, models.NoteFolder], numbered: dict, body: bool = False) -> dict:
    f = folders.get(n.folder_id)
    text = plain(n.body)
    number = numbered.get((n.class_id, n.date)) if n.kind == "lecture" else None
    out = {
        "id": n.id, "folder_id": n.folder_id, "class_id": n.class_id, "term": f.term if f else "",
        "kind": n.kind, "date": n.date, "number": number, "scheduled": n.kind != "lecture" or number is not None,
        "path": n.path, "title": title_of(n.path), "written": not is_blank(n), "words": len(text.split()),
        "chars": len(text), "preview": preview(n.body), "rev": n.rev or 0, "body_rev": n.body_rev or 0,
        "copy_of": n.copy_of, "created_at": n.created_at, "updated_at": n.updated_at, "deleted_at": n.deleted_at,
    }
    if body:
        out["body"] = n.body or ""
    return out


def out(db: Session, user_id: str, rows: list[models.Note], body: bool = False) -> list[dict]:
    folders, numbered = {f.id: f for f in _folders(db, user_id)}, numbers(db, user_id)
    return [note_out(n, folders, numbered, body) for n in rows]


def for_class(db: Session, user_id: str, class_id: str) -> list[models.Note]:
    """The class's notes with something written in them, by date. These can go in a study guide."""
    rows = db.query(models.Note).filter(models.Note.owner_id == user_id, models.Note.class_id == class_id,
                                        models.Note.deleted_at.is_(None)).order_by(models.Note.date, models.Note.path).all()
    return [n for n in rows if plain(n.body)]
