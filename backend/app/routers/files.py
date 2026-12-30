"""Files attached to assignments.

Uploads are stored under DATA_DIR/uploads/<owner id>/<random name>, next to the
database, so they persist in the same Docker volume and are included when the
data folder is backed up. The original filename is only kept in the database.
"""
import os
import uuid

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from fastapi.responses import FileResponse
from sqlalchemy import event
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import DATA_DIR, get_db
from .assignments import get_owned_assignment
from .classes import get_owned_class

router = APIRouter(prefix="/api", tags=["files"])

UPLOAD_DIR = os.path.join(DATA_DIR, "uploads")
MAX_BYTES = int(os.environ.get("MAX_UPLOAD_MB", "25")) * 1024 * 1024
# Shown in the browser instead of downloaded. Everything else downloads, so an
# uploaded HTML or SVG file can never run script on this site.
INLINE_TYPES = {"application/pdf", "image/png", "image/jpeg", "image/gif", "image/webp", "text/plain"}


def _disk_path(f: models.AssignmentFile) -> str:
    return os.path.join(UPLOAD_DIR, f.owner_id, f.stored_name)


@event.listens_for(models.AssignmentFile, "after_delete")
def _remove_from_disk(mapper, connection, target):
    # Runs when a file row is deleted, including when its assignment or class is deleted.
    try:
        os.remove(_disk_path(target))
    except FileNotFoundError:
        pass


def _owned_file(file_id: str, db: Session, user: models.User) -> models.AssignmentFile:
    f = db.query(models.AssignmentFile).filter(
        models.AssignmentFile.id == file_id, models.AssignmentFile.owner_id == user.id
    ).first()
    if not f:
        raise HTTPException(status_code=404, detail="File not found")
    return f


@router.get("/assignments/{assignment_id}/files", response_model=list[schemas.AssignmentFileOut])
def list_files(assignment_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    a = get_owned_assignment(assignment_id, db, current_user)
    return sorted(a.files, key=lambda f: f.created_at)


@router.get("/classes/{class_id}/files")
def class_files(class_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every file attached to a class's assignments, newest first, with the assignment's title."""
    klass = get_owned_class(class_id, db, current_user)
    rows = db.query(models.AssignmentFile, models.Assignment.title).join(
        models.Assignment, models.Assignment.id == models.AssignmentFile.assignment_id
    ).filter(models.Assignment.class_id == klass.id, models.AssignmentFile.owner_id == current_user.id).order_by(models.AssignmentFile.created_at.desc())
    return [{"file": schemas.AssignmentFileOut.model_validate(f), "assignment": title} for f, title in rows]


@router.post("/assignments/{assignment_id}/files", response_model=list[schemas.AssignmentFileOut])
async def upload_files(
    assignment_id: str,
    files: list[UploadFile] = File(...),
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    a = get_owned_assignment(assignment_id, db, current_user)
    folder = os.path.join(UPLOAD_DIR, current_user.id)
    os.makedirs(folder, exist_ok=True)
    saved = []
    for upload in files:
        stored_name = uuid.uuid4().hex
        path = os.path.join(folder, stored_name)
        size = 0
        with open(path, "wb") as out:
            while chunk := await upload.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_BYTES:
                    out.close()
                    os.remove(path)
                    raise HTTPException(status_code=413, detail=f"{upload.filename} is larger than {MAX_BYTES // (1024 * 1024)} MB.")
                out.write(chunk)
        f = models.AssignmentFile(
            assignment_id=a.id,
            owner_id=current_user.id,
            filename=os.path.basename(upload.filename or "file")[:200] or "file",
            content_type=upload.content_type or "application/octet-stream",
            size=size,
            stored_name=stored_name,
        )
        db.add(f)
        saved.append(f)
    db.commit()
    for f in saved:
        db.refresh(f)
    return saved


@router.get("/files/{file_id}")
def download_file(file_id: str, download: bool = False, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    f = _owned_file(file_id, db, current_user)
    path = _disk_path(f)
    if not os.path.exists(path):
        raise HTTPException(status_code=404, detail="File is missing on disk")
    inline = f.content_type in INLINE_TYPES and not download
    return FileResponse(
        path,
        media_type=f.content_type if inline else "application/octet-stream",
        filename=f.filename,
        content_disposition_type="inline" if inline else "attachment",
        headers={"X-Content-Type-Options": "nosniff"},
    )


@router.delete("/files/{file_id}")
def delete_file(file_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    f = _owned_file(file_id, db, current_user)
    db.delete(f)
    db.commit()
    return {"ok": True}
