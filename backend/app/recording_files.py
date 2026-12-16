"""Where recording audio lives on disk, and cleanup when a part is deleted.

Audio is stored at DATA_DIR/recordings/<owner id>/<part id>.<ext>, next to the
database, so it's in the same Docker volume and backups as everything else.
"""
import os

from sqlalchemy import event

from . import models
from .database import DATA_DIR

RECORDINGS_DIR = os.path.join(DATA_DIR, "recordings")


def recordings_dir(owner_id: str) -> str:
    path = os.path.join(RECORDINGS_DIR, owner_id)
    os.makedirs(path, exist_ok=True)
    return path


def audio_path(part: models.RecordingPart) -> str:
    return os.path.join(RECORDINGS_DIR, part.owner_id, f"{part.id}.{part.ext}")


def remove_audio(part: models.RecordingPart) -> None:
    try:
        os.remove(audio_path(part))
    except FileNotFoundError:
        pass


@event.listens_for(models.RecordingPart, "after_delete")
def _remove_from_disk(mapper, connection, target):
    remove_audio(target)
