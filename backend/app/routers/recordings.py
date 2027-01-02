"""Lecture recordings: recordings and their audio parts, chunked uploads, audio
streaming, the transcription queue used by the Mac app, downloads and storage.

A recording is one class period or session. Its audio is one or more parts
(stopping and restarting adds a part), which play back to back as one timeline.

Uploads arrive in numbered pieces (PUT /api/parts/{id}/chunks/{n}) because the
Cloudflare tunnel refuses single requests over 100 MB. The Mac app and the web
upload both use this.
"""
import datetime
import json
import os
import re
import tempfile
import zipfile
from typing import Optional
from urllib.parse import quote

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from fastapi.responses import FileResponse, PlainTextResponse, StreamingResponse
from sqlalchemy.orm import Session
from starlette.background import BackgroundTask

from .. import auth, corrections, family, models, schemas
from ..database import DATA_DIR, get_db
from ..recording_files import audio_path, recordings_dir, remove_audio
from ..transcript_export import to_srt, to_text
from .photos import photo_out

router = APIRouter(prefix="/api", tags=["recordings"])

MAX_PIECE_BYTES = 16 * 1024 * 1024
MAX_PART_BYTES = 1024 * 1024 * 1024
STALE_CLAIM = datetime.timedelta(minutes=30)
AUDIO_EXTS = {"m4a", "mp3", "wav", "aac", "mp4", "mov", "caf", "ogg", "opus", "webm", "flac"}
TYPE_TO_EXT = {
    "audio/mp4": "m4a", "audio/x-m4a": "m4a", "audio/m4a": "m4a", "audio/aac": "aac", "audio/mpeg": "mp3",
    "audio/wav": "wav", "audio/x-wav": "wav", "audio/webm": "webm", "audio/ogg": "ogg", "audio/x-caf": "caf",
    "audio/flac": "flac", "video/mp4": "mp4", "video/quicktime": "mov",
}
EXT_TO_TYPE = {
    "m4a": "audio/mp4", "mp3": "audio/mpeg", "wav": "audio/wav", "aac": "audio/aac", "mp4": "video/mp4",
    "mov": "video/quicktime", "caf": "audio/x-caf", "ogg": "audio/ogg", "opus": "audio/ogg",
    "webm": "audio/webm", "flac": "audio/flac",
}
# The "least finished" part decides what the recording shows.
STATUS_RANK = ["failed", "recording", "transcribing", "waiting", "transcribed"]
NO_CLASS = "No class"
NO_TERM = "No term"


def _now() -> datetime.datetime:
    return datetime.datetime.utcnow()


# ---------- lookups ----------

def get_owned_recording(recording_id: str, db: Session, user: models.User) -> models.Recording:
    rec = db.query(models.Recording).filter(
        models.Recording.id == recording_id, models.Recording.owner_id == user.id
    ).first()
    if not rec:
        raise HTTPException(status_code=404, detail="Recording not found")
    return rec


def get_owned_part(part_id: str, db: Session, user: models.User) -> models.RecordingPart:
    part = db.query(models.RecordingPart).filter(
        models.RecordingPart.id == part_id, models.RecordingPart.owner_id == user.id
    ).first()
    if not part:
        raise HTTPException(status_code=404, detail="Recording part not found")
    return part


def _check_class(class_id: Optional[str], db: Session, user: models.User) -> None:
    if class_id is None:
        return
    found = db.query(models.ClassModel.id).filter(
        models.ClassModel.id == class_id, models.ClassModel.owner_id == user.id
    ).first()
    if not found:
        raise HTTPException(status_code=404, detail="Class not found")


# ---------- shaping responses ----------

def _part_out(p: models.RecordingPart, lines: bool = False) -> dict:
    out = {
        "id": p.id, "recording_id": p.recording_id, "started_at": p.started_at, "duration_sec": p.duration_sec or 0,
        "source": p.source, "original_name": p.original_name, "content_type": p.content_type, "ext": p.ext,
        "size": p.size or 0, "chunks_received": p.chunks_received or 0, "status": p.status,
        "progress": p.progress or 0, "error": p.error or "", "processing_sec": p.processing_sec,
        "words": p.words, "speakers": p.speakers, "audio_deleted_at": p.audio_deleted_at, "created_at": p.created_at,
    }
    if lines:
        out["lines"] = [
            {"id": l.id, "idx": l.idx, "start": l.start, "end": l.end, "speaker": l.speaker, "text": l.text,
             "original": l.original}
            for l in p.lines
        ]
    return out


