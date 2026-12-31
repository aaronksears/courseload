"""Database backups in DATA_DIR/backups.

- nightly-YYYY-MM-DD.db: made by the app each night (the last BACKUP_KEEP_NIGHTLY are kept)
- manual-YYYYMMDD-HHMMSS.db: made with "Back up now" in Settings (the last 5 are kept)
- homework-YYYYMMDD-HHMMSS.db: made by the updater before each update (it prunes its own)

They hold the database only: classes, assignments, notes, transcripts and summaries.
Audio, handwriting and attached files stay in the data folder; a Proxmox backup of the whole
container covers those.
"""
import datetime
import os
import sqlite3

from .database import DATA_DIR, DB_PATH

BACKUP_DIR = os.path.join(DATA_DIR, "backups")
KEEP_NIGHTLY = int(os.environ.get("BACKUP_KEEP_NIGHTLY", "14"))
KEEP_MANUAL = 5
BACKUP_HOUR = int(os.environ.get("BACKUP_HOUR", "3"))  # local time; -1 turns nightly backups off
KINDS = {"nightly": "Nightly", "manual": "Manual", "homework": "Before an update"}


def _copy(dest: str) -> str:
    os.makedirs(BACKUP_DIR, exist_ok=True)
    tmp = dest + ".part"
    src = sqlite3.connect(DB_PATH)
    dst = sqlite3.connect(tmp)
    try:
        # SQLite's backup API makes a consistent copy even while the app is writing.
        src.backup(dst)
    finally:
        dst.close()
        src.close()
    os.replace(tmp, dest)
    return dest


def _prune(prefix: str, keep: int) -> None:
    mine = sorted((f for f in os.listdir(BACKUP_DIR) if f.startswith(prefix) and f.endswith(".db")), reverse=True)
    for name in mine[keep:]:
        try:
            os.remove(os.path.join(BACKUP_DIR, name))
        except OSError:
            pass


def make_manual() -> dict:
    name = f"manual-{datetime.datetime.now().strftime('%Y%m%d-%H%M%S')}.db"
    _copy(os.path.join(BACKUP_DIR, name))
    _prune("manual-", KEEP_MANUAL)
    return describe(name)


def make_nightly(today: datetime.date) -> bool:
    """Make tonight's backup unless it exists. Returns True if one was made."""
    path = os.path.join(BACKUP_DIR, f"nightly-{today.isoformat()}.db")
    if os.path.exists(path):
        return False
    _copy(path)
    _prune("nightly-", KEEP_NIGHTLY)
    return True


def describe(name: str) -> dict:
    path = os.path.join(BACKUP_DIR, name)
    st = os.stat(path)
    kind = name.split("-", 1)[0]
    return {
        "name": name,
        "kind": KINDS.get(kind, "Backup"),
        "size": st.st_size,
        "at": datetime.datetime.fromtimestamp(st.st_mtime, datetime.timezone.utc).isoformat(),
    }


def listing() -> list[dict]:
    if not os.path.isdir(BACKUP_DIR):
        return []
    names = [f for f in os.listdir(BACKUP_DIR) if f.endswith(".db")]
    rows = [describe(n) for n in names]
    return sorted(rows, key=lambda r: r["at"], reverse=True)


def path_of(name: str) -> str | None:
    """The file for a name from listing(), or None (never a path outside BACKUP_DIR)."""
    if not os.path.isdir(BACKUP_DIR) or not name.endswith(".db"):
        return None
    if name not in os.listdir(BACKUP_DIR):
        return None
    return os.path.join(BACKUP_DIR, name)
