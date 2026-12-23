"""One-click updates.

The app can't safely rebuild its own container, so it only *asks* for an update by
writing data/update/request.json. A small systemd service on the host
(scripts/install-updater.sh sets it up) notices the file, backs up the database,
pulls the latest code from GitHub, rebuilds and restarts the app, and reports
progress back in data/update/status.json, which this router reads.
"""
import datetime
import json
import os
import urllib.error
import urllib.request

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.orm import Session

from .. import models, auth
from ..database import get_db, DATA_DIR

router = APIRouter(prefix="/api", tags=["update"])

APP_VERSION = os.environ.get("APP_VERSION", "").strip()
UPDATE_REPO = os.environ.get("UPDATE_REPO", "aaronksears/courseload").strip()
UPDATE_BRANCH = os.environ.get("UPDATE_BRANCH", "main").strip()
UPDATE_DIR = os.path.join(DATA_DIR, "update")
STATUS_FILE = os.path.join(UPDATE_DIR, "status.json")
REQUEST_FILE = os.path.join(UPDATE_DIR, "request.json")
INSTALLED_FILE = os.path.join(UPDATE_DIR, "installed")


def _admin_usernames(db: Session) -> set:
    """Who may update the app: UPDATE_ADMINS in .env, or else the first account created."""
    configured = {u.strip().lower() for u in os.environ.get("UPDATE_ADMINS", "").split(",") if u.strip()}
    if configured:
        return configured
    first = db.query(models.User).order_by(models.User.created_at.asc()).first()
    return {first.username.lower()} if first else set()


def is_admin(user: models.User, db: Session) -> bool:
    return user.username.lower() in _admin_usernames(db)


def admins(db: Session) -> list[models.User]:
    names = _admin_usernames(db)
    return [u for u in db.query(models.User).all() if u.username.lower() in names]


def require_admin(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)) -> models.User:
    if not is_admin(user, db):
        raise HTTPException(status_code=403, detail="Only the app's owner can do that.")
    return user


def _read_status() -> dict:
    try:
        with open(STATUS_FILE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _request_age_seconds():
    try:
        return datetime.datetime.now().timestamp() - os.path.getmtime(REQUEST_FILE)
    except OSError:
        return None


@router.get("/health")
def health():
    return {"ok": True, "version": APP_VERSION or None}


@router.get("/update/status")
def update_status(user: models.User = Depends(auth.get_current_user), db: Session = Depends(get_db)):
    can_update = user.username.lower() in _admin_usernames(db)
    if not can_update:
        return {"can_update": False}
    status = _read_status()
    age = _request_age_seconds()
    return {
        "can_update": True,
        "updater_installed": os.path.exists(INSTALLED_FILE),
        "version": APP_VERSION or None,
        "repo": UPDATE_REPO,
        "branch": UPDATE_BRANCH,
        "pending": age is not None,
        # A request that nobody picked up for 2 minutes means the host service isn't running.
        "stalled": age is not None and age > 120 and status.get("state") != "running",
        "status": status,
    }


def _github(path: str) -> dict:
    req = urllib.request.Request(
        f"https://api.github.com/repos/{UPDATE_REPO}/{path}",
        headers={"Accept": "application/vnd.github+json", "User-Agent": "homework-tracker-updater"},
    )
    with urllib.request.urlopen(req, timeout=10) as resp:
        return json.load(resp)


@router.get("/update/check")
def update_check(_: models.User = Depends(require_admin)):
    """Compare the running version with the newest commit on GitHub."""
    try:
        latest = _github(f"commits/{UPDATE_BRANCH}")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            raise HTTPException(502, "GitHub didn't find the repository. If it's private, updates still work, but the app can't preview them.")
        raise HTTPException(502, f"GitHub answered {e.code}. Try again in a few minutes.")
    except Exception:
        raise HTTPException(502, "Couldn't reach GitHub from the server.")

    latest_sha = latest["sha"]
    result = {
        "current": APP_VERSION or None,
        "latest": latest_sha,
        "latest_message": latest["commit"]["message"].splitlines()[0],
        "latest_date": latest["commit"]["committer"]["date"],
        "up_to_date": bool(APP_VERSION) and APP_VERSION == latest_sha,
        "behind_by": None,
        "changes": [],
    }
    if APP_VERSION and APP_VERSION != latest_sha:
        try:
            cmp = _github(f"compare/{APP_VERSION}...{latest_sha}")
            result["behind_by"] = cmp.get("ahead_by")
            result["changes"] = [c["commit"]["message"].splitlines()[0] for c in reversed(cmp.get("commits", []))][:15]
        except Exception:
            pass  # The summary is a nice-to-have; the update itself doesn't need it.
    return result


@router.post("/update/start", status_code=202)
def update_start(user: models.User = Depends(require_admin)):
    if not os.path.exists(INSTALLED_FILE):
        raise HTTPException(409, "The updater isn't set up on the server yet. Run: sudo bash scripts/install-updater.sh")
    if _read_status().get("state") == "running" or os.path.exists(REQUEST_FILE):
        raise HTTPException(409, "An update is already in progress.")
    os.makedirs(UPDATE_DIR, exist_ok=True)
    tmp = REQUEST_FILE + ".tmp"
    with open(tmp, "w") as f:
        json.dump({"requested_by": user.username, "requested_at": datetime.datetime.utcnow().isoformat() + "Z"}, f)
    os.replace(tmp, REQUEST_FILE)
    return {"ok": True}