def _rollup_status(parts: list[models.RecordingPart]) -> str:
    if not parts:
        return "empty"
    return min((p.status for p in parts), key=lambda s: STATUS_RANK.index(s) if s in STATUS_RANK else 0)


def _summary_out(r: models.Recording) -> dict:
    return {
        "id": r.id, "class_id": r.class_id, "title": r.title, "kind": r.kind, "date": r.date,
        "duration_sec": sum(p.duration_sec or 0 for p in r.parts), "status": _rollup_status(r.parts),
        "progress": max((p.progress or 0 for p in r.parts if p.status == "transcribing"), default=0),
        "parts_count": len(r.parts), "summary_status": r.summary_status, "created_at": r.created_at,
        "topics_status": r.topics_status or "none",
        "topics": [g.topic.name for g in sorted(r.topic_tags, key=lambda g: (-(g.emphasis or 0), g.position or 0))],
    }


def _recording_out(r: models.Recording) -> dict:
    out = _summary_out(r)
    out.update({
        "speaker_names": json.loads(r.speaker_names or "{}"),
        "marks": json.loads(r.marks or "[]"),
        "summary_md": r.summary_md or "",
        "summary_edited": bool(r.summary_edited),
        "summary_instructions": r.summary_instructions or "",
        "parts": [_part_out(p, lines=True) for p in r.parts],
        "photos": [photo_out(ph) for ph in getattr(r, "photos", [])],
    })
    return out


def _attachment(name: str) -> dict:
    safe = re.sub(r'[\\/:*?"<>|\r\n]+', " ", name).strip() or "download"
    ascii_name = safe.encode("ascii", "ignore").decode() or "download"
    return {"Content-Disposition": f"attachment; filename=\"{ascii_name}\"; filename*=UTF-8''{quote(safe)}"}


def _base_name(r: models.Recording, db: Session) -> str:
    klass = db.get(models.ClassModel, r.class_id) if r.class_id else None
    bits = [klass.name if klass else "", r.date.isoformat(), r.title]
    return " ".join(b for b in bits if b).strip()


# ---------- storage by term (declared before /recordings/{id}) ----------

def _term_of(r: models.Recording, classes: dict) -> str:
    if not r.class_id or r.class_id not in classes:
        return NO_CLASS
    return classes[r.class_id].term or NO_TERM


def _recordings_in_term(term: str, db: Session, user: models.User):
    classes = {c.id: c for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == user.id)}
    recs = db.query(models.Recording).filter(models.Recording.owner_id == user.id).all()
    return [r for r in recs if _term_of(r, classes) == term], classes


@router.get("/recordings/storage")
def storage(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    classes = {c.id: c for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id)}
    totals: dict[str, dict] = {}
    for r in db.query(models.Recording).filter(models.Recording.owner_id == current_user.id):
        t = totals.setdefault(_term_of(r, classes), {"bytes": 0, "parts": 0, "deleted_parts": 0,
                                                     "photos": 0, "photo_bytes": 0})
        for ph in r.photos:
            if not ph.deleted_at:
                t["photos"] += 1
                t["photo_bytes"] += ph.size or 0
        for p in r.parts:
            if p.audio_deleted_at:
                t["deleted_parts"] += 1
            else:
                t["parts"] += 1
                t["bytes"] += p.size or 0
    return [{"term": k, **v} for k, v in sorted(totals.items())]


