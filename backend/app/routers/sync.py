import datetime
import json
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy import func
from sqlalchemy.orm import Session

from .. import models, auth, sync
from ..database import get_db
from .classes import get_owned_class

router = APIRouter(prefix="/api/sync", tags=["sync"])


class SourceIn(BaseModel):
    kind: str
    label: str = ""
    url: str
    token: str = ""
    class_id: Optional[str] = None


class SourceUpdate(BaseModel):
    label: Optional[str] = None
    url: Optional[str] = None
    token: Optional[str] = None
    class_id: Optional[str] = None
    enabled: Optional[bool] = None
    include_new: Optional[bool] = None


class CourseUpdate(BaseModel):
    course: str
    skip: Optional[bool] = None
    class_id: Optional[str] = None
    remove_existing: bool = False  # with skip=True: delete its not-started assignments


def _courses(s: models.SyncSource, db: Session) -> list:
    settings = sync.load_settings(s)
    prefix = f"{s.id}|"
    counts = dict(db.query(models.Assignment.external_course, func.count(models.Assignment.id)).filter(
        models.Assignment.owner_id == s.owner_id, models.Assignment.external_course.like(prefix + "%")
    ).group_by(models.Assignment.external_course).all())
    last = (settings.get("last_run") or {}).get("per_course", {})
    out = []
    for name, entry in settings["courses"].items():
        out.append({
            "course": name,
            "class_id": entry.get("class_id"),
            "skip": bool(entry.get("skip")),
            "count": counts.get(prefix + name, 0),
            "in_feed": last.get(name, {}).get("seen", 0),
        })
    return sorted(out, key=lambda c: (c["skip"], c["course"].lower()))


def _out(s: models.SyncSource, db: Session = None) -> dict:
    # Never send the token or the full feed link back to the browser; both work like passwords.
    settings = sync.load_settings(s)
    return {
        "id": s.id, "kind": s.kind, "label": s.label, "class_id": s.class_id, "enabled": s.enabled,
        "url_hint": (s.url[:40] + "…") if len(s.url) > 40 else s.url,
        "has_token": bool(s.token),
        "last_synced_at": s.last_synced_at.isoformat() + "Z" if s.last_synced_at else None,
        "last_status": s.last_status,
        "include_new": settings["include_new"],
        "last_run": settings.get("last_run"),
        "courses": _courses(s, db) if db is not None else [],
    }


def _owned(source_id, db, user) -> models.SyncSource:
    s = db.query(models.SyncSource).filter(models.SyncSource.id == source_id,
                                           models.SyncSource.owner_id == user.id).first()
    if not s:
        raise HTTPException(status_code=404, detail="Sync source not found")
    return s


def _check(kind, url, token, class_id, db, user):
    if kind not in sync.KINDS:
        raise HTTPException(status_code=400, detail="Unknown sync type.")
    try:
        url = sync.normalize_url(url)
    except sync.SyncError as e:
        raise HTTPException(status_code=400, detail=str(e))
    if kind == "canvas_api" and not token:
        raise HTTPException(status_code=400, detail="A Canvas access token is required.")
    if class_id:
        get_owned_class(class_id, db, user)
    return url


@router.get("/sources")
def list_sources(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    rows = db.query(models.SyncSource).filter(models.SyncSource.owner_id == user.id).order_by(
        models.SyncSource.created_at).all()
    return [_out(s, db) for s in rows]


@router.post("/sources")
def add_source(payload: SourceIn, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    url = _check(payload.kind, payload.url, payload.token.strip(), payload.class_id, db, user)
    s = models.SyncSource(owner_id=user.id, kind=payload.kind, label=payload.label.strip(), url=url,
                          token=payload.token.strip(), class_id=payload.class_id or None)
    db.add(s)
    db.commit()
    db.refresh(s)
    result = sync.run_source(db, s)  # sync right away so you see whether the link works
    db.refresh(s)
    return {"source": _out(s, db), "result": result}


@router.patch("/sources/{source_id}")
def update_source(source_id: str, payload: SourceUpdate, user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    s = _owned(source_id, db, user)
    data = payload.model_dump(exclude_unset=True)
    if "url" in data or "token" in data or "class_id" in data:
        s.url = _check(s.kind, data.get("url", s.url), data.get("token", s.token) or s.token,
                       data.get("class_id", s.class_id), db, user)
    if "include_new" in data:
        settings = sync.load_settings(s)
        settings["include_new"] = bool(data.pop("include_new"))
        s.settings = json.dumps(settings)
    for k, v in data.items():
        if k == "url":
            continue
        if k == "token" and not v:
            continue  # blank means keep the existing token
        setattr(s, k, v.strip() if isinstance(v, str) else v)
    db.commit()
    return _out(s, db)


@router.patch("/sources/{source_id}/course")
def update_course(source_id: str, payload: CourseUpdate, user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    """Skip/include one course from a feed, or send it to a different class."""
    s = _owned(source_id, db, user)
    settings = sync.load_settings(s)
    entry = settings["courses"].get(payload.course)
    if entry is None:
        raise HTTPException(status_code=404, detail="That course hasn't shown up in this feed yet.")
    mine = db.query(models.Assignment).filter(
        models.Assignment.owner_id == user.id, models.Assignment.external_course == f"{s.id}|{payload.course}")
    moved = removed = kept = 0
    if payload.class_id is not None and payload.class_id != entry.get("class_id"):
        klass = get_owned_class(payload.class_id, db, user)
        entry["class_id"] = klass.id
        moved = mine.update({models.Assignment.class_id: klass.id}, synchronize_session=False)
    if payload.skip is not None:
        entry["skip"] = payload.skip
        if payload.skip and payload.remove_existing:
            for a in mine.all():
                if a.status == "not_started" and not a.progress and not a.files:
                    db.delete(a)
                    removed += 1
                else:
                    kept += 1
    s.settings = json.dumps(settings)
    db.commit()
    result = None
    if payload.skip is False:
        result = sync.run_source(db, s)  # bring the course's assignments back right away
    return {"source": _out(s, db), "moved": moved, "removed": removed, "kept": kept, "result": result}


@router.delete("/sources/{source_id}")
def delete_source(source_id: str, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    s = _owned(source_id, db, user)
    db.delete(s)  # assignments it brought in stay
    db.commit()
    return {"ok": True}


@router.post("/sources/{source_id}/run")
def run_one(source_id: str, user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    s = _owned(source_id, db, user)
    result = sync.run_source(db, s)
    return {"source": _out(s, db), "result": result}


@router.post("/run")
def run_mine(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return sync.run_all(db, user.id)
