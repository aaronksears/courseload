"""End of semester: download everything from a term as one zip, then free up
space by deleting that term's photos.

The zip has a folder per class with its assignments (a spreadsheet plus attached
files), and each lecture's summary, transcript, audio and photos.

Whiteboard photos (models.RecordingPhoto) come from the phone app; this file
looks them up with getattr so it works on servers that don't have them yet.
"""
import csv
import datetime
import io
import json
import os
import re
import shutil
import tempfile
import zipfile

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session
from starlette.background import BackgroundTask

from .. import auth, drawings, models, notes, recording_files
from ..database import DATA_DIR, get_db
from ..transcript_export import to_text
from .files import _disk_path as file_path
from .recordings import _attachment

router = APIRouter(prefix="/api/semester", tags=["semester"])

NO_TERM = "No term"


def _photo_model():
    return getattr(models, "RecordingPhoto", None)


def _photo_path(photo) -> str | None:
    fn = getattr(recording_files, "photo_path", None)
    return fn(photo) if fn else None


def _safe(name: str, fallback: str = "Untitled") -> str:
    name = re.sub(r'[\\/:*?"<>|\r\n\t]+', " ", name or "").strip(" .")
    return (name or fallback)[:90]


def _term(c: models.ClassModel) -> str:
    return (c.term or "").strip() or NO_TERM


def _is_image(f: models.AssignmentFile) -> bool:
    return (f.content_type or "").startswith("image/")


def _classes(db: Session, user: models.User, term: str | None = None) -> list[models.ClassModel]:
    rows = db.query(models.ClassModel).filter(models.ClassModel.owner_id == user.id).order_by(models.ClassModel.name).all()
    return [c for c in rows if term is None or _term(c) == term]


def _photos(db: Session, user: models.User, class_ids: set[str]) -> list:
    Photo = _photo_model()
    if Photo is None or not class_ids:
        return []
    q = db.query(Photo).join(models.Recording, models.Recording.id == Photo.recording_id).filter(
        Photo.owner_id == user.id, models.Recording.class_id.in_(class_ids))
    if hasattr(Photo, "deleted_at"):
        q = q.filter(Photo.deleted_at.is_(None))
    return q.all()


