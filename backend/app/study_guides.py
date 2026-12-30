"""Exam study guides with Claude, and the class materials they can draw on.

A guide belongs to one exam (an assignment of type exam or quiz). By default it
covers the class's lectures since the previous exam, but you can tick any
lecture of the class. Each lecture goes in as its summary (or its transcript
when it has no summary), or as its full transcript if you ask for that.
Materials (slides, readings, old exams, notes) go in as the text pulled out of
the file when it was added, so the cost can be estimated before anything is sent.

Guides go through the same request and usage log as lecture summaries
(summaries.py): batch or standard, any model, the cost shown first.
"""
from __future__ import annotations

import datetime
import json
import os
import re

from sqlalchemy.orm import Session

from . import estimates, family, models, notes, summaries
from .database import DATA_DIR

MATERIAL_DIR = os.path.join(DATA_DIR, "materials")
MAX_TOKENS = 32000  # a guide is longer than a lecture summary
OUTPUT_ESTIMATE = 12000  # the guide plus Claude's thinking
EXAM_TYPES = ("exam", "quiz")
MATERIAL_KINDS = {
    "slides": "Slides",
    "reading": "Reading",
    "old_exam": "Old exam",
    "notes": "Notes",
    "syllabus": "Syllabus",
    "other": "Other",
}

DEFAULT_INSTRUCTIONS = """Write a study guide for this exam in Markdown.
- Start with two or three sentences on what the exam covers and the big themes.
- ## Topics: one ### heading per topic, in the order the class covered them, with the key ideas, definitions, formulas and worked examples. After each point, cite where it came from: a lecture and time like [L3 12:34], or the material's name in parentheses.
- ## What the professor emphasized: anything said to be important, "on the exam", or repeated across lectures.
- ## Practice questions: 10 to 15 questions like the ones likely on the exam (in the style of any old exams provided), with short answers in a separate ## Answers section at the end.
- ## Checklist: a short list of things I should be able to do before the exam.
Be concise. Leave out a section if there's nothing for it."""

SYSTEM = """You write exam study guides for a university student from their own lecture recordings and class materials.
Lecture transcripts were made automatically, so expect some misheard words; fix obvious ones from context. Lecture summaries were written earlier from those transcripts.
Use only what's in the lectures and materials provided. Don't add topics or facts that aren't there; if something seems to be missing, you may say so briefly.
Each lecture has an id like L3. Times inside a lecture are [m:ss] or [h:mm:ss] from the start of its recording. When you cite a lecture moment, write the id and the time together in square brackets, like [L3 12:34] or [L3 1:02:05]. To cite a whole lecture, write [L3]."""


# Added when notes are sent.
NOTES_SYSTEM = """
My own class notes are included too, and count as class material. They may be brief or have mistakes: where they disagree with a lecture, go with the lecture. When a point comes from my notes, cite the note's name in parentheses."""


class GuideError(Exception):
    pass


# ---------- exams and lectures ----------

def anchor(exam: models.Assignment) -> datetime.date:
    """The day an exam's material stops: the first day you can take it."""
    return exam.window_start or exam.due_date


def class_exams(db: Session, user: models.User, class_id: str, include_quizzes: bool = True) -> list[models.Assignment]:
    types = EXAM_TYPES if include_quizzes else ("exam",)
    exams = db.query(models.Assignment).filter(
        models.Assignment.owner_id == user.id, models.Assignment.class_id == class_id,
        models.Assignment.type.in_(types),
    ).all()
    return sorted(exams, key=lambda a: (anchor(a), a.title or ""))


def default_range(db: Session, user: models.User, exam: models.Assignment) -> tuple[datetime.date | None, datetime.date]:
    """Lectures on or after the previous exam (of the same kind or bigger) and before this one."""
    others = [e for e in class_exams(db, user, exam.class_id, include_quizzes=exam.type == "quiz")
              if e.id != exam.id and anchor(e) < anchor(exam)]
    start = max((anchor(e) for e in others), default=None)
    return start, anchor(exam)


