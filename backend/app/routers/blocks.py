"""Work blocks for the daily planner: time set aside on a day for an assignment or anything else."""
import datetime

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db
from .assignments import get_owned_assignment

router = APIRouter(prefix="/api/blocks", tags=["blocks"])


def _owned_block(block_id: str, db: Session, user: models.User) -> models.WorkBlock:
    b = db.query(models.WorkBlock).filter(models.WorkBlock.id == block_id, models.WorkBlock.owner_id == user.id).first()
    if not b:
        raise HTTPException(status_code=404, detail="Block not found")
    return b


@router.get("", response_model=list[schemas.WorkBlockOut])
def list_blocks(
    start: datetime.date,
    end: datetime.date | None = None,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Blocks from start through end (inclusive); just one day when end is left out."""
    return (
        db.query(models.WorkBlock)
        .filter(
            models.WorkBlock.owner_id == current_user.id,
            models.WorkBlock.date >= start,
            models.WorkBlock.date <= (end or start),
        )
        .order_by(models.WorkBlock.date, models.WorkBlock.start)
        .all()
    )


@router.post("", response_model=schemas.WorkBlockOut)
def create_block(
    payload: schemas.WorkBlockIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    if payload.assignment_id:
        get_owned_assignment(payload.assignment_id, db, current_user)
    elif not payload.title.strip():
        raise HTTPException(status_code=422, detail="A block needs an assignment or a title")
    b = models.WorkBlock(owner_id=current_user.id, **payload.model_dump())
    db.add(b)
    db.commit()
    db.refresh(b)
    return b


@router.put("/{block_id}", response_model=schemas.WorkBlockOut)
def update_block(
    block_id: str,
    payload: schemas.WorkBlockUpdate,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    b = _owned_block(block_id, db, current_user)
    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(b, key, value)
    db.commit()
    db.refresh(b)
    return b


@router.delete("/{block_id}")
def delete_block(block_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    db.delete(_owned_block(block_id, db, current_user))
    db.commit()
    return {"ok": True}
