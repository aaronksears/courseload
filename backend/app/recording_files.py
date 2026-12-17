"""Where recording audio and lecture photos live on disk, and cleanup when one is deleted.

Audio is stored at DATA_DIR/recordings/<owner id>/<part id>.<ext>, and photos at
DATA_DIR/recordings/<owner id>/photos/<recording id>/<photo id>.<ext>, next to the
database, so they're in the same Docker volume and backups as everything else.
Downloads (the term zip) arrange them by class and lecture with readable names.
"""
import os
import shutil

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


def photos_dir(owner_id: str, recording_id: str) -> str:
    return os.path.join(RECORDINGS_DIR, owner_id, "photos", recording_id)


def photo_path(photo: models.RecordingPhoto) -> str:
    return os.path.join(photos_dir(photo.owner_id, photo.recording_id), f"{photo.id}.{photo.ext}")


def remove_photo(photo: models.RecordingPhoto) -> None:
    try:
        os.remove(photo_path(photo))
    except FileNotFoundError:
        pass
    try:
        os.rmdir(photos_dir(photo.owner_id, photo.recording_id))  # only if now empty
    except OSError:
        pass


@event.listens_for(models.RecordingPart, "after_delete")
def _remove_from_disk(mapper, connection, target):
    remove_audio(target)


@event.listens_for(models.RecordingPhoto, "after_delete")
def _remove_photo_from_disk(mapper, connection, target):
    remove_photo(target)


@event.listens_for(models.Recording, "after_delete")
def _remove_photo_folder(mapper, connection, target):
    shutil.rmtree(photos_dir(target.owner_id, target.id), ignore_errors=True)