def has_transcript(rec: models.Recording) -> bool:
    return any(p.lines for p in rec.parts)


def class_lectures(db: Session, user: models.User, class_id: str) -> list[models.Recording]:
    """The class's recordings that have something to study from, oldest first."""
    recs = db.query(models.Recording).filter(
        models.Recording.owner_id == user.id, models.Recording.class_id == class_id,
    ).order_by(models.Recording.date, models.Recording.created_at).all()
    return [r for r in recs if (r.summary_md or "").strip() or has_transcript(r)]


def in_range(rec: models.Recording | models.Note, start: datetime.date | None, end: datetime.date) -> bool:
    return (start is None or rec.date >= start) and rec.date < end


def lecture_words(rec: models.Recording, source: str) -> tuple[int, str]:
    """How many words this lecture adds, and whether that's its summary or transcript."""
    summary = (rec.summary_md or "").strip()
    if source == "summaries" and summary:
        return len(summary.split()), "summary"
    if has_transcript(rec):
        return sum(p.words or 0 for p in rec.parts) or sum(len(l.text.split()) for p in rec.parts for l in p.lines), "transcript"
    return len(summary.split()), "summary"


def lecture_chars(rec: models.Recording, source: str) -> int:
    """Characters this lecture adds to the request."""
    if lecture_words(rec, source)[1] == "summary":
        return len((rec.summary_md or "").strip())
    return len(summaries.transcript_text(rec))


# ---------- materials ----------

def material_path(m: models.ClassMaterial) -> str:
    return os.path.join(MATERIAL_DIR, m.owner_id, m.stored_name)


def extract_text(path: str, filename: str, content_type: str) -> tuple[str, str]:
    """Pull the text out of a file. Returns (text, note); the note explains an empty result."""
    name = (filename or "").lower()
    ext = os.path.splitext(name)[1]
    try:
        if ext == ".pdf" or content_type == "application/pdf":
            from pypdf import PdfReader

            reader = PdfReader(path)
            pages = []
            for i, page in enumerate(reader.pages, 1):
                t = (page.extract_text() or "").strip()
                if t:
                    pages.append(f"--- Page {i} ---\n{t}")
            text = "\n\n".join(pages)
            return text, "" if text else "No text found in this PDF. If it's a scan, Claude can't read it yet."
        if ext == ".pptx":
            from pptx import Presentation

            slides = []
            for i, slide in enumerate(Presentation(path).slides, 1):
                bits = []
                for shape in slide.shapes:
                    if shape.has_text_frame:
                        t = shape.text_frame.text.strip()
                        if t:
                            bits.append(t)
                    if getattr(shape, "has_table", False) and shape.has_table:
                        for row in shape.table.rows:
                            bits.append(" | ".join(c.text.strip() for c in row.cells))
                if slide.has_notes_slide:
                    notes = slide.notes_slide.notes_text_frame.text.strip()
                    if notes:
                        bits.append(f"Speaker notes: {notes}")
                if bits:
                    slides.append(f"--- Slide {i} ---\n" + "\n".join(bits))
            text = "\n\n".join(slides)
            return text, "" if text else "No text found on these slides. They may be all pictures."
        if ext == ".docx":
            from docx import Document

            doc = Document(path)
            parts = [p.text for p in doc.paragraphs if p.text.strip()]
            for table in doc.tables:
                for row in table.rows:
                    parts.append(" | ".join(c.text.strip() for c in row.cells))
            text = "\n".join(parts)
            return text, "" if text else "No text found in this document."
        if ext in (".txt", ".md", ".markdown", ".csv", ".tex") or (content_type or "").startswith("text/"):
            with open(path, "rb") as f:
                text = f.read().decode("utf-8", errors="replace").strip()
            return text, "" if text else "This file is empty."
    except Exception as e:  # a damaged or protected file
        return "", f"Couldn't read this file ({type(e).__name__}). Is it password protected?"
    return "", "Claude can read PDFs, PowerPoint (.pptx), Word (.docx) and text files. This one is kept for you but isn't used in guides."


