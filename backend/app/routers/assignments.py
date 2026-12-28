import datetime
import uuid

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, schemas, auth, study_guides
from ..recurrence import occurrence_dates, numbered_title
from ..database import get_db
from ..progress import apply_status_to_items, progress_items, recompute_progress, restore_items
from .classes import get_owned_class
from .templates import get_owned_template, apply_template_extras

router = APIRouter(prefix="/api/assignments", tags=["assignments"])


def get_owned_assignment(assignment_id: str, db: Session, user: models.User) -> models.Assignment:
    a = db.query(models.Assignment).filter(
        models.Assignment.id == assignment_id, models.Assignment.owner_id == user.id
    ).first()
    if not a:
        raise HTTPException(status_code=404, detail="Assignment not found")
    return a


@router.get("", response_model=list[schemas.AssignmentOut])
def list_assignments(
    class_id: str | None = None,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    q = db.query(models.Assignment).filter(models.Assignment.owner_id == current_user.id)
    if class_id:
        q = q.filter(models.Assignment.class_id == class_id)
    return q.order_by(models.Assignment.due_date).all()


@router.post("/class/{class_id}", response_model=schemas.AssignmentOut)
def create_assignment(
    class_id: str,
    payload: schemas.AssignmentIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    get_owned_class(class_id, db, current_user)  # ensures ownership + existence
    data = payload.model_dump()
    if not data.get("scheduled_date"):
        data["scheduled_date"] = data.get("preferred_date") or data.get("due_date")
    a = models.Assignment(class_id=class_id, owner_id=current_user.id, **data)
    db.add(a)
    db.commit()
    db.refresh(a)
    return a


@router.post("/class/{class_id}/series", response_model=list[schemas.AssignmentOut])
def create_series(
    class_id: str,
    payload: schemas.AssignmentSeriesIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Create one assignment per date of a repeat rule. They share a series_id."""
    get_owned_class(class_id, db, current_user)
    rule = payload.repeat
    data = payload.model_dump(exclude={"repeat", "scheduled_date", "template_id"})
    template = None
    if payload.template_id:
        template = get_owned_template(payload.template_id, db, current_user)
    first_due = data["due_date"]
    # A preferred date keeps the same lead time on every copy.
    lead = (first_due - data["preferred_date"]) if data.get("preferred_date") else None
    series_id = str(uuid.uuid4())
    created = []
    for n, due in enumerate(occurrence_dates(first_due, rule.freq, rule.until, rule.weekdays), start=1):
        preferred = due - lead if lead is not None else None
        row = dict(data, title=numbered_title(data["title"], n), due_date=due, preferred_date=preferred)
        a = models.Assignment(
            class_id=class_id, owner_id=current_user.id, series_id=series_id,
            scheduled_date=preferred or due, **{k: v for k, v in row.items() if k != "scheduled_date"},
        )
        db.add(a)
        created.append(a)
    if template:
        db.flush()
        for a in created:
            apply_template_extras(db, a, template)
    db.commit()
    for a in created:
        db.refresh(a)
    return created


def _series_rows(series_id: str, from_date: datetime.date | None, db: Session, user: models.User):
    q = db.query(models.Assignment).filter(
        models.Assignment.owner_id == user.id, models.Assignment.series_id == series_id
    )
    if from_date:
        q = q.filter(models.Assignment.due_date >= from_date)
    return q.order_by(models.Assignment.due_date).all()


@router.put("/series/{series_id}", response_model=list[schemas.AssignmentOut])
def update_series(
    series_id: str,
    payload: schemas.SeriesUpdate,
    from_date: datetime.date | None = None,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Copy title/type/time/points/description to every assignment in the series due on or after from_date."""
    rows = _series_rows(series_id, from_date, db, current_user)
    if not rows:
        raise HTTPException(status_code=404, detail="Series not found")
    changes = payload.model_dump(exclude_unset=True)
    if "type" in changes:
        changes["type"] = schemas.AssignmentIn.validate_type(changes["type"])
    # Numbered titles ("Quiz {n}") renumber from the first one being changed.
    all_rows = _series_rows(series_id, None, db, current_user)
    position = {a.id: i for i, a in enumerate(all_rows, start=1)}
    for a in rows:
        for key, value in changes.items():
            setattr(a, key, numbered_title(value, position[a.id]) if key == "title" else value)
    db.commit()
    for a in rows:
        db.refresh(a)
    return rows


@router.delete("/series/{series_id}")
def delete_series(
    series_id: str,
    from_date: datetime.date | None = None,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Delete the whole series, or only the ones due on or after from_date."""
    rows = _series_rows(series_id, from_date, db, current_user)
    for a in rows:
        db.delete(a)
    db.commit()
    return {"deleted": [a.id for a in rows]}


@router.get("/{assignment_id}", response_model=schemas.AssignmentOut)
def get_assignment(assignment_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return get_owned_assignment(assignment_id, db, current_user)


@router.put("/{assignment_id}", response_model=schemas.AssignmentOut)
def update_assignment(
    assignment_id: str,
    payload: schemas.AssignmentUpdate,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    a = get_owned_assignment(assignment_id, db, current_user)
    changes = payload.model_dump(exclude_unset=True)
    done_items = changes.pop("done_items", None)
    if "type" in changes:
        changes["type"] = schemas.AssignmentIn.validate_type(changes["type"])
    if progress_items(a):
        changes.pop("progress", None)  # set by the checklist / study sessions
    for key, value in changes.items():
        setattr(a, key, value)
    if "status" in changes:
        if done_items is None:
            apply_status_to_items(a, changes["status"])
        else:
            restore_items(a, done_items)
        # A finished or reopened study session moves its exam's progress.
        if a.study_for is not None:
            db.flush()
            recompute_progress(a.study_for)
    db.commit()
    db.refresh(a)
    return a


@router.delete("/{assignment_id}")
def delete_assignment(
    assignment_id: str,
    with_sessions: bool = False,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Delete an assignment. An exam's study sessions go too with with_sessions=true,
    otherwise they stay as ordinary items."""
    a = get_owned_assignment(assignment_id, db, current_user)
    parent = a.study_for
    deleted = [a.id]
    for s in list(a.study_sessions):
        if with_sessions:
            deleted.append(s.id)
            db.delete(s)
        else:
            s.study_for_id = None
    study_guides.delete_for_exam(db, a.id)
    db.delete(a)
    if parent is not None:
        db.flush()
        db.expire(parent, ["study_sessions"])
        recompute_progress(parent)
    db.query(models.AssignmentTopic).filter(models.AssignmentTopic.assignment_id.in_(deleted)).delete()
    db.commit()
    return {"ok": True, "deleted": deleted, "parent": schemas.AssignmentOut.model_validate(parent) if parent else None}
