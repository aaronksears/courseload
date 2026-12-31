from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

from .. import drawings, models, notes, schemas, auth, study_guides
from ..database import get_db

router = APIRouter(prefix="/api/classes", tags=["classes"])


def get_owned_class(class_id: str, db: Session, user: models.User) -> models.ClassModel:
    klass = db.query(models.ClassModel).filter(
        models.ClassModel.id == class_id, models.ClassModel.owner_id == user.id
    ).first()
    if not klass:
        raise HTTPException(status_code=404, detail="Class not found")
    return klass


@router.get("", response_model=list[schemas.ClassOut])
def list_classes(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id).order_by(
        models.ClassModel.name
    ).all()


@router.post("", response_model=schemas.ClassOut)
def create_class(
    payload: schemas.ClassIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    klass = models.ClassModel(owner_id=current_user.id, **payload.model_dump(exclude={"archived", "summary_instructions", "icon", "icon_color"}),
                              archived=bool(payload.archived), summary_instructions=payload.summary_instructions or "", icon=payload.icon or "", icon_color=payload.icon_color or "")
    db.add(klass)
    db.commit()
    notes.reconcile(db, current_user.id)  # a note for each lecture
    db.refresh(klass)
    return klass


class ArchiveTermIn(BaseModel):
    term: str
    archived: bool = True


@router.post("/archive-term")
def archive_term(
    payload: ArchiveTermIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Archive (or unarchive) every class in one semester at once."""
    rows = db.query(models.ClassModel).filter(
        models.ClassModel.owner_id == current_user.id, models.ClassModel.term == payload.term
    ).all()
    for c in rows:
        c.archived = payload.archived
    db.commit()
    notes.reconcile(db, current_user.id)
    return {"updated": len(rows)}


@router.get("/{class_id}", response_model=schemas.ClassOut)
def get_class(class_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return get_owned_class(class_id, db, current_user)


@router.put("/{class_id}", response_model=schemas.ClassOut)
def update_class(
    class_id: str,
    payload: schemas.ClassIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    klass = get_owned_class(class_id, db, current_user)
    for key, value in payload.model_dump().items():
        if key in ("archived", "summary_instructions", "icon", "icon_color") and value is None:
            continue
        setattr(klass, key, value)
    db.commit()
    notes.reconcile(db, current_user.id)
    db.refresh(klass)
    return klass


@router.delete("/{class_id}")
def delete_class(class_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    klass = get_owned_class(class_id, db, current_user)
    # Recordings outlive their class: they move to "no class" instead of being deleted.
    from ..topics import rehome
    for rec in db.query(models.Recording).filter(models.Recording.class_id == klass.id):
        rec.class_id = None
        if rec.topic_tags:
            db.flush()
            rehome(rec, db)
    ids = [a.id for a in klass.assignments]
    if ids:
        db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id.in_(ids)).delete()
    study_guides.delete_for_class(db, klass.id)
    drawings.class_deleted(db, klass)
    notes.class_deleted(db, klass)
    db.delete(klass)
    db.commit()
    return {"ok": True}
