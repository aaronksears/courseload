import datetime as dt

from app import models
from app.database import SessionLocal
from helpers import make_recording, transcribe, upload_part


def test_finished_upload_is_queued(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"])
    queue = client.get("/api/engine/queue").json()
    assert [q["id"] for q in queue] == [part["id"]]
    assert queue[0]["recording_title"] == "Cell structure"


def test_unfinished_upload_not_queued(client):
    rec = make_recording(client)
    upload_part(client, rec["id"], finish=False)
    assert client.get("/api/engine/queue").json() == []


def test_claim_twice_conflicts(client):
    part = upload_part(client, make_recording(client)["id"])
    assert client.post(f"/api/parts/{part['id']}/claim").status_code == 200
    assert client.post(f"/api/parts/{part['id']}/claim").status_code == 409


def test_transcript_is_saved_and_searchable(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"])
    out = transcribe(client, part["id"], [
        {"start": 4.0, "end": 6.0, "speaker": "SPEAKER_01", "text": "Any questions?"},
        {"start": 0.5, "end": 3.5, "speaker": "SPEAKER_00", "text": "Today: photosynthesis basics"},
    ])
    assert out["status"] == "transcribed" and out["words"] == 5 and out["speakers"] == 2
    assert out["duration_sec"] == 6.0
    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert [l["text"] for l in full["parts"][0]["lines"]] == ["Today: photosynthesis basics", "Any questions?"]
    assert full["status"] == "transcribed"
    hits = client.get("/api/search?q=photosynthesis").json()["lectures"]
    assert hits and hits[0]["recording_id"] == rec["id"]


def test_stale_claim_goes_back_to_waiting(client):
    part = upload_part(client, make_recording(client)["id"])
    client.post(f"/api/parts/{part['id']}/claim")
    db = SessionLocal()
    p = db.get(models.RecordingPart, part["id"])
    p.progress_at = p.claimed_at = dt.datetime.utcnow() - dt.timedelta(minutes=31)
    db.commit()
    db.close()
    queue = client.get("/api/engine/queue").json()
    assert queue[0]["status"] == "waiting"


def test_fail_then_retry(client):
    part = upload_part(client, make_recording(client)["id"])
    client.post(f"/api/parts/{part['id']}/claim")
    failed = client.post(f"/api/parts/{part['id']}/fail", json={"error": "Model crashed"}).json()
    assert failed["status"] == "failed" and failed["error"] == "Model crashed"
    again = client.post(f"/api/parts/{part['id']}/retry").json()
    assert again["status"] == "waiting" and again["error"] == ""


def test_recording_status_rolls_up(client):
    rec = make_recording(client)
    p1 = upload_part(client, rec["id"])
    upload_part(client, rec["id"])
    transcribe(client, p1["id"], [{"start": 0, "end": 1, "text": "hi"}])
    assert client.get(f"/api/recordings/{rec['id']}").json()["status"] == "waiting"


def test_release_puts_part_back_in_line(client):
    part = upload_part(client, make_recording(client)["id"])
    client.post(f"/api/parts/{part['id']}/claim")
    client.post(f"/api/parts/{part['id']}/progress", json={"progress": 40})
    out = client.post(f"/api/parts/{part['id']}/release").json()
    assert out["status"] == "waiting" and out["progress"] == 0
    assert client.post(f"/api/parts/{part['id']}/release").status_code == 409
    assert client.post(f"/api/parts/{part['id']}/claim").status_code == 200
