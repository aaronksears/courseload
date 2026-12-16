"""Term dates and days off, so each class's lectures can be listed ahead of time."""
import datetime
import json
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, model_validator
from sqlalchemy.orm import Session

from .. import auth, models
from ..database import get_db

router = APIRouter(prefix="/api/terms", tags=["terms"])


class DayOff(BaseModel):
    start: datetime.date
    end: Optional[datetime.date] = None  # empty = one day
    label: str = ""

    @model_validator(mode="after")
    def _order(self):
        if self.end is None or self.end < self.start:
            self.end = self.start
        self.label = self.label.strip()[:80]
        return self


class TermIn(BaseModel):
    start_date: Optional[datetime.date] = None
    end_date: Optional[datetime.date] = None
    days_off: list[DayOff] = []

    @model_validator(mode="after")
    def _range(self):
        if self.start_date and self.end_date and self.end_date < self.start_date:
            raise ValueError("The last day of class is before the first day")
        return self


def _out(name: str, t: Optional[models.Term]) -> dict:
    return {
        "name": name,
        "start_date": t.start_date if t else None,
        "end_date": t.end_date if t else None,
        "days_off": json.loads(t.days_off or "[]") if t else [],
    }


@router.get("")
def list_terms(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every term name used on a class, with its dates if set."""
    names = {c.term for c in db.query(models.ClassModel).filter(models.ClassModel.owner_id == current_user.id) if c.term}
    saved = {t.name: t for t in db.query(models.Term).filter(models.Term.owner_id == current_user.id)}
    return [_out(n, saved.get(n)) for n in sorted(names | {n for n, t in saved.items() if t.start_date})]


@router.put("/{name}")
def save_term(name: str, payload: TermIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    name = name.strip()
    if not name:
        raise HTTPException(status_code=400, detail="Term name is required")
    t = db.query(models.Term).filter(models.Term.owner_id == current_user.id, models.Term.name == name).first()
    if not t:
        t = models.Term(owner_id=current_user.id, name=name)
        db.add(t)
    t.start_date, t.end_date = payload.start_date, payload.end_date
    days = sorted(payload.days_off, key=lambda d: d.start)
    t.days_off = json.dumps([{"start": d.start.isoformat(), "end": d.end.isoformat(), "label": d.label} for d in days])
    db.commit()
    return _out(name, t)
