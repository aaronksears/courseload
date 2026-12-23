"""Web Push: notifications on phones and browsers, even when CourseLoad is closed.

The server signs each push with its own key pair (VAPID). The pair is made the
first time it's needed and kept at DATA_DIR/push/vapid.pem, so it survives
updates and moves with the data folder. Apple, Google and Mozilla deliver the
pushes for free; nothing needs an account.
"""
import base64
import datetime
import json
import logging
import os
import threading
import urllib.parse

from cryptography.hazmat.primitives import serialization
from sqlalchemy.orm import Session

from . import models, netguard
from .database import DATA_DIR

log = logging.getLogger("homework_tracker.push")

PUSH_DIR = os.path.join(DATA_DIR, "push")
KEY_FILE = os.path.join(PUSH_DIR, "vapid.pem")
# Push services ask for a contact in case a server misbehaves: a mailto: or https: address.
CONTACT = os.environ.get("PUSH_CONTACT", "https://github.com/aaronksears/courseload").strip()
_lock = threading.Lock()
_vapid = None


def _key():
    global _vapid
    from py_vapid import Vapid

    with _lock:
        if _vapid is None:
            if os.path.exists(KEY_FILE):
                _vapid = Vapid.from_file(KEY_FILE)
            else:
                os.makedirs(PUSH_DIR, exist_ok=True)
                v = Vapid()
                v.generate_keys()
                v.save_key(KEY_FILE)
                os.chmod(KEY_FILE, 0o600)
                _vapid = v
            # py_vapid's strict check refuses a contact link with a path, like the default
            # CONTACT, though the standard allows it. Without this every push fails.
            _vapid.conf["no-strict"] = True
    return _vapid


def public_key() -> str:
    """The key browsers need to subscribe (applicationServerKey), base64url."""
    raw = _key().public_key.public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint
    )
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def send(sub: models.PushSubscription, payload: dict, ttl: int = 6 * 3600) -> str:
    """Send one notification. Returns "ok", "gone" (the device unsubscribed) or "failed"."""
    import requests
    from pywebpush import WebPushException, webpush

    contact = CONTACT if CONTACT.startswith(("mailto:", "https://")) else f"mailto:{CONTACT}"
    # The browser supplies this address, so keep it off the home network. Push services
    # answer directly, so redirects (which could lead back inside) aren't followed.
    session = requests.Session()
    session.max_redirects = 0
    try:
        url = urllib.parse.urlparse(sub.endpoint)
        netguard.public_addresses(url.hostname, url.port or 443)
        webpush(
            subscription_info={"endpoint": sub.endpoint, "keys": {"p256dh": sub.p256dh, "auth": sub.auth}},
            data=json.dumps(payload),
            vapid_private_key=_key(),
            vapid_claims={"sub": contact},
            ttl=ttl,
            timeout=15,
            requests_session=session,
        )
        return "ok"
    except WebPushException as e:
        code = getattr(e.response, "status_code", None)
        if code in (404, 410):
            return "gone"
        log.warning("Push to %s failed: %s", sub.label or sub.id, e)
        return "failed"
    except Exception:
        log.exception("Push to %s failed", sub.label or sub.id)
        return "failed"


def send_to_user(db: Session, user: models.User, payload: dict, ttl: int = 6 * 3600) -> dict:
    """Send to every device the user turned notifications on for. Forgets devices
    that have unsubscribed (uninstalled the app, turned notifications off)."""
    counts = {"sent": 0, "failed": 0, "removed": 0}
    subs = db.query(models.PushSubscription).filter(models.PushSubscription.owner_id == user.id).all()
    for sub in subs:
        result = send(sub, payload, ttl)
        if result == "ok":
            sub.last_ok_at = datetime.datetime.utcnow()
            counts["sent"] += 1
        elif result == "gone":
            db.delete(sub)
            counts["removed"] += 1
        else:
            counts["failed"] += 1
    db.commit()
    return counts
