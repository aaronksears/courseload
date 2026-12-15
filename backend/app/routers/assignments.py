from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db
from .classes import get_owned_class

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
    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(a, key, value)
    db.commit()
    db.refresh(a)
    return a


@router.delete("/{assignment_id}")
def delete_assignment(assignment_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    a = get_owned_assignment(assignment_id, db, current_user)
    db.delete(a)
    db.commit()
    return {"ok": True}
