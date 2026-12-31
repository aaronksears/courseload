"""Terms (semesters): their name, dates, finals week and days off.

A class belongs to a term by name (ClassModel.term). A Term row holds that name's
dates. Renaming a term here renames it on every class too, so the two never drift
apart, and renaming onto a term you already have merges them.
"""
import datetime
import json
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, model_validator
from sqlalchemy.orm import Session

from .. import auth, drawings, models, notes
from ..database import get_db

router = APIRouter(prefix="/api/terms", tags=["terms"])

NAME_MAX = 60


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
    """Fields left out keep their saved value."""
    name: Optional[str] = None  # a new name renames the term (and its classes)
    merge: bool = False  # renaming onto a term that already exists: merge into it
    start_date: Optional[datetime.date] = None
    end_date: Optional[datetime.date] = None
    finals_start: Optional[datetime.date] = None
    finals_end: Optional[datetime.date] = None
    days_off: list[DayOff] = []
    class_ids: list[str] = []  # classes to move into this term

    @model_validator(mode="after")
    def _range(self):
        if self.start_date and self.end_date and self.end_date < self.start_date:
            raise ValueError("The last day of class is before the first day")
        if self.name is not None:
            self.name = " ".join(self.name.split())[:NAME_MAX]
        return self


def _check(t: models.Term) -> Optional[str]:
    """Checked on the saved result, so a partial save can't leave dates out of order."""
    if t.start_date and t.end_date and t.end_date < t.start_date:
        return "The last day of class is before the first day"
    if t.finals_start and t.finals_end < t.finals_start:
        return "Finals end before they start"
    if t.finals_start and t.start_date and t.finals_start < t.start_date:
        return "Finals start before the first day of class"
    return None


def _out(name: str, t: Optional[models.Term], classes: list[models.ClassModel]) -> dict:
    mine = [c for c in classes if c.term == name]
    return {
        "name": name,
        "start_date": t.start_date if t else None,
        "end_date": t.end_date if t else None,
        "finals_start": t.finals_start if t else None,
        "finals_end": t.finals_end if t else None,
        "days_off": json.loads(t.days_off or "[]") if t else [],
        "classes": len(mine),
        "archived": bool(mine) and all(c.archived for c in mine),
    }


def _classes(db: Session, user: models.User) -> list[models.ClassModel]:
    return db.query(models.ClassModel).filter(models.ClassModel.owner_id == user.id).all()


def _saved(db: Session, user: models.User, name: str) -> Optional[models.Term]:
    return db.query(models.Term).filter(models.Term.owner_id == user.id, models.Term.name == name).first()


@router.get("")
def list_terms(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Every term: the names used on classes plus any saved on their own."""
    classes = _classes(db, current_user)
    saved = {t.name: t for t in db.query(models.Term).filter(models.Term.owner_id == current_user.id)}
    names = {c.term for c in classes if c.term} | set(saved)
    return [_out(n, saved.get(n), classes) for n in sorted(names)]


@router.put("/{name}")
def save_term(name: str, payload: TermIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    """Create or edit a term. Setting `name` renames it, on every class too."""
    name = " ".join(name.split())
    if not name:
        raise HTTPException(status_code=400, detail="Term name is required")
    sent = set(payload.model_fields_set)
    merged = False
    t = _saved(db, current_user, name)
    classes = _classes(db, current_user)

    new = payload.name if "name" in sent else name
    if not new:
        raise HTTPException(status_code=400, detail="Give the term a name")
    if new != name:
        target = _saved(db, current_user, new)
        taken = target is not None or any(c.term == new for c in classes)
        if taken and not payload.merge:
            raise HTTPException(status_code=409, detail={
                "code": "term_exists", "message": f"You already have a term called {new}."})
        for c in classes:
            if c.term == name:
                c.term = new
        if target is not None:
            merged = True
            # Merging: dates from either term fill in what the other is missing.
            if t is not None:
                for col in ("start_date", "end_date", "finals_start", "finals_end"):
                    if getattr(target, col) is None:
                        setattr(target, col, getattr(t, col))
                if json.loads(target.days_off or "[]") == []:
                    target.days_off = t.days_off
                db.delete(t)
            t = target
        elif t is not None:
            t.name = new
        notes.term_renamed(db, current_user.id, name, new)
        drawings.term_renamed(db, current_user.id, name, new)
        name = new

    if merged:
        # A blank field in the editor doesn't wipe out a date the other term had.
        sent -= {c for c in ("start_date", "end_date", "finals_start", "finals_end") if getattr(payload, c) is None}
        if not payload.days_off:
            sent.discard("days_off")
    if t is None:
        t = models.Term(owner_id=current_user.id, name=name)
        db.add(t)
    for col in ("start_date", "end_date", "finals_start", "finals_end"):
        if col in sent:
            setattr(t, col, getattr(payload, col))
    if "days_off" in sent:
        days = sorted(payload.days_off, key=lambda d: d.start)
        t.days_off = json.dumps([{"start": d.start.isoformat(), "end": d.end.isoformat(), "label": d.label} for d in days])
    if payload.class_ids:
        wanted = set(payload.class_ids)
        for c in classes:
            if c.id in wanted:
                c.term = name
    # Finals on one day: either end of the week alone means that day.
    t.finals_start = t.finals_start or t.finals_end
    t.finals_end = t.finals_end or t.finals_start
    problem = _check(t)
    if problem:
        db.rollback()
        raise HTTPException(status_code=422, detail=problem)
    db.commit()
    notes.reconcile(db, current_user.id)
    return _out(name, t, classes)


@router.delete("/{name}")
def delete_term(name: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Forget a term's dates. Its classes keep their term name (and so keep the term
    listed); a term with no classes disappears."""
    t = _saved(db, current_user, " ".join(name.split()))
    if t is not None:
        db.delete(t)
        db.commit()
        notes.reconcile(db, current_user.id)
    return {"ok": True}
