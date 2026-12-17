"""Lecture photos: whiteboards and slides, pinned to a moment in a recording.

The iPhone app uploads photos after class. Each one carries the time it was
taken, and the server works out where that falls on the recording's combined
timeline from the parts' start times and lengths, so a photo taken 12 minutes
into class lands at 12:00 in the player. Photos taken with any camera work, and
so do photos taken while the Mac app was the one recording.
"""
import datetime
import os
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import FileResponse
from pydantic import BaseModel
from sqlalchemy.orm import Session

from .. import auth, models
from ..database import get_db
from ..recording_files import photo_path, photos_dir

router = APIRouter(prefix="/api", tags=["photos"])

MAX_PHOTO_BYTES = 25 * 1024 * 1024
PHOTO_TYPES = {"image/jpeg": "jpg", "image/jpg": "jpg", "image/png": "png", "image/heic": "heic", "image/webp": "webp"}
EXT_TYPES = {"jpg": "image/jpeg", "png": "image/png", "heic": "image/heic", "webp": "image/webp"}


def photo_out(p: models.RecordingPhoto) -> dict:
    return {
        "id": p.id, "recording_id": p.recording_id, "at_sec": p.at_sec or 0, "taken_at": p.taken_at,
        "size": p.size or 0, "width": p.width, "height": p.height, "caption": p.caption or "",
        "deleted": bool(p.deleted_at), "source_id": p.source_id or "", "url": f"/api/photos/{p.id}/image", "created_at": p.created_at,
    }


def _naive_utc(t: datetime.datetime) -> datetime.datetime:
    if t.tzinfo is not None:
        t = t.astimezone(datetime.timezone.utc).replace(tzinfo=None)
    return t


def timeline_seconds(rec: models.Recording, taken_at: datetime.datetime) -> float:
    """Where a wall-clock moment falls on the recording's combined timeline.

    Inside a part: that part's offset plus the time since it started. Between
    parts (a restart): the end of the part before. Before the first part: 0.
    After the last: the end of the recording.
    """
    t = _naive_utc(taken_at)
    offset = 0.0
    best = 0.0
    for part in rec.parts:
        start = _naive_utc(part.started_at) if part.started_at else None
        dur = part.duration_sec or 0
        if start is not None:
            into = (t - start).total_seconds()
            if 0 <= into <= dur:
                return round(offset + into, 1)
            if into > dur:
                best = offset + dur
        offset += dur
    return round(best, 1)


def _owned_recording(recording_id: str, db: Session, user: models.User) -> models.Recording:
    rec = db.query(models.Recording).filter(
        models.Recording.id == recording_id, models.Recording.owner_id == user.id).first()
    if not rec:
        raise HTTPException(status_code=404, detail="Recording not found")
    return rec


def _owned_photo(photo_id: str, db: Session, user: models.User) -> models.RecordingPhoto:
    p = db.query(models.RecordingPhoto).filter(
        models.RecordingPhoto.id == photo_id, models.RecordingPhoto.owner_id == user.id).first()
    if not p:
        raise HTTPException(status_code=404, detail="Photo not found")
    return p


@router.get("/recordings/{recording_id}/photos")
def list_photos(recording_id: str, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    rec = _owned_recording(recording_id, db, current_user)
    return [photo_out(p) for p in rec.photos]


@router.post("/recordings/{recording_id}/photos")
async def add_photo(recording_id: str, request: Request, taken_at: Optional[datetime.datetime] = None,
                    at_sec: Optional[float] = None, width: Optional[int] = None, height: Optional[int] = None,
                    caption: str = "", source_id: str = "",
                    current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Upload one photo as the raw request body (image/jpeg, png, heic or webp).

    Give taken_at (ISO time with a zone) and the server places it on the timeline,
    or give at_sec directly. source_id makes a re-sent photo harmless.
    """
    rec = _owned_recording(recording_id, db, current_user)
    source_id = (source_id or "")[:200]
    if source_id:
        dup = db.query(models.RecordingPhoto).filter(
            models.RecordingPhoto.recording_id == rec.id, models.RecordingPhoto.source_id == source_id).first()
        if dup:
            return photo_out(dup)
    ctype = (request.headers.get("content-type") or "").split(";")[0].strip().lower()
    ext = PHOTO_TYPES.get(ctype)
    if not ext:
        raise HTTPException(status_code=400, detail="Send a JPEG, PNG, HEIC or WebP image")
    if at_sec is None:
        at_sec = timeline_seconds(rec, taken_at) if taken_at else 0.0
    photo = models.RecordingPhoto(
        recording_id=rec.id, owner_id=current_user.id, at_sec=max(0.0, at_sec),
        taken_at=_naive_utc(taken_at) if taken_at else None, ext=ext, content_type=EXT_TYPES[ext],
        width=width, height=height, caption=caption[:300], source_id=source_id,
    )
    db.add(photo)
    db.flush()
    os.makedirs(photos_dir(current_user.id, rec.id), exist_ok=True)
    path = photo_path(photo)
    size = 0
    try:
        with open(path, "wb") as out:
            async for chunk in request.stream():
                size += len(chunk)
                if size > MAX_PHOTO_BYTES:
                    raise HTTPException(status_code=413, detail="Photos can be at most 25 MB")
                out.write(chunk)
        if size == 0:
            raise HTTPException(status_code=400, detail="Empty photo")
    except HTTPException:
        db.rollback()
        try:
            os.remove(path)
        except FileNotFoundError:
            pass
        raise
    photo.size = size
    db.commit()
    db.refresh(photo)
    return photo_out(photo)


@router.get("/photos/{photo_id}/image")
def photo_image(photo_id: str, download: bool = False, current_user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    p = _owned_photo(photo_id, db, current_user)
    path = photo_path(p)
    if p.deleted_at or not os.path.exists(path):
        raise HTTPException(status_code=410, detail="This photo was removed")
    headers = {"Cache-Control": "private, max-age=31536000, immutable"}
    if download:
        mins = int(p.at_sec or 0) // 60
        secs = int(p.at_sec or 0) % 60
        headers["Content-Disposition"] = f'attachment; filename="photo {mins:02d}-{secs:02d}.{p.ext}"'
    return FileResponse(path, media_type=p.content_type or "image/jpeg", headers=headers)


class PhotoUpdate(BaseModel):
    caption: Optional[str] = None
    at_sec: Optional[float] = None


@router.patch("/photos/{photo_id}")
def update_photo(photo_id: str, payload: PhotoUpdate, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    p = _owned_photo(photo_id, db, current_user)
    if payload.caption is not None:
        p.caption = payload.caption.strip()[:300]
    if payload.at_sec is not None:
        p.at_sec = max(0.0, payload.at_sec)
    db.commit()
    db.refresh(p)
    return photo_out(p)


@router.delete("/photos/{photo_id}")
def delete_photo(photo_id: str, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    db.delete(_owned_photo(photo_id, db, current_user))
    db.commit()
    return {"ok": True}
