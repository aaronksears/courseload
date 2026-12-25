"""Schedules by day, your own and those family members share with you. See app/schedule.py."""
import datetime
from typing import Literal, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.orm import Session

from .. import auth, family, models, schedule
from ..database import get_db

router = APIRouter(prefix="/api/schedule", tags=["schedule"])
MAX_DAYS = 42


class SharingIn(BaseModel):
    classes: Optional[bool] = None
    week: Optional[bool] = None
    day: Optional[bool] = None


@router.get("/people")
def people(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """You and everyone in your family, with what each one shares."""
    return [{"id": p.id, "name": p.name, "me": p.id == user.id, **schedule.shares(p)}
            for p in [user, *family.people(user, db)]]


@router.put("/sharing")
def set_sharing(payload: SharingIn, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    changes = payload.model_dump(exclude_none=True)
    if any(changes.values()) and not family.people(user, db):
        raise HTTPException(status_code=400, detail="There's nobody in your family group to share with yet.")
    for key, value in changes.items():
        setattr(user, f"share_{key}", value)
    db.commit()
    return schedule.shares(user)


@router.get("")
def get_schedule(start: datetime.date, end: Optional[datetime.date] = None, view: Literal["day", "week"] = "day",
                 person: Optional[str] = None, user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    end = end or start
    if not 0 <= (end - start).days < MAX_DAYS:
        raise HTTPException(status_code=400, detail=f"Ask for 1 to {MAX_DAYS} days at a time.")
    if not person or person == user.id:
        return schedule.build(db, user, view, start, end, mine=True)
    who = next((p for p in family.people(user, db) if p.id == person), None)
    if not who:
        raise HTTPException(status_code=404, detail="Not found")
    return schedule.build(db, who, view, start, end, mine=False, viewer=user)
