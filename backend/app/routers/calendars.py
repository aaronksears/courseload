"""Calendar links (Google Calendar and other iCal feeds) shown in the planner. See app/calendars.py."""
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import func
from sqlalchemy.orm import Session

from .. import auth, calendars, models, sync
from ..database import get_db

router = APIRouter(prefix="/api/calendars", tags=["calendars"])
COLOR = r"^#[0-9a-fA-F]{6}$"
MAX_CALENDARS = 20


class CalendarIn(BaseModel):
    url: str
    name: str = Field("", max_length=80)
    color: str = Field("#2D6296", pattern=COLOR)
    shared: bool = True


class CalendarUpdate(BaseModel):
    name: Optional[str] = Field(None, max_length=80)
    color: Optional[str] = Field(None, pattern=COLOR)
    shared: Optional[bool] = None


class SeriesHidden(BaseModel):
    key: str = Field(max_length=1000)
    hidden: bool


def _list(user: models.User, db: Session) -> list:
    counts = dict(db.query(models.CalendarEvent.calendar_id, func.count(models.CalendarEvent.id)).filter(
        models.CalendarEvent.owner_id == user.id).group_by(models.CalendarEvent.calendar_id).all())
    off, hidden = calendars.hidden(db, user.id), {}
    for cid, uid in db.query(models.CalendarEvent.calendar_id, models.CalendarEvent.uid).filter(
            models.CalendarEvent.owner_id == user.id).distinct() if off else []:
        if calendars.series_key(uid) in off:
            hidden.setdefault(cid, set()).add(calendars.series_key(uid))
    # The link itself never goes back to a browser: anyone who has it can read the calendar.
    return [{"id": c.id, "name": c.name, "color": c.color, "shared": c.shared, "events": counts.get(c.id, 0), "hidden": len(hidden.get(c.id, ())),
             "last_synced_at": c.last_synced_at.isoformat() + "Z" if c.last_synced_at else None, "error": c.error or ""}
            for c in db.query(models.Calendar).filter(models.Calendar.owner_id == user.id)
            .order_by(models.Calendar.created_at)]


def _owned(calendar_id: str, user: models.User, db: Session) -> models.Calendar:
    c = db.get(models.Calendar, calendar_id)
    if not c or c.owner_id != user.id:
        raise HTTPException(status_code=404, detail="Calendar not found")
    return c


@router.get("")
def list_calendars(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _list(user, db)


@router.post("")
def add_calendar(payload: CalendarIn, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    try:
        url = sync.normalize_url(payload.url)
    except sync.SyncError as e:
        raise HTTPException(status_code=400, detail=str(e))
    mine = db.query(models.Calendar).filter(models.Calendar.owner_id == user.id).all()
    if any(c.url == url for c in mine):
        raise HTTPException(status_code=409, detail="You've already added that calendar.")
    if len(mine) >= MAX_CALENDARS:
        raise HTTPException(status_code=400, detail=f"You can add up to {MAX_CALENDARS} calendars.")
    cal = models.Calendar(owner_id=user.id, url=url, name=payload.name.strip() or "Google Calendar",
                          color=payload.color, shared=payload.shared)
    db.add(cal)
    db.commit()
    if not calendars.refresh(db, cal):  # a link that doesn't work isn't worth keeping
        error = cal.error
        db.delete(cal)
        db.commit()
        raise HTTPException(status_code=400, detail=error)
    return _list(user, db)


@router.post("/refresh")
def refresh(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    calendars.refresh_all(db, user.id)
    return _list(user, db)


@router.patch("/{calendar_id}")
def update_calendar(calendar_id: str, payload: CalendarUpdate, user: models.User = Depends(auth.get_current_user),
                    db: Session = Depends(get_db)):
    cal = _owned(calendar_id, user, db)
    for key, value in payload.model_dump(exclude_none=True).items():
        if key != "name" or value.strip():
            setattr(cal, key, value.strip() if key == "name" else value)
    db.commit()
    return _list(user, db)


@router.get("/{calendar_id}/series")
def repeating(calendar_id: str, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """The calendar's repeating events, to choose which ones to leave out of CourseLoad."""
    return calendars.series(db, _owned(calendar_id, user, db))


@router.put("/{calendar_id}/series")
def hide_series(calendar_id: str, payload: SeriesHidden, user: models.User = Depends(auth.get_current_user),
                db: Session = Depends(get_db)):
    cal = _owned(calendar_id, user, db)
    off = payload.key in calendars.hidden(db, user.id)
    if payload.hidden and not off:
        if not any(s["key"] == payload.key for s in calendars.series(db, cal)):
            raise HTTPException(status_code=404, detail="That event isn't in this calendar any more.")
        db.add(models.HiddenSeries(calendar_id=cal.id, series=payload.key))
    elif off and not payload.hidden:  # whichever of their calendars it was hidden from
        mine = [c.id for c in db.query(models.Calendar).filter(models.Calendar.owner_id == user.id)]
        db.query(models.HiddenSeries).filter(models.HiddenSeries.calendar_id.in_(mine), models.HiddenSeries.series == payload.key).delete()
    db.commit()
    db.refresh(cal)
    return calendars.series(db, cal)


@router.delete("/{calendar_id}")
def remove_calendar(calendar_id: str, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    db.delete(_owned(calendar_id, user, db))
    db.commit()
    return _list(user, db)
