import os

from fastapi.testclient import TestClient

from app.main import app
from tests.helpers import make_recording, upload_part

JPEG = b"\xff\xd8\xff\xe0fakejpeg"


def _part_started(client, rec_id, started_at, duration):
    r = client.post(f"/api/recordings/{rec_id}/parts",
                    json={"source": "iphone", "original_name": "recording.aac", "content_type": "audio/aac",
                          "started_at": started_at})
    assert r.status_code == 200, r.text
    pid = r.json()["id"]
    assert r.json()["source"] == "iphone"
    assert client.put(f"/api/parts/{pid}/chunks/0", content=b"abc").status_code == 200
    assert client.post(f"/api/parts/{pid}/finish", json={"duration_sec": duration}).status_code == 200


def test_photo_lands_on_the_timeline_by_capture_time(client):
    rec = make_recording(client)
    _part_started(client, rec["id"], "2027-01-06T17:00:00Z", 600)   # 0:00-10:00
    _part_started(client, rec["id"], "2027-01-06T17:15:00Z", 600)   # 10:00-20:00 after a restart
    def post(taken):
        r = client.post(f"/api/recordings/{rec['id']}/photos", params={"taken_at": taken},
                        content=JPEG, headers={"Content-Type": "image/jpeg"})
        assert r.status_code == 200, r.text
        return r.json()["at_sec"]
    assert post("2027-01-06T17:02:30Z") == 150
    assert post("2027-01-06T10:17:00-07:00") == 720  # same instant in Mountain time, second part
    assert post("2027-01-06T17:12:00Z") == 600        # in the gap: end of part one
    assert post("2027-01-06T16:00:00Z") == 0          # before class
    assert post("2027-01-06T19:00:00Z") == 1200       # after class
    got = client.get(f"/api/recordings/{rec['id']}").json()
    assert [p["at_sec"] for p in got["photos"]] == [0, 150, 600, 720, 1200]


def test_resend_with_same_source_id_is_not_duplicated(client):
    rec = make_recording(client)
    for _ in range(2):
        r = client.post(f"/api/recordings/{rec['id']}/photos", params={"at_sec": 5, "source_id": "ABC/L0/001"},
                        content=JPEG, headers={"Content-Type": "image/jpeg"})
        assert r.status_code == 200
    assert len(client.get(f"/api/recordings/{rec['id']}/photos").json()) == 1


def test_image_download_delete_and_privacy(client, other_client, data_dir):
    rec = make_recording(client)
    p = client.post(f"/api/recordings/{rec['id']}/photos", params={"at_sec": 65}, content=JPEG,
                    headers={"Content-Type": "image/jpeg"}).json()
    r = client.get(p["url"])
    assert r.status_code == 200 and r.content == JPEG
    assert other_client.get(p["url"]).status_code == 404
    assert other_client.post(f"/api/recordings/{rec['id']}/photos", content=JPEG,
                             headers={"Content-Type": "image/jpeg"}).status_code == 404
    assert client.patch(f"/api/photos/{p['id']}", json={"caption": "Krebs cycle"}).json()["caption"] == "Krebs cycle"
    path = os.path.join(data_dir, "recordings", client.get("/api/auth/me").json()["id"], "photos", rec["id"], f"{p['id']}.jpg")
    assert os.path.exists(path)
    assert client.delete(f"/api/photos/{p['id']}").status_code == 200
    assert not os.path.exists(path)


def test_deleting_recording_removes_photo_files(client, data_dir):
    rec = make_recording(client)
    client.post(f"/api/recordings/{rec['id']}/photos", content=JPEG, headers={"Content-Type": "image/jpeg"})
    folder = os.path.join(data_dir, "recordings", client.get("/api/auth/me").json()["id"], "photos", rec["id"])
    assert os.listdir(folder)
    client.delete(f"/api/recordings/{rec['id']}")
    assert not os.path.exists(folder)


def test_rejects_non_images_and_counts_storage(client):
    rec = make_recording(client)
    r = client.post(f"/api/recordings/{rec['id']}/photos", content=b"MZ", headers={"Content-Type": "application/x-msdownload"})
    assert r.status_code == 400
    client.post(f"/api/recordings/{rec['id']}/photos", content=JPEG, headers={"Content-Type": "image/jpeg"})
    rows = client.get("/api/recordings/storage").json()
    row = next(x for x in rows if x["term"] == "No class")
    assert row["photos"] == 1 and row["photo_bytes"] == len(JPEG)


def test_app_token_signs_in_with_bearer(client):
    c = TestClient(app)
    import uuid
    name = f"carol-{uuid.uuid4().hex[:6]}"
    c.post("/api/auth/register", json={"username": name, "name": "Carol", "password": "secret123"})
    bare = TestClient(app)
    assert bare.post("/api/auth/token", json={"username": name, "password": "nope"}).status_code == 401
    tok = bare.post("/api/auth/token", json={"username": name, "password": "secret123"}).json()["token"]
    assert bare.get("/api/classes").status_code == 401
    assert bare.get("/api/classes", headers={"Authorization": f"Bearer {tok}"}).status_code == 200
