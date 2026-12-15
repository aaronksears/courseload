from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db
from ..progress import recompute_progress
from .assignments import get_owned_assignment

router = APIRouter(prefix="/api", tags=["subtasks"])

# Every endpoint returns the whole assignment, so the page can swap it in with its new progress.


def _owned_subtask(subtask_id: str, db: Session, user: models.User) -> models.Subtask:
    s = db.query(models.Subtask).filter(
        models.Subtask.id == subtask_id, models.Subtask.owner_id == user.id
    ).first()
    if not s:
        raise HTTPException(status_code=404, detail="Checklist item not found")
    return s


def _save(a: models.Assignment, db: Session) -> models.Assignment:
    db.flush()
    db.expire(a, ["subtasks"])
    recompute_progress(a)
    db.commit()
    db.refresh(a)
    return a


def add_subtasks(a: models.Assignment, titles: list[str], db: Session) -> None:
    """Append checklist items (also used when a template is applied)."""
    start = max((s.position for s in a.subtasks), default=-1) + 1
    for i, title in enumerate(t.strip() for t in titles):
        if title:
            db.add(models.Subtask(assignment_id=a.id, owner_id=a.owner_id, title=title[:300], position=start + i))


@router.post("/assignments/{assignment_id}/subtasks", response_model=schemas.AssignmentOut)
def create_subtask(
    assignment_id: str,
    payload: schemas.SubtaskIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    a = get_owned_assignment(assignment_id, db, current_user)
    if not payload.title.strip():
        raise HTTPException(status_code=400, detail="A checklist item needs some text")
    add_subtasks(a, [payload.title], db)
    return _save(a, db)


@router.put("/assignments/{assignment_id}/subtasks/order", response_model=schemas.AssignmentOut)
def reorder_subtasks(
    assignment_id: str,
    payload: schemas.SubtaskOrder,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    a = get_owned_assignment(assignment_id, db, current_user)
    rank = {sid: i for i, sid in enumerate(payload.ids)}
    for s in a.subtasks:
        s.position = rank.get(s.id, len(rank) + s.position)
    return _save(a, db)


@router.put("/subtasks/{subtask_id}", response_model=schemas.AssignmentOut)
def update_subtask(
    subtask_id: str,
    payload: schemas.SubtaskUpdate,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    s = _owned_subtask(subtask_id, db, current_user)
    if payload.title is not None and payload.title.strip():
        s.title = payload.title.strip()[:300]
    if payload.done is not None:
        s.done = payload.done
    return _save(s.assignment, db)


@router.delete("/subtasks/{subtask_id}", response_model=schemas.AssignmentOut)
def delete_subtask(
    subtask_id: str,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    s = _owned_subtask(subtask_id, db, current_user)
    a = s.assignment
    db.delete(s)
    return _save(a, db)
