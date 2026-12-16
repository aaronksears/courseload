import datetime as dt
import os

from sqlalchemy import text

from app import models
from app.database import SessionLocal
from app.recording_files import audio_path, recordings_dir


def _user(db):
    u = models.User(username=f"m{os.urandom(4).hex()}", name="M", password_hash="x")
    db.add(u)
    db.commit()
    return u


def test_fts_finds_inserted_line():
    db = SessionLocal()
    u = _user(db)
    rec = models.Recording(owner_id=u.id, title="Cells", date=dt.date(2027, 1, 6))
    part = models.RecordingPart(owner_id=u.id, recording=rec)
    part.lines.append(models.TranscriptLine(idx=0, start=1, end=2, speaker="SPEAKER_00", text="The mitochondria makes energy"))
    db.add(rec)
    db.commit()
    line_id = part.lines[0].id
    hits = db.execute(text("SELECT rowid FROM transcript_fts WHERE transcript_fts MATCH 'mitochondria'")).scalars().all()
    assert line_id in hits
    db.close()


def test_deleting_recording_deletes_parts_lines_and_file():
    db = SessionLocal()
    u = _user(db)
    rec = models.Recording(owner_id=u.id, title="Cells", date=dt.date(2027, 1, 6))
    part = models.RecordingPart(owner_id=u.id, recording=rec, ext="m4a")
    part.lines.append(models.TranscriptLine(idx=0, text="ribosome unique-word-xyz"))
    db.add(rec)
    db.commit()
    recordings_dir(u.id)
    path = audio_path(part)
    with open(path, "wb") as f:
        f.write(b"audio")
    db.delete(rec)
    db.commit()
    assert not os.path.exists(path)
    assert db.query(models.TranscriptLine).filter(models.TranscriptLine.text.like("%unique-word-xyz%")).count() == 0
    hits = db.execute(text("SELECT rowid FROM transcript_fts WHERE transcript_fts MATCH 'ribosome'")).scalars().all()
    assert hits == []
    db.close()
