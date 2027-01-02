"""Exam study guides, class materials, and read-only share links."""
import datetime
import json
import os
import secrets
import uuid
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, Response
from pydantic import BaseModel, Field
from sqlalchemy import event
from sqlalchemy.orm import Session

from .. import auth, family, models, notes, share_page, study_guides, summaries
from ..database import get_db
from .classes import get_owned_class
from .claude import _job_out

router = APIRouter(prefix="/api", tags=["study"])
public = APIRouter(tags=["share"])

MAX_MATERIAL_BYTES = int(os.environ.get("MAX_MATERIAL_MB", "50")) * 1024 * 1024
INLINE_TYPES = {"application/pdf", "image/png", "image/jpeg", "image/gif", "image/webp", "text/plain"}
MAX_TEXT_CHARS = 2_000_000  # about 300k words, far past any reading
# The address people outside your network use, e.g. your Cloudflare Tunnel's
# https://homework.example.com. Share links are built on it; without it the app
# uses whatever address you opened it at.
PUBLIC_URL = os.environ.get("PUBLIC_URL", "").strip().rstrip("/")


@event.listens_for(models.ClassMaterial, "after_delete")
def _remove_material_file(mapper, connection, target):
    if target.stored_name:
        try:
            os.remove(study_guides.material_path(target))
        except FileNotFoundError:
            pass


def _owned(model, obj_id: str, db: Session, user: models.User, what: str):
    obj = db.query(model).filter(model.id == obj_id, model.owner_id == user.id).first()
    if not obj:
        raise HTTPException(status_code=404, detail=f"{what} not found")
    return obj


def _owned_exam(exam_id: str, db: Session, user: models.User) -> models.Assignment:
    exam = _owned(models.Assignment, exam_id, db, user, "Exam")
    if exam.type not in study_guides.EXAM_TYPES:
        raise HTTPException(status_code=400, detail="Study guides are for exams and quizzes.")
    return exam


def _exam_out(a: models.Assignment) -> dict:
    return {"id": a.id, "title": a.title, "type": a.type, "due_date": a.due_date, "window_start": a.window_start,
            "date": study_guides.anchor(a), "status": a.status}


def _lecture_out(r: models.Recording) -> dict:
    summary_words = len((r.summary_md or "").split())
    transcript_words = study_guides.lecture_words(r, "transcripts")[0] if study_guides.has_transcript(r) else 0
    return {"id": r.id, "title": r.title or "Lecture", "date": r.date, "kind": r.kind,
            "has_summary": bool((r.summary_md or "").strip()), "has_transcript": study_guides.has_transcript(r),
            "summary_words": summary_words, "transcript_words": transcript_words,
            "summary_chars": len((r.summary_md or "").strip()),
            "transcript_chars": study_guides.lecture_chars(r, "transcripts") if transcript_words else 0}


def _guide_out(g: models.StudyGuide, db: Session, user: models.User) -> dict:
    exam = db.get(models.Assignment, g.exam_id) if g.exam_id else None
    start, end = study_guides.default_range(db, user, exam) if exam else (None, None)
    shares = db.query(models.ShareLink).filter(models.ShareLink.kind == "study_guide",
                                               models.ShareLink.target_id == g.id).count()
    return {
        "id": g.id, "class_id": g.class_id, "exam": _exam_out(exam) if exam else None, "title": g.title,
        "source": g.source or "summaries", "recording_ids": study_guides._ids(g.recording_ids),
        "material_ids": study_guides._ids(g.material_ids),
        # Until some are picked, the ones from the days the exam covers. The app sends its picks before building.
        "note_ids": study_guides._ids(g.note_ids) if g.note_ids is not None else study_guides.default_notes(g, db, user),
        "instructions": g.instructions or "",
        "default_instructions": study_guides.DEFAULT_INSTRUCTIONS, "status": g.status or "none",
        "content_md": g.content_md or "", "edited": bool(g.edited), "built_at": g.built_at,
        "updated_at": g.updated_at, "lectures": study_guides.lecture_links(g, db),
        "default_start": start, "default_end": end, "share_count": shares,
    }


# ---------- the class's study page ----------

