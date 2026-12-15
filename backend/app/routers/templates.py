"""Assignment templates: save a setup like "Lab report" (type, notes, usual steps) and reuse it."""
import datetime
import json

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db
from .classes import get_owned_class

router = APIRouter(prefix="/api/templates", tags=["templates"])


def get_owned_template(template_id: str, db: Session, user: models.User) -> models.AssignmentTemplate:
    t = db.query(models.AssignmentTemplate).filter(
        models.AssignmentTemplate.id == template_id, models.AssignmentTemplate.owner_id == user.id
    ).first()
    if not t:
        raise HTTPException(status_code=404, detail="Template not found")
    return t


def _store(payload: schemas.TemplateIn) -> dict:
    data = payload.model_dump()
    data["subtasks"] = json.dumps([s for s in data["subtasks"] if s["title"].strip()])
    return data


def template_subtasks(template: models.AssignmentTemplate) -> list[dict]:
    try:
        return [s for s in json.loads(template.subtasks or "[]") if s.get("title")]
    except ValueError:
        return []


def apply_template_extras(db: Session, assignment: models.Assignment, template: models.AssignmentTemplate) -> None:
    """Copy what a template brings beyond the assignment's own fields: its checklist."""
    for i, item in enumerate(template_subtasks(template)):
        db.add(models.Subtask(
            assignment_id=assignment.id, owner_id=assignment.owner_id,
            title=str(item["title"]).strip()[:300], position=i,
        ))


@router.get("", response_model=list[schemas.TemplateOut])
def list_templates(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return (
        db.query(models.AssignmentTemplate)
        .filter(models.AssignmentTemplate.owner_id == current_user.id)
        .order_by(models.AssignmentTemplate.name)
        .all()
    )


@router.post("", response_model=schemas.TemplateOut)
def create_template(payload: schemas.TemplateIn, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    t = models.AssignmentTemplate(owner_id=current_user.id, **_store(payload))
    db.add(t)
    db.commit()
    db.refresh(t)
    return t


@router.put("/{template_id}", response_model=schemas.TemplateOut)
def update_template(
    template_id: str,
    payload: schemas.TemplateIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    t = get_owned_template(template_id, db, current_user)
    for key, value in _store(payload).items():
        setattr(t, key, value)
    db.commit()
    db.refresh(t)
    return t


@router.delete("/{template_id}")
def delete_template(template_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    db.delete(get_owned_template(template_id, db, current_user))
    db.commit()
    return {"ok": True}


@router.post("/{template_id}/apply", response_model=schemas.AssignmentOut)
def apply_template(
    template_id: str,
    payload: schemas.TemplateApplyIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Create an assignment from a template. Anything the payload leaves empty comes from the template."""
    t = get_owned_template(template_id, db, current_user)
    get_owned_class(payload.class_id, db, current_user)
    data = payload.model_dump(exclude={"class_id"})
    data["title"] = data["title"].strip() or t.title or t.name
    for key in ("description", "points", "due_time"):
        data[key] = data[key] or getattr(t, key)
    if "type" not in payload.model_fields_set:
        data["type"] = t.type
    if not data.get("preferred_date") and t.lead_days:
        data["preferred_date"] = data["due_date"] - datetime.timedelta(days=t.lead_days)
    data["scheduled_date"] = data.get("scheduled_date") or data.get("preferred_date") or data["due_date"]
    a = models.Assignment(class_id=payload.class_id, owner_id=current_user.id, **data)
    db.add(a)
    db.flush()
    apply_template_extras(db, a, t)
    db.commit()
    db.refresh(a)
    return a
