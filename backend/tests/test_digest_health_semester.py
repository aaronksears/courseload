import datetime
import io
import os
import zipfile

from app import digest, models
from app.database import SessionLocal
from app.routers import notifications
from helpers import make_recording, transcribe, upload_part


def _add(client, class_id, title, due, **extra):
    r = client.post(f"/api/assignments/class/{class_id}", json={"title": title, "due_date": due, **extra})
    assert r.status_code == 200, r.text
    return r.json()


def _user(client):
    db = SessionLocal()
    me = client.get("/api/auth/me").json()
    return db, db.query(models.User).filter(models.User.id == me["id"]).first()


# ---------- digest ----------

def test_meeting_weekdays():
    assert digest.meeting_weekdays("M,W,F") == {0, 2, 4}
    assert digest.meeting_weekdays("TTh") == {1, 3}
    assert digest.meeting_weekdays("") == set()


def test_digest_content(client, new_class):
    today = datetime.date(2027, 1, 13)  # a Wednesday
    c = new_class(client, name="Bio 210", meeting_days="MWF", start_time="10:00", room="2105 JKB")
    _add(client, c["id"], "Lab report", "2027-01-15", scheduled_date="2027-01-13")
    _add(client, c["id"], "Reading ch. 5", "2027-01-14")
    _add(client, c["id"], "Midterm", "2027-01-18", type="exam")
    _add(client, c["id"], "Old worksheet", "2027-01-10")
    done = _add(client, c["id"], "Finished quiz", "2027-01-14")
    client.put(f"/api/assignments/{done['id']}", json={"status": "done"})
    db, user = _user(client)
    d = digest.build(db, user, today)
    db.close()
    assert d["title"] == "Wednesday: 1 thing planned"
    labels = [s["label"] for s in d["sections"]]
    assert labels == ["Planned for today", "Overdue", "Due soon", "Classes today", "Tests this week"]
    assert "Today: Lab report" in d["body"]
    assert "Reading ch. 5 (tomorrow)" in d["body"]
    assert "Classes: Bio 210 10am" in d["body"]
    assert "Next test: Midterm in 5 days" in d["body"]
    assert "Finished quiz" not in d["body"]


def test_digest_skips_days_off_and_archived(client, new_class):
    c = new_class(client, name="Chem", term="Winter 2027", meeting_days="MWF")
    client.put("/api/terms/Winter 2027", json={"start_date": "2027-01-06", "end_date": "2027-04-15",
                                               "days_off": [{"start": "2027-01-13", "label": "Snow day"}]})
    db, user = _user(client)
    d = digest.build(db, user, datetime.date(2027, 1, 13))
    assert not any(s["label"] == "Classes today" for s in d["sections"])
    assert d["body"].startswith("A clear day")
    db.close()


def test_upcoming_digests(client, new_class, monkeypatch):
    now = datetime.datetime(2027, 1, 13, 6, 0)
    monkeypatch.setattr(digest, "local_now", lambda: now)
    c = new_class(client, name="Bio 210", meeting_days="MWF", start_time="10:00")
    _add(client, c["id"], "Lab report", "2027-01-15")
    r = client.get("/api/digest/upcoming", params={"days": 3})
    assert r.status_code == 200, r.text
    data = r.json()
    assert [d["date"] for d in data["digests"]] == ["2027-01-13", "2027-01-14", "2027-01-15"]
    assert all(d["title"] and "body" in d for d in data["digests"])
    assert "Lab report" in data["digests"][2]["body"] or "Lab report" in data["digests"][2]["title"]
    assert data["time"] and "enabled" in data
    assert len(client.get("/api/digest/upcoming", params={"days": 99}).json()["digests"]) == 14


def test_due_now_window():
    u = models.User(digest_enabled=True, digest_time="07:30", digest_sent_on=None)
    at = lambda h, m: datetime.datetime(2027, 1, 13, h, m)  # noqa: E731
    assert not digest.due_now(u, at(7, 29))
    assert digest.due_now(u, at(7, 30))
    assert digest.due_now(u, at(9, 0))
    assert not digest.due_now(u, at(16, 0))  # too late to be a morning digest
    u.digest_sent_on = datetime.date(2027, 1, 13)
    assert not digest.due_now(u, at(8, 0))
    u.digest_sent_on, u.digest_enabled = None, False
    assert not digest.due_now(u, at(8, 0))


def test_settings_and_subscriptions(client, other_client):
    s = client.get("/api/digest/settings").json()
    assert s["enabled"] is True and s["time"] == "07:30" and s["devices"] == []
    assert client.put("/api/digest/settings", json={"time": "6:45"}).json()["time"] == "06:45"
    assert client.put("/api/digest/settings", json={"time": "25:00"}).status_code == 422
    assert len(client.get("/api/push/key").json()["key"]) > 80
    sub = {"endpoint": "https://web.push.apple.com/abc", "keys": {"p256dh": "k", "auth": "a"}, "label": "iPhone"}
    devices = client.post("/api/push/subscriptions", json=sub).json()["devices"]
    assert [d["label"] for d in devices] == ["iPhone"]
    # Another account can't remove it, and re-subscribing the same device moves it over.
    assert other_client.delete(f"/api/push/subscriptions/{devices[0]['id']}").json()["devices"] == []
    assert client.get("/api/digest/settings").json()["devices"]
    assert client.post("/api/push/subscriptions", json={**sub, "endpoint": "http://x"}).status_code == 400


