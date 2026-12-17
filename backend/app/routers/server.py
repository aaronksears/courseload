"""Server health for Settings: disk space, backups and the Cloudflare tunnel.

Only the app's owner (the same people who can update it) sees this.
"""
import datetime
import json
import os
import shutil
import time
import urllib.error
import urllib.request

from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import FileResponse

from .. import backups, models
from ..database import DATA_DIR, DB_PATH
from .update import APP_VERSION, require_admin

router = APIRouter(prefix="/api/server", tags=["server"])

# cloudflared answers /ready on its metrics port when it's started with
# --metrics (docker-compose.yml does this). "readyConnections" counts its live
# links to Cloudflare; 0 means the web address is down.
TUNNEL_READY_URL = os.environ.get("TUNNEL_READY_URL", "http://cloudflared:20241/ready").strip()
STARTED = time.time()
LOW_SPACE = 0.85  # warn when the disk is this full


def _dir_size(path: str) -> int:
    total = 0
    for root, _dirs, files in os.walk(path):
        for f in files:
            try:
                total += os.lstat(os.path.join(root, f)).st_size
            except OSError:
                pass
    return total


def _file_size(path: str) -> int:
    try:
        return os.path.getsize(path)
    except OSError:
        return 0


def disk() -> dict:
    usage = shutil.disk_usage(DATA_DIR)
    parts = [
        {"id": "recordings", "label": "Lecture audio and photos", "bytes": _dir_size(os.path.join(DATA_DIR, "recordings"))},
        {"id": "uploads", "label": "Attached files", "bytes": _dir_size(os.path.join(DATA_DIR, "uploads"))},
        {"id": "database", "label": "Database", "bytes": sum(_file_size(DB_PATH + s) for s in ("", "-wal", "-shm"))},
        {"id": "backups", "label": "Backups", "bytes": _dir_size(backups.BACKUP_DIR)},
    ]
    mine = sum(p["bytes"] for p in parts)
    # Count space reserved for the system as used, so used + free adds up to the disk.
    used = usage.total - usage.free
    parts.append({"id": "other", "label": "System and other apps", "bytes": max(0, used - mine)})
    return {
        "total": usage.total,
        "used": used,
        "free": usage.free,
        "percent": round(used / usage.total * 100, 1) if usage.total else 0,
        "low": bool(usage.total) and used / usage.total >= LOW_SPACE,
        "parts": parts,
    }


def tunnel(request: Request) -> dict:
    via = bool(request.headers.get("cf-ray"))
    if not TUNNEL_READY_URL:
        return {"state": "off", "via_cloudflare": via}
    try:
        with urllib.request.urlopen(TUNNEL_READY_URL, timeout=2) as resp:
            body = json.loads(resp.read() or b"{}")
            conns = int(body.get("readyConnections") or 0)
            return {"state": "connected" if conns > 0 else "down", "connections": conns, "via_cloudflare": via}
    except urllib.error.HTTPError as e:
        # 503 with readyConnections 0: running but cut off from Cloudflare.
        return {"state": "down", "connections": 0, "via_cloudflare": via, "detail": f"cloudflared answered {e.code}"}
    except Exception:
        # Not running, not in this Docker network, or started without --metrics.
        return {"state": "unknown", "via_cloudflare": via}


@router.get("/health")
def health(request: Request, _: models.User = Depends(require_admin)):
    rows = backups.listing()
    last = rows[0] if rows else None
    age_hours = None
    if last:
        at = datetime.datetime.fromisoformat(last["at"])
        age_hours = round((datetime.datetime.now(datetime.timezone.utc) - at).total_seconds() / 3600, 1)
    return {
        "disk": disk(),
        "backups": {
            "last": last,
            "age_hours": age_hours,
            "ok": age_hours is not None and age_hours <= 36,
            "recent": rows[:6],
            "nightly_hour": backups.BACKUP_HOUR,
            "keep_nightly": backups.KEEP_NIGHTLY,
        },
        "tunnel": tunnel(request),
        "app": {"version": APP_VERSION or None, "uptime_sec": int(time.time() - STARTED)},
    }


@router.post("/backups")
def backup_now(_: models.User = Depends(require_admin)):
    return backups.make_manual()


@router.get("/backups/{name}")
def download_backup(name: str, _: models.User = Depends(require_admin)):
    path = backups.path_of(name)
    if not path:
        raise HTTPException(404, "No backup with that name")
    return FileResponse(path, media_type="application/octet-stream", filename=f"courseload-{name}")