def material_out(m: models.ClassMaterial) -> dict:
    return {
        "id": m.id, "class_id": m.class_id, "kind": m.kind, "kind_label": MATERIAL_KINDS.get(m.kind, "Other"),
        "title": m.title or m.filename or "Untitled", "filename": m.filename or "", "size": m.size or 0,
        "content_type": m.content_type, "has_file": bool(m.stored_name), "words": m.words or 0, "chars": len(m.text or ""),
        "note": m.note or "", "lecture_date": m.lecture_date, "usable": bool((m.text or "").strip()), "created_at": m.created_at,
    }


# ---------- prompt and cost ----------

def _ids(raw: str | None) -> list[str]:
    try:
        v = json.loads(raw or "[]")
        return [str(x) for x in v] if isinstance(v, list) else []
    except ValueError:
        return []


def picked_lectures(guide: models.StudyGuide, db: Session, user: models.User) -> list[models.Recording]:
    want = set(_ids(guide.recording_ids))
    return [r for r in class_lectures(db, user, guide.class_id) if r.id in want]


def picked_materials(guide: models.StudyGuide, db: Session, user: models.User) -> list[models.ClassMaterial]:
    want = _ids(guide.material_ids)
    if not want:
        return []
    rows = db.query(models.ClassMaterial).filter(
        models.ClassMaterial.owner_id == user.id, models.ClassMaterial.class_id == guide.class_id,
        models.ClassMaterial.id.in_(want),
    ).all()
    order = {mid: i for i, mid in enumerate(want)}
    return sorted([m for m in rows if (m.text or "").strip()], key=lambda m: order.get(m.id, 0))


def default_notes(guide: models.StudyGuide, db: Session, user: models.User) -> list[str]:
    """The class's notes from the days this exam covers."""
    exam = db.get(models.Assignment, guide.exam_id) if guide.exam_id else None
    if exam is None:
        return []
    start, end = default_range(db, user, exam)
    return [n.id for n in notes.for_class(db, user.id, guide.class_id) if in_range(n, start, end)]


def picked_notes(guide: models.StudyGuide, db: Session, user: models.User) -> list[models.Note]:
    """Only notes that were picked: an app from before notes doesn't show them, so it mustn't send them."""
    want = set(_ids(guide.note_ids))
    return [n for n in notes.for_class(db, user.id, guide.class_id) if n.id in want] if want else []


def instructions_for(guide: models.StudyGuide) -> str:
    return (guide.instructions or "").strip() or DEFAULT_INSTRUCTIONS


def _attr(s: str) -> str:
    return (s or "").replace("&", "&amp;").replace('"', "&quot;").replace("<", "&lt;")


