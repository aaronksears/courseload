from app.routers.search import fts_query
from helpers import make_recording, transcribe, upload_part


def _lecture(client, text, title="Cells"):
    rec = make_recording(client, title=title)
    part = upload_part(client, rec["id"], duration=100)
    transcribe(client, part["id"], [{"start": 10, "end": 12, "speaker": "SPEAKER_00", "text": text}], duration=100)
    return rec


def test_fts_query_is_safe():
    assert fts_query('"cell -wall *') == '"cell" "wall"*'
    assert fts_query("  ") == ""
    assert fts_query("don't") == '"don\'t"*'


def test_finds_lecture_and_assignment(client, new_class):
    c = new_class(client)
    r = client.post(f"/api/assignments/class/{c['id']}", json={"title": "Mitosis worksheet", "due_date": "2027-01-10"})
    assert r.status_code == 200, r.text
    rec = _lecture(client, "Mitosis has four phases")
    body = client.get("/api/search?q=mitosis").json()
    assert body["assignments"][0]["title"] == "Mitosis worksheet"
    hit = body["lectures"][0]
    assert hit["recording_id"] == rec["id"] and hit["start"] == 10 and hit["speaker"] == "Speaker 1"
    assert "[Mitosis]" in hit["snippet"]


def test_weird_input_never_errors(client):
    for q in ['"cell -wall *', "*", "AND OR NOT", "(", "c++", "100%"]:
        r = client.get("/api/search", params={"q": q})
        assert r.status_code == 200, q


def test_prefix_matches(client):
    _lecture(client, "The mitochondrion is the powerhouse")
    assert client.get("/api/search?q=mitoch").json()["lectures"]


def test_other_users_results_hidden(client, other_client):
    _lecture(client, "secretword appears here")
    assert other_client.get("/api/search?q=secretword").json()["lectures"] == []


def test_times_follow_combined_timeline(client):
    rec = make_recording(client)
    p1 = upload_part(client, rec["id"], duration=60)
    p2 = upload_part(client, rec["id"], duration=60)
    transcribe(client, p1["id"], [{"start": 1, "end": 2, "text": "first"}], duration=60)
    transcribe(client, p2["id"], [{"start": 5, "end": 6, "text": "zygote second"}], duration=60)
    assert client.get("/api/search?q=zygote").json()["lectures"][0]["start"] == 65


def test_finds_topics_by_name(client, other_client, new_class):
    from app import models
    from app.database import SessionLocal
    klass = new_class(client)
    db = SessionLocal()
    owner = db.get(models.ClassModel, klass["id"]).owner_id
    db.add(models.Topic(owner_id=owner, class_id=klass["id"], name="Leaving groups", key="leaving group"))
    db.commit()
    db.close()
    hit = client.get("/api/search", params={"q": "group leav"}).json()["topics"]
    assert [(t["name"], t["class_id"], t["lectures"]) for t in hit] == [("Leaving groups", klass["id"], 0)]
    assert other_client.get("/api/search?q=leaving").json()["topics"] == []