@router.get("/classes/{class_id}/study")
def class_study(class_id: str, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    klass = get_owned_class(class_id, db, current_user)
    guides = {g.exam_id: g for g in db.query(models.StudyGuide).filter(
        models.StudyGuide.owner_id == current_user.id, models.StudyGuide.class_id == klass.id)}
    lectures = study_guides.class_lectures(db, current_user, klass.id)
    exams = []
    for e in study_guides.class_exams(db, current_user, klass.id):
        g = guides.get(e.id)
        start, end = study_guides.default_range(db, current_user, e)
        exams.append({**_exam_out(e), "default_start": start, "default_end": end,
                      "lectures_in_range": sum(1 for r in lectures if study_guides.in_range(r, start, end)),
                      "guide": {"id": g.id, "status": g.status, "built_at": g.built_at} if g else None})
    materials = db.query(models.ClassMaterial).filter(
        models.ClassMaterial.owner_id == current_user.id, models.ClassMaterial.class_id == klass.id,
    ).order_by(models.ClassMaterial.created_at.desc()).all()
    numbered = notes.numbers(db, current_user.id)
    return {"exams": exams, "materials": [study_guides.material_out(m) for m in materials],
            "notes": [{"id": n.id, "title": notes.title_of(n.path), "date": n.date, "kind": n.kind,
                       "number": numbered.get((n.class_id, n.date)),
                       "words": len((t := notes.plain(n.body)).split()), "chars": len(t)}
                      for n in notes.for_class(db, current_user.id, klass.id)],
            "lectures": [_lecture_out(r) for r in lectures], "kinds": study_guides.MATERIAL_KINDS}


# ---------- class materials ----------

@router.get("/classes/{class_id}/materials")
def list_materials(class_id: str, lecture_date: Optional[datetime.date] = None,
                   current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """The class's files, or just the ones kept with one lecture."""
    klass = get_owned_class(class_id, db, current_user)
    m = models.ClassMaterial
    rows = db.query(m).filter(m.owner_id == current_user.id, m.class_id == klass.id)
    if lecture_date:
        rows = rows.filter(m.lecture_date == lecture_date)
    return [study_guides.material_out(x) for x in rows.order_by(m.created_at.desc())]


@router.post("/classes/{class_id}/materials")
async def upload_materials(class_id: str, files: list[UploadFile] = File(...), kind: str = Form("other"),
                           lecture_date: Optional[datetime.date] = Form(None),
                           current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    klass = get_owned_class(class_id, db, current_user)
    if kind not in study_guides.MATERIAL_KINDS:
        kind = "other"
    folder = os.path.join(study_guides.MATERIAL_DIR, current_user.id)
    os.makedirs(folder, exist_ok=True)
    saved = []
    for upload in files:
        stored = uuid.uuid4().hex
        path = os.path.join(folder, stored)
        size = 0
        with open(path, "wb") as out:
            while chunk := await upload.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_MATERIAL_BYTES:
                    out.close()
                    os.remove(path)
                    raise HTTPException(status_code=413, detail=f"{upload.filename} is larger than {MAX_MATERIAL_BYTES // (1024 * 1024)} MB.")
                out.write(chunk)
        name = os.path.basename(upload.filename or "file")[:200]
        text, note = study_guides.extract_text(path, name, upload.content_type or "")
        text = text[:MAX_TEXT_CHARS]
        m = models.ClassMaterial(owner_id=current_user.id, class_id=klass.id, kind=kind,
                                 title=os.path.splitext(name)[0], filename=name,
                                 content_type=upload.content_type or "application/octet-stream", size=size,
                                 stored_name=stored, text=text, words=len(text.split()), note=note,
                                 lecture_date=lecture_date)
        db.add(m)
        saved.append(m)
    db.commit()
    return [study_guides.material_out(m) for m in saved]


class MaterialTextIn(BaseModel):
    title: str = Field(min_length=1, max_length=200)
    kind: str = "notes"
    text: str = Field(min_length=1, max_length=MAX_TEXT_CHARS)


@router.post("/classes/{class_id}/materials/text")
def add_text_material(class_id: str, payload: MaterialTextIn, current_user: models.User = Depends(auth.get_current_user),
                      db: Session = Depends(get_db)):
    klass = get_owned_class(class_id, db, current_user)
    text = payload.text.strip()
    m = models.ClassMaterial(owner_id=current_user.id, class_id=klass.id,
                             kind=payload.kind if payload.kind in study_guides.MATERIAL_KINDS else "notes",
                             title=payload.title.strip(), content_type="text/plain", size=len(text.encode()),
                             text=text, words=len(text.split()))
    db.add(m)
    db.commit()
    return study_guides.material_out(m)


class MaterialPatch(BaseModel):
    title: Optional[str] = Field(default=None, max_length=200)
    kind: Optional[str] = None
    lecture_date: Optional[datetime.date] = None  # sent as null, it goes back to belonging to the whole class


@router.patch("/materials/{material_id}")
def update_material(material_id: str, payload: MaterialPatch, current_user: models.User = Depends(auth.get_current_user),
                    db: Session = Depends(get_db)):
    m = _owned(models.ClassMaterial, material_id, db, current_user, "Material")
    if payload.title is not None and payload.title.strip():
        m.title = payload.title.strip()
    if payload.kind in study_guides.MATERIAL_KINDS:
        m.kind = payload.kind
    if "lecture_date" in payload.model_fields_set:
        m.lecture_date = payload.lecture_date
    db.commit()
    return study_guides.material_out(m)


@router.delete("/materials/{material_id}")
def delete_material(material_id: str, current_user: models.User = Depends(auth.get_current_user),
                    db: Session = Depends(get_db)):
    m = _owned(models.ClassMaterial, material_id, db, current_user, "Material")
    db.delete(m)
    db.commit()
    return {"ok": True}


@router.get("/materials/{material_id}/file")
def material_file(material_id: str, current_user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    m = _owned(models.ClassMaterial, material_id, db, current_user, "Material")
    if not m.stored_name:
        return Response(m.text or "", media_type="text/plain; charset=utf-8",
                        headers={"Content-Disposition": "attachment; filename=\"notes.txt\""})
    path = study_guides.material_path(m)
    if not os.path.exists(path):
        raise HTTPException(status_code=404, detail="The file is missing from the server.")
    inline = m.content_type in INLINE_TYPES
    return FileResponse(path, media_type=m.content_type if inline else "application/octet-stream", filename=m.filename,
                        content_disposition_type="inline" if inline else "attachment")


# ---------- study guides ----------

@router.get("/exams/{exam_id}/guide")
def exam_guide(exam_id: str, current_user: models.User = Depends(auth.get_current_user),
               db: Session = Depends(get_db)):
    """The exam's study guide, made with the default lectures the first time it's opened."""
    exam = _owned_exam(exam_id, db, current_user)
    g = db.query(models.StudyGuide).filter(models.StudyGuide.owner_id == current_user.id,
                                           models.StudyGuide.exam_id == exam.id).first()
    if not g:
        start, end = study_guides.default_range(db, current_user, exam)
        picked = [r.id for r in study_guides.class_lectures(db, current_user, exam.class_id)
                  if study_guides.in_range(r, start, end)]
        g = models.StudyGuide(owner_id=current_user.id, class_id=exam.class_id, exam_id=exam.id, title=exam.title,
                              recording_ids=json.dumps(picked))
        db.add(g)
        db.commit()
    return _guide_out(g, db, current_user)


@router.get("/exams/{exam_id}/guide-status")
def exam_guide_status(exam_id: str, current_user: models.User = Depends(auth.get_current_user),
                      db: Session = Depends(get_db)):
    """For the exam's page: whether it has a guide yet, without making one."""
    exam = _owned_exam(exam_id, db, current_user)
    g = db.query(models.StudyGuide).filter(models.StudyGuide.owner_id == current_user.id,
                                           models.StudyGuide.exam_id == exam.id).first()
    lectures = study_guides.class_lectures(db, current_user, exam.class_id)
    start, end = study_guides.default_range(db, current_user, exam)
    return {"status": g.status if g else "none", "built_at": g.built_at if g else None,
            "lectures_in_range": sum(1 for r in lectures if study_guides.in_range(r, start, end))}


class GuidePatch(BaseModel):
    source: Optional[str] = None
    recording_ids: Optional[list[str]] = None
    material_ids: Optional[list[str]] = None
    note_ids: Optional[list[str]] = None
    instructions: Optional[str] = Field(default=None, max_length=20000)
    content_md: Optional[str] = Field(default=None, max_length=1_000_000)


@router.patch("/study-guides/{guide_id}")
def update_guide(guide_id: str, payload: GuidePatch, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    if payload.source is not None:
        if payload.source not in ("summaries", "transcripts"):
            raise HTTPException(status_code=400, detail="Pick summaries or transcripts.")
        g.source = payload.source
    if payload.recording_ids is not None:
        mine = {r.id for r in study_guides.class_lectures(db, current_user, g.class_id)}
        g.recording_ids = json.dumps([i for i in dict.fromkeys(payload.recording_ids) if i in mine])
    if payload.material_ids is not None:
        mine = {m.id for m in db.query(models.ClassMaterial.id).filter(
            models.ClassMaterial.owner_id == current_user.id, models.ClassMaterial.class_id == g.class_id)}
        g.material_ids = json.dumps([i for i in dict.fromkeys(payload.material_ids) if i in mine])
    if payload.note_ids is not None:
        mine = {n.id for n in notes.for_class(db, current_user.id, g.class_id)}
        g.note_ids = json.dumps([i for i in dict.fromkeys(payload.note_ids) if i in mine])
    if payload.instructions is not None:
        text = payload.instructions.strip()
        g.instructions = "" if text == study_guides.DEFAULT_INSTRUCTIONS.strip() else text
    if payload.content_md is not None:
        g.content_md, g.edited = payload.content_md.strip(), True
        if g.status in ("none", "failed") and g.content_md:
            g.status = "done"
    db.commit()
    return _guide_out(g, db, current_user)


@router.get("/study-guides/{guide_id}/estimate")
def guide_estimate(guide_id: str, current_user: models.User = Depends(auth.get_current_user),
                   db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    model, mode = summaries.choice_for(current_user, None, None)
    return {**study_guides.estimate(g, db, current_user, model, mode), "model": model, "mode": mode}


class BuildIn(BaseModel):
    model: Optional[str] = None
    mode: Optional[str] = None


@router.post("/study-guides/{guide_id}/build")
def build_guide(guide_id: str, payload: BuildIn, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    try:
        study_guides.start(g, current_user, db, payload.model, payload.mode)
    except study_guides.GuideError as e:
        raise HTTPException(status_code=400, detail=str(e))
    db.refresh(g)
    return _guide_out(g, db, current_user)


@router.post("/study-guides/{guide_id}/check")
def check_guide(guide_id: str, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    job = db.query(models.SummaryJob).filter(models.SummaryJob.study_guide_id == g.id,
                                             models.SummaryJob.status == "queued").first()
    if job and job.batch_id and family.job_key(job, db):
        try:
            summaries.check_job(job, db)
        except Exception:
            pass
    db.refresh(g)
    return _guide_out(g, db, current_user)


@router.get("/study-guides/{guide_id}/jobs")
def guide_jobs(guide_id: str, current_user: models.User = Depends(auth.get_current_user),
               db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    jobs = db.query(models.SummaryJob).filter(models.SummaryJob.study_guide_id == g.id) \
        .order_by(models.SummaryJob.created_at.desc()).all()
    return [_job_out(j) for j in jobs]


def _guide_filename(g: models.StudyGuide, db: Session) -> str:
    klass = db.get(models.ClassModel, g.class_id)
    base = f"{klass.name if klass else 'Class'} - {g.title or 'Study guide'} study guide"
    return "".join(ch for ch in base if ch.isalnum() or ch in " -_().").strip()[:120] or "Study guide"


@router.get("/study-guides/{guide_id}/download")
def download_guide(guide_id: str, current_user: models.User = Depends(auth.get_current_user),
                   db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    return Response(g.content_md or "", media_type="text/markdown; charset=utf-8",
                    headers={"Content-Disposition": f'attachment; filename="{_guide_filename(g, db)}.md"'})


# ---------- share links ----------

def _share_out(s: models.ShareLink, db: Session) -> dict:
    title = ""
    if s.kind == "study_guide":
        g = db.get(models.StudyGuide, s.target_id)
        title = (g.title if g else "") or "Study guide"
    expired = bool(s.expires_at and s.expires_at < datetime.datetime.utcnow())
    return {"id": s.id, "kind": s.kind, "target_id": s.target_id, "title": title, "path": f"/share/{s.token}",
            "url": f"{PUBLIC_URL}/share/{s.token}" if PUBLIC_URL else None,
            "label": s.label or "", "views": s.views or 0, "last_viewed_at": s.last_viewed_at,
            "expires_at": s.expires_at, "expired": expired, "created_at": s.created_at}


class ShareIn(BaseModel):
    label: str = Field(default="", max_length=80)
    expires_in_days: Optional[int] = Field(default=None, ge=1, le=365)  # none = until you turn it off


@router.get("/study-guides/{guide_id}/shares")
def guide_shares(guide_id: str, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    rows = db.query(models.ShareLink).filter(models.ShareLink.owner_id == current_user.id,
                                             models.ShareLink.kind == "study_guide",
                                             models.ShareLink.target_id == g.id) \
        .order_by(models.ShareLink.created_at.desc()).all()
    return [_share_out(s, db) for s in rows]


@router.post("/study-guides/{guide_id}/shares")
def create_share(guide_id: str, payload: ShareIn, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    g = _owned(models.StudyGuide, guide_id, db, current_user, "Study guide")
    if not (g.content_md or "").strip():
        raise HTTPException(status_code=400, detail="Make the study guide first, then share it.")
    s = models.ShareLink(owner_id=current_user.id, kind="study_guide", target_id=g.id,
                         token=secrets.token_urlsafe(32), label=payload.label.strip())
    if payload.expires_in_days:
        s.expires_at = datetime.datetime.utcnow() + datetime.timedelta(days=payload.expires_in_days)
    db.add(s)
    db.commit()
    return _share_out(s, db)


@router.get("/shares")
def all_shares(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    rows = db.query(models.ShareLink).filter(models.ShareLink.owner_id == current_user.id) \
        .order_by(models.ShareLink.created_at.desc()).all()
    return [_share_out(s, db) for s in rows]


@router.delete("/shares/{share_id}")
def revoke_share(share_id: str, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    s = _owned(models.ShareLink, share_id, db, current_user, "Link")
    db.delete(s)
    db.commit()
    return {"ok": True}


_PUBLIC_HEADERS = {
    "Cache-Control": "no-store",
    "X-Robots-Tag": "noindex, nofollow",
    "Referrer-Policy": "no-referrer",
    "X-Content-Type-Options": "nosniff",
    "X-Frame-Options": "DENY",
    "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
}


@public.get("/share/{token}", response_class=HTMLResponse, include_in_schema=False)
def view_share(token: str, db: Session = Depends(get_db)):
    """The read-only page anyone with the link can open. No login."""
    s = db.query(models.ShareLink).filter(models.ShareLink.token == token).first() if 20 <= len(token) <= 100 else None
    guide = db.get(models.StudyGuide, s.target_id) if s and s.kind == "study_guide" else None
    if not s or not guide or (s.expires_at and s.expires_at < datetime.datetime.utcnow()) \
            or not (guide.content_md or "").strip():
        return HTMLResponse(share_page.gone(), status_code=404, headers=_PUBLIC_HEADERS)
    s.views = (s.views or 0) + 1
    s.last_viewed_at = datetime.datetime.utcnow()
    db.commit()
    klass = db.get(models.ClassModel, guide.class_id)
    exam = db.get(models.Assignment, guide.exam_id) if guide.exam_id else None
    def said(d): return f"{d:%b} {d.day}, {d.year}"
    meta = []
    if exam:
        meta.append(f"{'Quiz' if exam.type == 'quiz' else 'Exam'} {said(study_guides.anchor(exam))}")
    if guide.built_at or guide.updated_at:
        meta.append(f"Updated {said(guide.updated_at or guide.built_at)}")
    title = f"{(exam.title if exam else guide.title) or 'Exam'} study guide"
    eyebrow = klass.name if klass else "Study guide"
    names = {lid: f"{v['title']} ({said(datetime.date.fromisoformat(v['date'])).split(',')[0]})"
             for lid, v in study_guides.lecture_links(guide, db).items()}
    return HTMLResponse(share_page.page(title, eyebrow, " · ".join(meta), guide.content_md, names),
                        headers=_PUBLIC_HEADERS)