def test_scheduled_send_marks_day_and_forgets_gone_devices(client, monkeypatch):
    sent = []
    monkeypatch.setattr(notifications.push, "send", lambda sub, payload, ttl=0: sent.append((sub.endpoint, payload)) or "gone")
    monkeypatch.setattr(notifications.digest, "local_now", lambda: datetime.datetime(2027, 1, 13, 7, 31))
    client.put("/api/digest/settings", json={"time": "07:30"})
    client.post("/api/push/subscriptions", json={"endpoint": "https://fcm.googleapis.com/x", "keys": {"p256dh": "k", "auth": "a"}})
    db = SessionLocal()
    notifications.send_due_digests(db)
    notifications.send_due_digests(db)  # a second tick the same morning sends nothing
    db.close()
    mine = [p for e, p in sent if e == "https://fcm.googleapis.com/x"]
    assert len(mine) == 1 and mine[0]["path"] == "/day"
    assert client.get("/api/digest/settings").json()["devices"] == []


# ---------- server health ----------

def test_health_is_owner_only(client, other_client):
    # The first account in the test database is the owner; these two are later ones.
    assert other_client.get("/api/server/health").status_code == 403


def test_health_and_backups(client, monkeypatch):
    monkeypatch.setenv("UPDATE_ADMINS", client.get("/api/auth/me").json()["username"])
    h = client.get("/api/server/health").json()
    assert h["disk"]["total"] > 0 and {p["id"] for p in h["disk"]["parts"]} >= {"recordings", "database", "other"}
    assert h["tunnel"]["state"] in ("unknown", "connected", "down")
    made = client.post("/api/server/backups").json()
    assert made["kind"] == "Manual" and made["size"] > 0
    h = client.get("/api/server/health").json()
    assert h["backups"]["last"]["name"] == made["name"] and h["backups"]["ok"]
    r = client.get(f"/api/server/backups/{made['name']}")
    assert r.status_code == 200 and r.content[:15] == b"SQLite format 3"
    assert client.get("/api/server/backups/..%2Fhomework.db").status_code == 404


def test_nightly_backup_once_a_day():
    from app import backups
    day = datetime.date(2031, 5, 5)
    assert backups.make_nightly(day)
    assert not backups.make_nightly(day)
    assert os.path.exists(os.path.join(backups.BACKUP_DIR, "nightly-2031-05-05.db"))


# ---------- semester wrap-up ----------

def _png_upload(client, assignment_id, name="board.png", body=b"\x89PNG fake", ctype="image/png"):
    r = client.post(f"/api/assignments/{assignment_id}/files", files={"files": (name, body, ctype)})
    assert r.status_code == 200, r.text


def test_export_zip_and_delete_photos(client, new_class):
    c = new_class(client, name="Physics 121", term="Fall 2031")
    a = _add(client, c["id"], "Problem set 1", "2031-09-10")
    client.post(f"/api/assignments/{a['id']}/subtasks", json={"title": "Part A"})
    _png_upload(client, a["id"])
    _png_upload(client, a["id"], name="notes.pdf", body=b"%PDF", ctype="application/pdf")
    rec = make_recording(client, c["id"], title="Lecture 1", date="2031-09-03")
    part = upload_part(client, rec["id"], pieces=(b"audio",))
    transcribe(client, part["id"], [{"start": 0, "end": 2, "text": "Newton's laws"}])

    t = {row["term"]: row for row in client.get("/api/semester/terms").json()}["Fall 2031"]
    assert t["classes"] == 1 and t["assignments"] == 1 and t["files"] == 2 and t["photos"] == 1 and t["lectures"] == 1

    r = client.get("/api/semester/export.zip", params={"term": "Fall 2031"})
    assert r.status_code == 200, r.text
    z = zipfile.ZipFile(io.BytesIO(r.content))
    names = set(z.namelist())
    root = "CourseLoad - Fall 2031/Physics 121"
    assert f"{root}/Class info.md" in names
    assert f"{root}/Assignments.csv" in names
    assert f"{root}/Assignment files/2031-09-10 Problem set 1/board.png" in names
    assert f"{root}/Lectures/2031-09-03 Lecture 1/Transcript.txt" in names
    assert f"{root}/Lectures/2031-09-03 Lecture 1/Audio.m4a" in names
    assert "[ ] Part A" in z.read(f"{root}/Assignments.csv").decode()
    no_audio = zipfile.ZipFile(io.BytesIO(client.get("/api/semester/export.zip", params={"term": "Fall 2031", "audio": "false"}).content))
    assert not any(n.endswith(".m4a") for n in no_audio.namelist())

    gone = client.delete("/api/semester/photos", params={"term": "Fall 2031"}).json()
    assert gone["deleted"] == 1
    left = client.get(f"/api/assignments/{a['id']}/files").json()
    assert [f["filename"] for f in left] == ["notes.pdf"]
    assert client.get("/api/semester/export.zip", params={"term": "Nope"}).status_code == 404