def build_prompt(guide: models.StudyGuide, user: models.User, db: Session) -> tuple[str, dict]:
    """The prompt, and the {"L1": recording id} map for the links in the answer."""
    klass = db.get(models.ClassModel, guide.class_id)
    exam = db.get(models.Assignment, guide.exam_id) if guide.exam_id else None
    about = []
    if klass:
        about.append(f"Class: {klass.name}" + (f" ({klass.class_number})" if klass.class_number else ""))
        if klass.professor:
            about.append(f"Professor: {klass.professor}")
    if exam:
        when = exam.due_date.isoformat() if not exam.window_start else f"{exam.window_start.isoformat()} to {exam.due_date.isoformat()}"
        about.append(f"Exam: {exam.title} ({when})")
        if (exam.description or "").strip():
            about.append(f"What I know about the exam: {exam.description.strip()[:4000]}")
    lectures = picked_lectures(guide, db, user)
    mine = picked_notes(guide, db, user)
    if not lectures and not mine:
        raise GuideError("Pick at least one lecture with a summary or transcript, or a note.")
    mapping, blocks = {}, []
    for i, rec in enumerate(lectures, 1):
        lid = f"L{i}"
        mapping[lid] = rec.id
        summary = (rec.summary_md or "").strip()
        use_summary = guide.source != "transcripts" and summary
        if use_summary or not has_transcript(rec):
            kind, body = "summary", summary
        else:
            kind, body = "transcript", summaries.transcript_text(rec)
            marks = json.loads(rec.marks or "[]")
            if marks:
                body = ("Moments I marked as important: "
                        + ", ".join(f"[{summaries.clock(max(0, m - 30))}]-[{summaries.clock(m)}]" for m in marks)
                        + "\n\n" + body)
        blocks.append(f'<lecture id="{lid}" title="{_attr(rec.title or "Lecture")}" date="{rec.date.isoformat()}" kind="{kind}">\n'
                      f"{body}\n</lecture>")
    mats = []
    for m in picked_materials(guide, db, user):
        mats.append(f'<material kind="{MATERIAL_KINDS.get(m.kind, "Other")}" name="{_attr(m.title or m.filename)}">\n'
                    f"{m.text.strip()}\n</material>")
    prompt = "<about>\n" + "\n".join(about) + "\n</about>\n\n"
    if blocks:
        prompt += "<lectures>\n" + "\n\n".join(blocks) + "\n</lectures>\n\n"
    if mine:
        prompt += "<notes>\n" + "\n\n".join(
            f'<note name="{_attr(notes.title_of(n.path))}" date="{n.date.isoformat()}">\n{notes.plain(n.body)}\n</note>'
            for n in mine) + "\n</notes>\n\n"
    if mats:
        prompt += "<materials>\n" + "\n\n".join(mats) + "\n</materials>\n\n"
    prompt += "<instructions>\n" + instructions_for(guide) + "\n</instructions>"
    return prompt, mapping


def base_estimate(est: estimates.Estimator) -> dict:
    """The tokens of a guide before any lecture or material is added, and of the finished guide."""
    return {"input_tokens": est.tokens(len(SYSTEM) + len(DEFAULT_INSTRUCTIONS) + 1000),
            "output_tokens": est.output("study_guide", OUTPUT_ESTIMATE), "chars_per_token": est.chars_per_token()}


def estimate(guide: models.StudyGuide, db: Session, user: models.User, model: str, mode: str) -> dict:
    est = estimates.Estimator(user, db)
    base = base_estimate(est)
    lecture_words_total = sum(lecture_words(r, guide.source)[0] for r in picked_lectures(guide, db, user))
    material_words = sum(m.words or 0 for m in picked_materials(guide, db, user))
    size = (sum(lecture_chars(r, guide.source) for r in picked_lectures(guide, db, user))
            + sum(len(m.text or "") for m in picked_materials(guide, db, user)))
    mine = [notes.plain(n.body) for n in picked_notes(guide, db, user)]
    size += sum(len(t) for t in mine)
    tokens_in, tokens_out = base["input_tokens"] + est.tokens(size), base["output_tokens"]
    return {
        "input_tokens": tokens_in, "output_tokens": tokens_out,
        "lecture_words": lecture_words_total, "material_words": material_words,
        "note_words": sum(len(t.split()) for t in mine),
        "cost_usd": summaries.cost_usd(model, tokens_in, tokens_out, mode),
    }


# ---------- sending ----------

