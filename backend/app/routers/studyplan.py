import datetime

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, schemas, auth
from ..database import get_db
from ..progress import recompute_progress
from ..studyplan import candidate_days, pick_dates, session_titles
from .assignments import get_owned_assignment

router = APIRouter(prefix="/api/assignments", tags=["study plans"])


def _effective_date(a: models.Assignment) -> datetime.date:
    return a.scheduled_date or a.preferred_date or a.due_date


def _load(db: Session, user: models.User, exclude: set[str]) -> dict[datetime.date, int]:
    """How many unfinished things already sit on each day."""
    load: dict[datetime.date, int] = {}
    rows = db.query(models.Assignment).filter(
        models.Assignment.owner_id == user.id, models.Assignment.status != "done"
    ).all()
    for a in rows:
        if a.id not in exclude:
            d = _effective_date(a)
            load[d] = load.get(d, 0) + 1
    return load


def _plan(exam: models.Assignment, payload: schemas.StudyPlanIn, db: Session, user: models.User):
    if payload.take_date > exam.due_date:
        raise HTTPException(status_code=400, detail="The day you take it can't be after the due date.")
    if payload.window_start and payload.take_date < payload.window_start:
        raise HTTPException(status_code=400, detail="The day you take it can't be before the window opens.")
    today = payload.today or datetime.date.today()
    unfinished = [s for s in exam.study_sessions if s.status != "done"]
    days = candidate_days(payload.start_date, payload.take_date, today, set(payload.skip_weekdays))
    if not days:
        raise HTTPException(status_code=400, detail="There are no days left to study before the test.")
    load = _load(db, user, {exam.id, *(s.id for s in unfinished)})
    dates = pick_dates(days, payload.sessions, load)
    titles = session_titles(exam.title, len(dates), payload.topics)
    return list(zip(dates, titles)), unfinished


@router.post("/{assignment_id}/study-plan/preview", response_model=schemas.StudyPlanPreview)
def preview_plan(
    assignment_id: str,
    payload: schemas.StudyPlanIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    exam = get_owned_assignment(assignment_id, db, current_user)
    plan, _ = _plan(exam, payload, db, current_user)
    return {"take_date": payload.take_date, "sessions": [{"date": d, "title": t} for d, t in plan]}


@router.post("/{assignment_id}/study-plan", response_model=schemas.AssignmentsChanged)
def save_plan(
    assignment_id: str,
    payload: schemas.StudyPlanIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Make (or remake) the plan. Finished sessions are kept; unfinished ones are replaced."""
    exam = get_owned_assignment(assignment_id, db, current_user)
    plan, unfinished = _plan(exam, payload, db, current_user)
    deleted = [s.id for s in unfinished]
    for s in unfinished:
        db.delete(s)
    exam.scheduled_date = payload.take_date
    exam.window_start = payload.window_start
    created = []
    for d, title in plan:
        s = models.Assignment(
            class_id=exam.class_id, owner_id=current_user.id, title=title, type="study",
            due_date=d, scheduled_date=d, estimated_minutes=payload.minutes, study_for_id=exam.id,
        )
        db.add(s)
        created.append(s)
    db.flush()
    db.expire(exam, ["study_sessions"])
    recompute_progress(exam)
    db.commit()
    for a in (exam, *created):
        db.refresh(a)
    return {"assignments": [exam, *created], "deleted": deleted}


@router.post("/{assignment_id}/study-plan/respread", response_model=schemas.AssignmentsChanged)
def respread_plan(
    assignment_id: str,
    payload: schemas.RespreadIn,
    current_user: models.User = Depends(auth.get_current_user),
    db: Session = Depends(get_db),
):
    """Move the unfinished sessions so they fit between today and the day you take the test.
    Used after the test day moves, or to catch up on missed sessions."""
    exam = get_owned_assignment(assignment_id, db, current_user)
    unfinished = sorted((s for s in exam.study_sessions if s.status != "done"), key=lambda s: s.due_date)
    if not unfinished:
        return {"assignments": [exam]}
    today = payload.today or datetime.date.today()
    take = exam.scheduled_date or exam.due_date
    start = max(today, unfinished[0].due_date)
    days = candidate_days(start, take, today, set(payload.skip_weekdays))
    if len(days) < len(unfinished):  # not enough room from the first session on: start today
        days = candidate_days(today, take, today, set(payload.skip_weekdays))
    if not days:
        raise HTTPException(status_code=400, detail="There are no days left to study before the test.")
    load = _load(db, current_user, {exam.id, *(s.id for s in unfinished)})
    dates = pick_dates(days, len(unfinished), load)
    # More sessions than days: double up on the latest days.
    while len(dates) < len(unfinished):
        dates.insert(0, dates[0])
    for s, d in zip(unfinished, dates):
        s.due_date = s.scheduled_date = d
        s.preferred_date = None
    db.commit()
    for a in (exam, *unfinished):
        db.refresh(a)
    return {"assignments": [exam, *unfinished]}
