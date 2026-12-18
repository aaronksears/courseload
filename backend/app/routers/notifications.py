"""Morning digest settings and the devices that get notifications."""
import datetime
import re
from typing import Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, field_validator
from sqlalchemy.orm import Session

from .. import auth, digest, models, push
from ..database import get_db

router = APIRouter(prefix="/api", tags=["notifications"])


class DigestSettingsIn(BaseModel):
    enabled: Optional[bool] = None
    time: Optional[str] = None

    @field_validator("time")
    @classmethod
    def _hhmm(cls, v):
        if v is None:
            return v
        m = re.fullmatch(r"(\d{1,2}):(\d{2})", v.strip())
        if not m or int(m.group(1)) > 23 or int(m.group(2)) > 59:
            raise ValueError("Use a time like 07:30")
        return f"{int(m.group(1)):02d}:{m.group(2)}"


class SubscriptionIn(BaseModel):
    endpoint: str
    keys: dict
    label: str = ""


def _device(s: models.PushSubscription) -> dict:
    return {"id": s.id, "label": s.label or "Browser", "endpoint": s.endpoint,
            "created_at": s.created_at, "last_ok_at": s.last_ok_at}


def _settings(db: Session, user: models.User) -> dict:
    subs = db.query(models.PushSubscription).filter(models.PushSubscription.owner_id == user.id) \
        .order_by(models.PushSubscription.created_at).all()
    return {
        "enabled": bool(user.digest_enabled),
        "time": user.digest_time or "07:30",
        "timezone": str(digest.APP_TZ),
        "devices": [_device(s) for s in subs],
    }


@router.get("/digest")
def get_digest(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Today's digest. The Mac app shows this as its own notification."""
    return digest.build(db, current_user)


@router.get("/digest/upcoming")
def upcoming_digests(days: int = 7, current_user: models.User = Depends(auth.get_current_user),
                     db: Session = Depends(get_db)):
    """The digest for today and the next few days, as things stand now. The iPhone app
    schedules these as its own notifications and redoes them each time it refreshes."""
    days = max(1, min(days, 14))
    start = digest.local_now().date()
    out = []
    for i in range(days):
        d = digest.build(db, current_user, start + datetime.timedelta(days=i))
        out.append({"date": d["date"], "title": d["title"], "body": d["body"]})
    return {**_settings(db, current_user), "digests": out}


@router.get("/digest/settings")
def get_settings(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    return _settings(db, current_user)


@router.put("/digest/settings")
def put_settings(payload: DigestSettingsIn, current_user: models.User = Depends(auth.get_current_user),
                 db: Session = Depends(get_db)):
    if payload.enabled is not None:
        current_user.digest_enabled = payload.enabled
    if payload.time is not None and payload.time != current_user.digest_time:
        current_user.digest_time = payload.time
        # A later time today should still send today's digest.
        if digest.local_now().strftime("%H:%M") < payload.time:
            current_user.digest_sent_on = None
    db.commit()
    return _settings(db, current_user)


@router.post("/digest/test")
def send_test(current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    """Send today's digest to every phone and browser now."""
    d = digest.build(db, current_user)
    counts = push.send_to_user(db, current_user, {"title": d["title"], "body": d["body"], "path": d["path"], "tag": "digest"})
    return {**counts, "digest": d}


@router.get("/push/key")
def push_key(_: models.User = Depends(auth.get_current_user)):
    return {"key": push.public_key()}


@router.post("/push/subscriptions")
def subscribe(payload: SubscriptionIn, current_user: models.User = Depends(auth.get_current_user),
              db: Session = Depends(get_db)):
    p256dh, auth_key = payload.keys.get("p256dh"), payload.keys.get("auth")
    if not payload.endpoint.startswith("https://") or not p256dh or not auth_key:
        raise HTTPException(400, "That isn't a push subscription")
    sub = db.query(models.PushSubscription).filter(models.PushSubscription.endpoint == payload.endpoint).first()
    if sub is None:
        sub = models.PushSubscription(endpoint=payload.endpoint)
        db.add(sub)
    # A device that was signed in to another account now belongs to this one.
    sub.owner_id = current_user.id
    sub.p256dh, sub.auth = p256dh, auth_key
    sub.label = payload.label.strip()[:60]
    db.commit()
    return _settings(db, current_user)


@router.delete("/push/subscriptions/{sub_id}")
def unsubscribe(sub_id: str, current_user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    sub = db.query(models.PushSubscription).filter(
        models.PushSubscription.id == sub_id, models.PushSubscription.owner_id == current_user.id).first()
    if sub:
        db.delete(sub)
        db.commit()
    return _settings(db, current_user)


def send_due_digests(db: Session) -> int:
    """Called once a minute: send each user's digest when their time comes."""
    now = digest.local_now()
    sent = 0
    users = db.query(models.User).filter(models.User.digest_enabled.is_(True)).all()
    for user in users:
        if not digest.due_now(user, now):
            continue
        has_devices = db.query(models.PushSubscription).filter(models.PushSubscription.owner_id == user.id).count()
        user.digest_sent_on = now.date()
        db.commit()
        if not has_devices:
            continue
        d = digest.build(db, user, now.date())
        push.send_to_user(db, user, {"title": d["title"], "body": d["body"], "path": d["path"], "tag": "digest"})
        sent += 1
    return sent