def start(guide: models.StudyGuide, user: models.User, db: Session, model: str | None, mode: str | None) -> models.SummaryJob:
    try:
        model, mode = summaries.choice_for(user, model, mode)
    except summaries.SummaryError as e:
        raise GuideError(str(e))
    if not family.api_key(user, db):
        raise GuideError("Add your Anthropic API key in Settings > Claude first.")
    if guide.status == "queued":
        raise GuideError("This study guide is already being written.")
    prompt, mapping = build_prompt(guide, user, db)
    exam = db.get(models.Assignment, guide.exam_id) if guide.exam_id else None
    job = models.SummaryJob(owner_id=user.id, billed_to=family.payer(user, db).id, study_guide_id=guide.id,
                            recording_title=f"Study guide: {exam.title if exam else guide.title or 'exam'}",
                            model=model, mode=mode, instructions=instructions_for(guide))
    db.add(job)
    db.flush()
    params = {
        "model": model,
        "max_tokens": MAX_TOKENS,
        "system": SYSTEM + (NOTES_SYSTEM if picked_notes(guide, db, user) else ""),
        "messages": [{"role": "user", "content": prompt}],
    }
    job.input_chars = estimates.chars(params)
    if mode == "batch":
        try:
            batch = summaries._client(family.api_key(user, db)).messages.batches.create(
                requests=[{"custom_id": job.id, "params": params}])
        except Exception as e:
            db.rollback()
            raise GuideError(summaries._friendly(e))
        job.batch_id = batch.id
    guide.status = "queued"
    guide.next_lecture_map = json.dumps(mapping)  # the guide you have keeps its own links until the new one arrives
    db.commit()
    if mode == "standard":
        summaries._spawn(job.id, family.api_key(user, db), params)
    return job


def finish(job: models.SummaryJob, db: Session, text: str | None) -> None:
    """Called by summaries._finish for a study guide's job (the caller commits)."""
    guide = db.get(models.StudyGuide, job.study_guide_id)
    if not guide:
        return
    if text:
        guide.content_md, guide.status, guide.edited = text.strip(), "done", False
        guide.built_at = datetime.datetime.utcnow()
        if guide.next_lecture_map:
            guide.lecture_map, guide.next_lecture_map = guide.next_lecture_map, ""
    else:
        guide.status = "done" if (guide.content_md or "").strip() else "failed"


# ---------- reading a guide ----------

LECTURE_CITE = re.compile(r"\[(L\d+)(?:\s+(\d{1,2}:\d{2}(?::\d{2})?))?\]")


def lecture_links(guide: models.StudyGuide, db: Session) -> dict:
    """{"L1": {"recording_id", "title", "date"}} for the lectures the guide cites."""
    try:
        mapping = json.loads(guide.lecture_map or "{}")
    except ValueError:
        mapping = {}
    out = {}
    for lid, rid in mapping.items():
        rec = db.get(models.Recording, rid)
        if rec and rec.owner_id == guide.owner_id:
            out[lid] = {"recording_id": rec.id, "title": rec.title or "Lecture", "date": rec.date.isoformat()}
    return out


# ---------- cleanup ----------

def _delete_guides(db: Session, guide_ids: list[str]) -> None:
    if not guide_ids:
        return
    db.query(models.ShareLink).filter(models.ShareLink.kind == "study_guide",
                                      models.ShareLink.target_id.in_(guide_ids)).delete(synchronize_session=False)
    db.query(models.StudyGuide).filter(models.StudyGuide.id.in_(guide_ids)).delete(synchronize_session=False)


def delete_for_exam(db: Session, exam_id: str) -> None:
    """An exam was deleted: its guide and the guide's share links go too."""
    _delete_guides(db, [g.id for g in db.query(models.StudyGuide.id).filter(models.StudyGuide.exam_id == exam_id)])


def delete_for_class(db: Session, class_id: str) -> None:
    """A class was deleted: its guides, their links, and its materials go too."""
    _delete_guides(db, [g.id for g in db.query(models.StudyGuide.id).filter(models.StudyGuide.class_id == class_id)])
    for m in db.query(models.ClassMaterial).filter(models.ClassMaterial.class_id == class_id).all():
        db.delete(m)  # one at a time so the file on disk goes too