@router.get("/recordings/storage/audio.zip")
def storage_zip(term: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    recs, classes = _recordings_in_term(term, db, current_user)
    tmp_dir = os.path.join(DATA_DIR, "tmp")
    os.makedirs(tmp_dir, exist_ok=True)
    fd, zip_path = tempfile.mkstemp(suffix=".zip", dir=tmp_dir)
    os.close(fd)
    used = set()
    count = 0
    with zipfile.ZipFile(zip_path, "w", compression=zipfile.ZIP_STORED, allowZip64=True) as z:
        for r in sorted(recs, key=lambda r: (r.date, r.created_at)):
            folder = classes[r.class_id].name if r.class_id in classes else NO_CLASS
            live = [p for p in r.parts if not p.audio_deleted_at and os.path.exists(audio_path(p))]
            for n, p in enumerate(live, start=1):
                label = f"{r.date.isoformat()} {r.title}".strip()
                if len(live) > 1:
                    label += f" (part {n})"
                name = re.sub(r'[\\/:*?"<>|]+', " ", f"{folder}") + "/" + re.sub(r'[\\/:*?"<>|]+', " ", label)
                if f"{name}.{p.ext}" in used:
                    name += f" {p.id[:6]}"
                used.add(f"{name}.{p.ext}")
                z.write(audio_path(p), arcname=f"{name}.{p.ext}")
                count += 1
    if count == 0:
        os.remove(zip_path)
        raise HTTPException(status_code=404, detail="No audio saved for that term")
    return FileResponse(
        zip_path, media_type="application/zip", headers=_attachment(f"CourseLoad recordings - {term}.zip"),
        background=BackgroundTask(os.remove, zip_path),
    )


@router.delete("/recordings/storage/audio")
def storage_delete_audio(term: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    recs, _ = _recordings_in_term(term, db, current_user)
    deleted, freed = 0, 0
    for r in recs:
        for p in r.parts:
            if p.audio_deleted_at or p.status == "recording":
                continue
            remove_audio(p)
            p.audio_deleted_at = _now()
            deleted += 1
            freed += p.size or 0
    db.commit()
    return {"deleted": deleted, "bytes": freed}


# ---------- recordings ----------

@router.post("/recordings")
def create_recording(payload: schemas.RecordingIn, current_user: models.User = Depends(auth.get_current_user),
                     db: Session = Depends(get_db)):
    _check_class(payload.class_id, db, current_user)
    rec = models.Recording(owner_id=current_user.id, **payload.model_dump())
    db.add(rec)
    db.commit()
    db.refresh(rec)
    return _recording_out(rec)


@router.get("/recordings")
def list_recordings(class_id: Optional[str] = None, term: Optional[str] = None,
                    date_from: Optional[datetime.date] = None, date_to: Optional[datetime.date] = None,
                    current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    q = db.query(models.Recording).filter(models.Recording.owner_id == current_user.id)
    if class_id:
        q = q.filter(models.Recording.class_id == class_id)
    if date_from:
        q = q.filter(models.Recording.date >= date_from)
    if date_to:
        q = q.filter(models.Recording.date <= date_to)
    recs = q.order_by(models.Recording.date.desc(), models.Recording.created_at.desc()).all()
    if term:
        classes = {c.id: c for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id)}
        want = NO_CLASS if term == "none" else term
        recs = [r for r in recs if _term_of(r, classes) == want]
    return [_summary_out(r) for r in recs]


@router.get("/recordings/{recording_id}")
def get_recording(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    return _recording_out(get_owned_recording(recording_id, db, current_user))


@router.patch("/recordings/{recording_id}")
def update_recording(recording_id: str, payload: schemas.RecordingUpdate,
                     current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    sent = payload.model_fields_set
    if "class_id" in sent:
        _check_class(payload.class_id, db, current_user)
        moved = rec.class_id != payload.class_id
        rec.class_id = payload.class_id
        if moved and rec.topic_tags:
            from ..topics import rehome
            db.flush()
            rehome(rec, db)
    for field in ("title", "kind", "date"):
        if field in sent and getattr(payload, field) is not None:
            setattr(rec, field, getattr(payload, field))
    if payload.speaker_names is not None:
        names = {k: v.strip() for k, v in payload.speaker_names.items() if v and v.strip()}
        rec.speaker_names = json.dumps(names)
    if payload.marks is not None:
        rec.marks = json.dumps(sorted({round(max(0.0, m), 1) for m in payload.marks}))
    if payload.summary_md is not None:
        if rec.summary_status == "queued":
            raise HTTPException(status_code=409, detail="Claude is still writing this summary. Edit it once it's done.")
        rec.summary_md = payload.summary_md.strip()
        rec.summary_edited = bool(rec.summary_md)
        rec.summary_status = "done" if rec.summary_md else "none"
    db.commit()
    db.refresh(rec)
    return _recording_out(rec)


@router.delete("/recordings/{recording_id}")
def delete_recording(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                     db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    # Keep the usage log; it just stops pointing at the recording.
    db.query(models.SummaryJob).filter(models.SummaryJob.recording_id == rec.id).update({"recording_id": None})
    db.delete(rec)
    db.commit()
    return {"ok": True}


@router.patch("/recordings/{recording_id}/lines/{line_id}")
def fix_line(recording_id: str, line_id: int, payload: schemas.LineFix,
             current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Correct one transcript line. `again` offers the same correction for the rest of the lecture."""
    rec = get_owned_recording(recording_id, db, current_user)
    line = next((l for p in rec.parts if p.status == "transcribed" for l in p.lines if l.id == line_id), None)
    if not line or line.text != payload.was:
        raise HTTPException(status_code=409, detail="This transcript changed since you opened it. Reload it and try again.")
    text = corrections.tidy(payload.text)
    if not text:
        raise HTTPException(status_code=400, detail="A line can't be empty.")
    undo = text == line.original
    words = None if undo else corrections.changed_words(line.text, text)
    corrections.set_text(line, text)
    corrections.count_words(rec)
    db.commit()
    db.refresh(rec)
    more = len(corrections.lines_with(rec, *words)) if words else 0
    return {"recording": _recording_out(rec),
            "again": {"find": words[0], "replace": words[1], "lines": more} if more else None}


@router.post("/recordings/{recording_id}/lines/replace")
def fix_words(recording_id: str, payload: schemas.WordsFix, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    """Correct the same words everywhere in one lecture's transcript."""
    rec = get_owned_recording(recording_id, db, current_user)
    find, replace = corrections.tidy(payload.find), corrections.tidy(payload.replace)
    if not find or not replace:
        raise HTTPException(status_code=400, detail="Say which words to change, and what to.")
    changed = corrections.replace_all(rec, find, replace)
    corrections.count_words(rec)
    db.commit()
    db.refresh(rec)
    return {"recording": _recording_out(rec), "changed": changed}


@router.get("/recordings/{recording_id}/transcript.{fmt}")
def download_transcript(recording_id: str, fmt: str, current_user: models.User = Depends(auth.get_current_user),
                        db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    names = json.loads(rec.speaker_names or "{}")
    if fmt == "txt":
        body = to_text(rec, names)
    elif fmt == "srt":
        body = to_srt(rec, names)
    else:
        raise HTTPException(status_code=404, detail="Unknown format")
    return PlainTextResponse(body, headers=_attachment(f"{_base_name(rec, db)} transcript.{fmt}"))


@router.get("/recordings/{recording_id}/summary.md")
def download_summary(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                     db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    if not (rec.summary_md or "").strip():
        raise HTTPException(status_code=404, detail="This recording has no summary yet")
    return PlainTextResponse(rec.summary_md, media_type="text/markdown",
                             headers=_attachment(f"{_base_name(rec, db)} summary.md"))


# ---------- parts and uploads ----------

def _ext_for(name: str, content_type: str) -> str:
    ext = os.path.splitext(name or "")[1].lower().lstrip(".")
    if not ext:
        ext = TYPE_TO_EXT.get((content_type or "").split(";")[0].strip().lower(), "")
    if ext not in AUDIO_EXTS:
        raise HTTPException(status_code=400, detail="That file type isn't supported. Use an audio or video file such as m4a, mp3, wav or mov.")
    return ext


@router.post("/recordings/{recording_id}/parts")
def create_part(recording_id: str, payload: schemas.PartIn, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    rec = get_owned_recording(recording_id, db, current_user)
    ext = _ext_for(payload.original_name, payload.content_type)
    part = models.RecordingPart(
        recording_id=rec.id, owner_id=current_user.id, source=payload.source if payload.source in ("upload", "mac", "iphone", "android", "windows") else "upload",
        original_name=os.path.basename(payload.original_name or "")[:200], ext=ext,
        content_type=EXT_TO_TYPE.get(ext, "application/octet-stream"),
        started_at=payload.started_at or _now(), status="recording",
    )
    db.add(part)
    db.commit()
    recordings_dir(current_user.id)
    open(audio_path(part), "wb").close()
    db.refresh(part)
    return _part_out(part)


@router.put("/parts/{part_id}/chunks/{index}")
async def upload_chunk(part_id: str, index: int, request: Request,
                       current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    part = get_owned_part(part_id, db, current_user)
    if part.status != "recording":
        raise HTTPException(status_code=409, detail="This part is already finished")
    received = part.chunks_received or 0

    if index == received - 1 and received > 0:
        # A re-send of the last piece (the reply was lost). Accept it without appending.
        size = 0
        async for chunk in request.stream():
            size += len(chunk)
        if size != part.last_chunk_size:
            raise HTTPException(status_code=409, detail="Piece doesn't match the one already saved")
        return {"chunks_received": received, "size": part.size}
    if index != received:
        return Response(
            status_code=409, media_type="application/json",
            content=json.dumps({"detail": f"Expected piece {received}", "expected": received, "size": part.size or 0}),
        )

    path = audio_path(part)
    start_size = os.path.getsize(path) if os.path.exists(path) else 0
    size = 0
    with open(path, "ab") as out:
        async for chunk in request.stream():
            size += len(chunk)
            if size > MAX_PIECE_BYTES or start_size + size > MAX_PART_BYTES:
                out.truncate(start_size)
                limit = "16 MB per piece" if size > MAX_PIECE_BYTES else "1 GB per recording part"
                raise HTTPException(status_code=413, detail=f"Upload is over the {limit} limit")
            out.write(chunk)
    if size == 0:
        raise HTTPException(status_code=400, detail="Empty piece")
    part.chunks_received = received + 1
    part.last_chunk_size = size
    part.size = start_size + size
    db.commit()
    return {"chunks_received": part.chunks_received, "size": part.size}


@router.post("/parts/{part_id}/finish")
def finish_part(part_id: str, payload: schemas.PartFinishIn, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    part = get_owned_part(part_id, db, current_user)
    if part.status != "recording":
        return _part_out(part)  # finishing twice is harmless
    if not part.chunks_received:
        raise HTTPException(status_code=400, detail="No audio was uploaded for this part")
    if payload.duration_sec:
        part.duration_sec = payload.duration_sec
    part.status = "waiting"
    db.commit()
    return _part_out(part)


@router.delete("/parts/{part_id}")
def delete_part(part_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    db.delete(get_owned_part(part_id, db, current_user))
    db.commit()
    return {"ok": True}


_RANGE = re.compile(r"bytes=(\d*)-(\d*)$")


@router.get("/parts/{part_id}/audio")
def part_audio(part_id: str, request: Request, download: bool = False,
               current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    part = db.get(models.RecordingPart, part_id)
    if part and part.owner_id != current_user.id:
        # A family member's audio is available only while this person's Mac is transcribing it.
        part = _queue_part(part_id, db, current_user, ("transcribing",))
    else:
        part = get_owned_part(part_id, db, current_user)
    if part.audio_deleted_at:
        raise HTTPException(status_code=410, detail="This audio was deleted")
    path = audio_path(part)
    if not os.path.exists(path):
        raise HTTPException(status_code=404, detail="Audio file is missing")
    total = os.path.getsize(path)
    headers = {"Accept-Ranges": "bytes", "X-Content-Type-Options": "nosniff"}
    if download:
        rec = part.recording
        headers.update(_attachment(f"{_base_name(rec, db)}.{part.ext}"))
    media = part.content_type or "application/octet-stream"

    start, end, status = 0, total - 1, 200
    m = _RANGE.match(request.headers.get("range", "").strip())
    if m and total > 0:
        a, b = m.groups()
        if a == "" and b != "":
            start, end = max(0, total - int(b)), total - 1
        elif a != "":
            start = int(a)
            end = min(int(b), total - 1) if b else total - 1
        if start > end or start >= total:
            return Response(status_code=416, headers={"Content-Range": f"bytes */{total}"})
        status = 206
        headers["Content-Range"] = f"bytes {start}-{end}/{total}"
    headers["Content-Length"] = str(end - start + 1 if total else 0)

    def body():
        with open(path, "rb") as f:
            f.seek(start)
            left = end - start + 1
            while left > 0:
                chunk = f.read(min(1024 * 1024, left))
                if not chunk:
                    break
                left -= len(chunk)
                yield chunk

    return StreamingResponse(body(), status_code=status, media_type=media, headers=headers)


# ---------- transcription queue (the Mac app's engine) ----------

def _queue_owners(db: Session, user: models.User) -> list[str]:
    """Whose recordings this person's Mac transcribes: theirs and their family's."""
    return [user.id, *family.member_ids(user, db)]


def _reset_stale(db: Session, user: models.User) -> None:
    cutoff = _now() - STALE_CLAIM
    for p in db.query(models.RecordingPart).filter(
        models.RecordingPart.owner_id.in_(_queue_owners(db, user)), models.RecordingPart.status == "transcribing"
    ):
        if (p.progress_at or p.claimed_at or cutoff) <= cutoff:
            p.status, p.progress, p.claimed_by = "waiting", 0, None
    db.commit()


@router.get("/engine/queue")
def engine_queue(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    _reset_stale(db, current_user)
    parts = db.query(models.RecordingPart).filter(
        models.RecordingPart.owner_id.in_(_queue_owners(db, current_user)),
        models.RecordingPart.status.in_(["waiting", "transcribing"]),
        models.RecordingPart.audio_deleted_at.is_(None),
    ).order_by(models.RecordingPart.created_at).all()
    out = []
    for p in parts:
        rec = p.recording
        klass = db.get(models.ClassModel, rec.class_id) if rec.class_id else None
        out.append({**_part_out(p), "recording_title": rec.title, "recording_date": rec.date,
                    "class_name": klass.name if klass else "", "class_id": rec.class_id,
                    # Set for a family member's recording, which this person can't open.
                    "owner_name": "" if p.owner_id == current_user.id else db.get(models.User, p.owner_id).name})
    return out


def _queue_part(part_id: str, db: Session, user: models.User, allowed: tuple) -> models.RecordingPart:
    part = db.query(models.RecordingPart).filter(
        models.RecordingPart.id == part_id, models.RecordingPart.owner_id.in_(_queue_owners(db, user))).first()
    if not part:
        raise HTTPException(status_code=404, detail="Recording part not found")
    # For a family member's recording, a Mac may only take it from the line and work on what it took.
    if part.owner_id != user.id and part.status != "waiting" and part.claimed_by != user.id:
        raise HTTPException(status_code=404, detail="Recording part not found")
    if part.status not in allowed:
        raise HTTPException(status_code=409, detail=f"Part is {part.status}")
    return part


@router.post("/parts/{part_id}/claim")
def claim_part(part_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    part = _queue_part(part_id, db, current_user, ("waiting",))
    # Only if it's still waiting, so two Macs asking at once can't both get it.
    took = db.query(models.RecordingPart).filter(
        models.RecordingPart.id == part.id, models.RecordingPart.status == "waiting",
    ).update({"status": "transcribing", "progress": 0, "error": "", "claimed_at": _now(), "progress_at": _now(),
              "claimed_by": current_user.id}, synchronize_session=False)
    db.commit()
    if not took:
        raise HTTPException(status_code=409, detail="Part is transcribing")
    db.refresh(part)
    return _part_out(part)


@router.post("/parts/{part_id}/progress")
def part_progress(part_id: str, payload: schemas.ProgressIn, current_user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    part = _queue_part(part_id, db, current_user, ("transcribing",))
    part.progress = max(0, min(100, payload.progress))
    part.progress_at = _now()
    db.commit()
    return {"ok": True}


@router.post("/parts/{part_id}/transcript")
def post_transcript(part_id: str, payload: schemas.TranscriptIn, current_user: models.User = Depends(auth.get_current_user),
                    db: Session = Depends(get_db)):
    part = _queue_part(part_id, db, current_user, ("transcribing",))
    db.query(models.TranscriptLine).filter(models.TranscriptLine.part_id == part.id).delete()
    lines = sorted(payload.lines, key=lambda l: l.start)
    for i, l in enumerate(lines):
        db.add(models.TranscriptLine(part_id=part.id, idx=i, start=l.start, end=max(l.end, l.start),
                                     speaker=l.speaker, text=l.text.strip()))
    if payload.duration_sec:
        part.duration_sec = payload.duration_sec
    elif not part.duration_sec and lines:
        part.duration_sec = max(l.end for l in lines)
    part.words = sum(len(l.text.split()) for l in lines)
    part.speakers = len({l.speaker for l in lines if l.speaker})
    part.processing_sec = payload.processing_sec
    part.status, part.progress, part.error = "transcribed", 100, ""
    db.commit()
    return _part_out(part)


@router.post("/parts/{part_id}/fail")
def fail_part(part_id: str, payload: schemas.FailIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    part = _queue_part(part_id, db, current_user, ("transcribing", "waiting"))
    if part.owner_id != current_user.id and part.status == "waiting":
        raise HTTPException(status_code=409, detail="Part is waiting")
    part.status, part.error = "failed", (payload.error or "Transcription failed")[:2000]
    db.commit()
    return _part_out(part)


@router.post("/parts/{part_id}/release")
def release_part(part_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """The Mac stopped transcribing before finishing (unplugged, quitting): put the part back in line."""
    part = _queue_part(part_id, db, current_user, ("transcribing",))
    part.status, part.progress, part.claimed_at, part.claimed_by = "waiting", 0, None, None
    db.commit()
    return _part_out(part)


@router.post("/parts/{part_id}/retry")
def retry_part(part_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    get_owned_part(part_id, db, current_user)  # only the recording's own owner can redo it
    part = _queue_part(part_id, db, current_user, ("failed", "transcribed"))
    if part.audio_deleted_at:
        raise HTTPException(status_code=410, detail="This audio was deleted, so it can't be transcribed again")
    part.status, part.progress, part.error = "waiting", 0, ""
    db.commit()
    return _part_out(part)