@router.get("/terms")
def terms(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Each term with what a download would hold and what deleting photos would free."""
    out: dict[str, dict] = {}
    by_term: dict[str, set[str]] = {}
    for c in _classes(db, current_user):
        t = out.setdefault(_term(c), {"term": _term(c), "classes": 0, "archived": True, "assignments": 0,
                                      "files": 0, "file_bytes": 0, "lectures": 0, "audio_bytes": 0,
                                      "photos": 0, "photo_bytes": 0})
        by_term.setdefault(_term(c), set()).add(c.id)
        t["classes"] += 1
        t["archived"] = t["archived"] and bool(c.archived)
        for a in c.assignments:
            t["assignments"] += 1
            for f in a.files:
                t["files"] += 1
                t["file_bytes"] += f.size or 0
                if _is_image(f):
                    t["photos"] += 1
                    t["photo_bytes"] += f.size or 0
        for r in db.query(models.Recording).filter(models.Recording.class_id == c.id):
            t["lectures"] += 1
            t["audio_bytes"] += sum(p.size or 0 for p in r.parts if not p.audio_deleted_at)
    for name, ids in by_term.items():
        for p in _photos(db, current_user, ids):
            out[name]["photos"] += 1
            out[name]["photo_bytes"] += getattr(p, "size", 0) or 0
    return sorted(out.values(), key=lambda t: (t["term"] == NO_TERM, t["term"]))


def _assignments_csv(assignments: list[models.Assignment]) -> str:
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow(["Title", "Type", "Due date", "Due time", "Status", "Progress", "Points", "Checklist", "Notes", "Link"])
    for a in assignments:
        checklist = "; ".join(("[x] " if s.done else "[ ] ") + s.title for s in a.subtasks)
        w.writerow([a.title, a.type, a.due_date.isoformat() if a.due_date else "", a.due_time, a.status.replace("_", " "),
                    f"{a.progress or 0}%", a.points, checklist, a.description, a.external_url])
    return buf.getvalue()


def _class_info(c: models.ClassModel) -> str:
    rows = [("Course", " ".join(x for x in [c.class_number, c.section and f"section {c.section}"] if x)),
            ("Professor", c.professor), ("Meets", " ".join(x for x in [c.meeting_days, c.start_time and f"{c.start_time}-{c.end_time}"] if x)),
            ("Room", " ".join(x for x in [c.location, c.room] if x)), ("Term", c.term), ("Credits", c.credits),
            ("Website", c.site_url)]
    lines = [f"# {c.name}", ""] + [f"- **{k}:** {v}" for k, v in rows if v]
    if c.notes:
        lines += ["", "## Notes", "", c.notes]
    return "\n".join(lines) + "\n"


class _Names:
    """Keeps names in the zip unique."""

    def __init__(self):
        self.used = set()

    def __call__(self, path: str) -> str:
        base, ext = os.path.splitext(path)
        name, n = path, 2
        while name.lower() in self.used:
            name = f"{base} ({n}){ext}"
            n += 1
        self.used.add(name.lower())
        return name


def _ts(sec: float) -> str:
    s = int(sec or 0)
    return f"{s // 3600}-{s % 3600 // 60:02d}-{s % 60:02d}" if s >= 3600 else f"{s // 60:02d}-{s % 60:02d}"


def build_zip(db: Session, user: models.User, term: str, include_audio: bool, zip_path: str) -> int:
    classes = _classes(db, user, term)
    if not classes:
        raise HTTPException(404, "No classes in that term")
    root = _safe(f"CourseLoad - {term}")
    unique = _Names()
    count = 0
    photos_by_rec: dict[str, list] = {}
    for p in _photos(db, user, {c.id for c in classes}):
        photos_by_rec.setdefault(p.recording_id, []).append(p)

    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_DEFLATED, allowZip64=True) as z:
        def text(path, body):
            nonlocal count
            z.writestr(unique(f"{root}/{path}"), body)
            count += 1

        def copy(path, src):
            nonlocal count
            if src and os.path.exists(src):
                # Audio and photos are already compressed; storing them is much faster.
                z.write(src, arcname=unique(f"{root}/{path}"), compress_type=zipfile.ZIP_STORED)
                count += 1

        folders = [f for f in notes.layout(db, user.id) if f["term"] == ("" if term == NO_TERM else term)]
        written = {}
        for n in db.query(models.Note).filter(models.Note.owner_id == user.id, models.Note.deleted_at.is_(None)):
            if not notes.is_blank(n):
                written.setdefault(n.folder_id, []).append(n)
        for f in folders:
            if f["kind"] == "term":  # General, and any folders you made beside it
                for n in written.get(f["id"], []):
                    text(f"Notes/{n.path}", n.body)

        ids = {c.id for c in classes}
        for d in drawings.pages(db, user.id):  # handwriting, as PDFs
            if d.class_id in ids or not d.class_id and (d.term or "") == ("" if term == NO_TERM else term):
                klass = next((c for c in classes if c.id == d.class_id), None)
                copy(f"{_safe(klass.name, 'Class') if klass else 'Notes'}/Handwriting/{_safe(drawings.name_of(db, d))}.pdf", drawings.path(d, "pdf"))

        for c in classes:
            folder = _safe(c.name, "Class")
            for f in folders:
                if f["class_id"] == c.id:
                    for n in written.get(f["id"], []):
                        text(f"{folder}/Notes/{n.path}", n.body)
            text(f"{folder}/Class info.md", _class_info(c))
            assignments = sorted(c.assignments, key=lambda a: (a.due_date, a.title.lower()))
            if assignments:
                text(f"{folder}/Assignments.csv", _assignments_csv(assignments))
            for a in assignments:
                for f in sorted(a.files, key=lambda f: f.created_at):
                    sub = _safe(f"{a.due_date.isoformat()} {a.title}")
                    copy(f"{folder}/Assignment files/{sub}/{_safe(f.filename, 'file')}", file_path(f))

            recs = db.query(models.Recording).filter(models.Recording.class_id == c.id, models.Recording.owner_id == user.id) \
                .order_by(models.Recording.date, models.Recording.created_at).all()
            for r in recs:
                lec = f"{folder}/Lectures/{_safe(f'{r.date.isoformat()} {r.title}')}"
                if r.summary_md:
                    text(f"{lec}/Summary.md", f"# {r.title or 'Lecture'} ({r.date.isoformat()})\n\n{r.summary_md}\n")
                if any(p.lines for p in r.parts):
                    text(f"{lec}/Transcript.txt", to_text(r, json.loads(r.speaker_names or "{}")))
                if include_audio:
                    live = [p for p in r.parts if not p.audio_deleted_at]
                    for n, p in enumerate(live, start=1):
                        label = "Audio" + (f" part {n}" if len(live) > 1 else "")
                        copy(f"{lec}/{label}.{p.ext}", recording_files.audio_path(p))
                for p in sorted(photos_by_rec.get(r.id, []), key=lambda p: getattr(p, "at_sec", 0) or 0):
                    caption = getattr(p, "caption", "") or ""
                    name = _safe(f"{_ts(getattr(p, 'at_sec', 0))} {caption}".strip(), "photo")
                    copy(f"{lec}/Photos/{name}.{getattr(p, 'ext', 'jpg') or 'jpg'}", _photo_path(p))
    return count


def _estimate(db: Session, user: models.User, term: str, include_audio: bool) -> int:
    for t in terms(user, db):
        if t["term"] == term:
            return t["file_bytes"] + t["photo_bytes"] + (t["audio_bytes"] if include_audio else 0)
    return 0


@router.get("/export.zip")
def export(term: str, audio: bool = True, current_user: models.User = Depends(auth.get_current_user),
           db: Session = Depends(get_db)):
    tmp_dir = os.path.join(DATA_DIR, "tmp")
    os.makedirs(tmp_dir, exist_ok=True)
    need = _estimate(db, current_user, term, audio)
    if shutil.disk_usage(tmp_dir).free < need * 1.1 + 50 * 1024 * 1024:
        raise HTTPException(507, "There isn't enough free space on the server to build this download. "
                                 "Try it without audio, or grow the disk in Proxmox.")
    fd, zip_path = tempfile.mkstemp(suffix=".zip", dir=tmp_dir)
    os.close(fd)
    try:
        build_zip(db, current_user, term, audio, zip_path)
    except BaseException:
        os.remove(zip_path)
        raise
    return FileResponse(zip_path, media_type="application/zip", headers=_attachment(f"CourseLoad - {term}.zip"),
                        background=BackgroundTask(os.remove, zip_path))


@router.delete("/photos")
def delete_photos(term: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Delete the term's lecture photos and images attached to assignments.
    Everything else (notes, transcripts, summaries, other files) is kept."""
    classes = _classes(db, current_user, term)
    deleted, freed = 0, 0
    for c in classes:
        for a in c.assignments:
            for f in list(a.files):
                if _is_image(f):
                    deleted += 1
                    freed += f.size or 0
                    db.delete(f)  # files.py removes it from disk
    for p in _photos(db, current_user, {c.id for c in classes}):
        path = _photo_path(p)
        if path:
            try:
                os.remove(path)
            except FileNotFoundError:
                pass
        deleted += 1
        freed += getattr(p, "size", 0) or 0
        if hasattr(p, "deleted_at"):
            p.deleted_at = datetime.datetime.utcnow()
        else:
            db.delete(p)
    db.commit()
    return {"deleted": deleted, "bytes": freed}
