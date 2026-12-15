import datetime
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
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


def _out(s: models.SyncSource) -> dict:
    # Never send the token or the full feed link back to the browser; both work like passwords.
    return {
        "id": s.id, "kind": s.kind, "label": s.label, "class_id": s.class_id, "enabled": s.enabled,
        "url_hint": (s.url[:40] + "…") if len(s.url) > 40 else s.url,
        "has_token": bool(s.token),
        "last_synced_at": s.last_synced_at.isoformat() + "Z" if s.last_synced_at else None,
        "last_status": s.last_status,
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
    return [_out(s) for s in rows]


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
    return {"source": _out(s), "result": result}


@router.patch("/sources/{source_id}")
def update_source(source_id: str, payload: SourceUpdate, user: models.User = Depends(auth.get_current_user),
                  db: Session = Depends(get_db)):
    s = _owned(source_id, db, user)
    data = payload.model_dump(exclude_unset=True)
    if "url" in data or "token" in data or "class_id" in data:
        s.url = _check(s.kind, data.get("url", s.url), data.get("token", s.token) or s.token,
                       data.get("class_id", s.class_id), db, user)
    for k, v in data.items():
        if k == "url":
            continue
        if k == "token" and not v:
            continue  # blank means keep the existing token
        setattr(s, k, v.strip() if isinstance(v, str) else v)
    db.commit()
    return _out(s)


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
    return {"source": _out(s), "result": result}


@router.post("/run")
def run_mine(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return sync.run_all(db, user.id)
