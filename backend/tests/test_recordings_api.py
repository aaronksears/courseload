import os

from app.recording_files import RECORDINGS_DIR
from helpers import make_recording, upload_part


def test_create_and_get(client, new_class):
    c = new_class(client)
    rec = make_recording(client, c["id"])
    got = client.get(f"/api/recordings/{rec['id']}").json()
    assert got["title"] == "Cell structure"
    assert got["class_id"] == c["id"]
    assert got["parts"] == [] and got["speaker_names"] == {} and got["marks"] == []


def test_list_by_class_and_term(client, new_class):
    bio = new_class(client, term="Winter 2027")
    old = new_class(client, name="Old", term="Fall 2026")
    make_recording(client, bio["id"], title="A")
    make_recording(client, old["id"], title="B")
    make_recording(client, None, title="Review session", kind="review")
    assert [r["title"] for r in client.get(f"/api/recordings?class_id={bio['id']}").json()] == ["A"]
    assert [r["title"] for r in client.get("/api/recordings?term=Fall 2026").json()] == ["B"]
    assert [r["title"] for r in client.get("/api/recordings?term=none").json()] == ["Review session"]


def test_other_users_cannot_see_it(client, other_client):
    rec = make_recording(client)
    assert other_client.get(f"/api/recordings/{rec['id']}").status_code == 404
    assert other_client.delete(f"/api/recordings/{rec['id']}").status_code == 404
    assert other_client.get("/api/recordings").json() == []


def test_cannot_attach_someone_elses_class(client, other_client, new_class):
    theirs = new_class(other_client)
    r = client.post("/api/recordings", json={"class_id": theirs["id"], "title": "x", "date": "2027-01-06"})
    assert r.status_code == 404


def test_patch_speaker_names_and_marks(client):
    rec = make_recording(client)
    r = client.patch(f"/api/recordings/{rec['id']}",
                     json={"speaker_names": {"SPEAKER_00": " Professor ", "SPEAKER_01": ""}, "marks": [30, 5, 30]})
    body = r.json()
    assert body["speaker_names"] == {"SPEAKER_00": "Professor"}
    assert body["marks"] == [5, 30]


def test_patch_class_to_none(client, new_class):
    rec = make_recording(client, new_class(client)["id"])
    assert client.patch(f"/api/recordings/{rec['id']}", json={"class_id": None}).json()["class_id"] is None


def test_delete_removes_audio(client):
    rec = make_recording(client)
    part = upload_part(client, rec["id"])
    path = os.path.join(RECORDINGS_DIR, client.get("/api/auth/me").json()["id"], f"{part['id']}.m4a")
    assert os.path.exists(path)
    assert client.delete(f"/api/recordings/{rec['id']}").status_code == 200
    assert not os.path.exists(path)


def test_deleting_class_keeps_recordings(client, new_class):
    c = new_class(client)
    rec = make_recording(client, c["id"])
    assert client.delete(f"/api/classes/{c['id']}").status_code == 200
    assert client.get(f"/api/recordings/{rec['id']}").json()["class_id"] is None


def test_old_style_titles_are_tidied(client, new_class):
    from app.main import _tidy_recording_titles
    klass = new_class(client, name="Intro to GSCM International")
    a = client.post("/api/recordings", json={"class_id": klass["id"], "title": "Intro to GSCM International lecture 15", "date": "2026-12-11"}).json()
    b = client.post("/api/recordings", json={"class_id": klass["id"], "title": "Intro to GSCM International review", "date": "2026-12-12"}).json()
    c = client.post("/api/recordings", json={"class_id": klass["id"], "title": "Supply chain risks", "date": "2026-12-13"}).json()
    _tidy_recording_titles()
    titles = [client.get(f"/api/recordings/{x['id']}").json()["title"] for x in (a, b, c)]
    assert titles == ["Lecture 15", "Review session", "Supply chain risks"]
