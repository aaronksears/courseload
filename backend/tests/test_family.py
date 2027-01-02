"""Account requests, and sharing the owner's Claude key and Mac with family."""
import json
import re
import uuid
from types import SimpleNamespace as NS

import pytest
from fastapi.testclient import TestClient

from app import models, push, summaries
from app.database import SessionLocal
from app.main import app
from helpers import make_recording, transcribe, upload_part

KEY, HER_KEY = "sk-ant-aarons-key-1234", "sk-ant-emmas-key-9876"
LINES = [{"start": 1, "end": 4, "speaker": "SPEAKER_00", "text": "Mitosis has four phases."}]


class FakeClaude:
    """Remembers which key each request used. Like Anthropic, a batch belongs to one key."""

    def __init__(self):
        self.sent, self.batches, self.done = [], {}, False

    def client(self, key):
        def answer(params):
            text = "# Summary\nFour phases."
            if "output_config" in params or "topics" in json.dumps(params).lower()[:400]:
                text = json.dumps({"topics": []})
            return NS(content=[NS(type="text", text=text)], stop_reason="end_turn",
                      usage=NS(input_tokens=1_000_000, output_tokens=0))

        def create_batch(requests):
            bid = f"b{len(self.batches)}-{uuid.uuid4().hex[:6]}"
            self.batches[bid] = (key, requests)
            self.sent += [key] * len(requests)
            return NS(id=bid)

        def retrieve(bid):
            assert self.batches[bid][0] == key, "fetched with a different key than it was sent with"
            return NS(processing_status="ended" if self.done else "in_progress")

        def results(bid):
            return [NS(custom_id=r["custom_id"], result=NS(type="succeeded", message=answer(r["params"])))
                    for r in self.batches[bid][1]]

        def create(**params):
            self.sent.append(key)
            return answer(params)

        return NS(messages=NS(create=create, batches=NS(create=create_batch, retrieve=retrieve, results=results)))


@pytest.fixture
def fake(monkeypatch):
    f = FakeClaude()
    monkeypatch.setattr(summaries, "_client", f.client)
    yield f
    # Other tests count the requests still running, so don't leave any behind.
    db = SessionLocal()
    db.query(models.SummaryJob).filter(models.SummaryJob.status == "queued").delete()
    db.commit()
    db.close()


@pytest.fixture
def aaron(client, monkeypatch):
    """The app's owner, on a server where new accounts need approval."""
    monkeypatch.setenv("UPDATE_ADMINS", client.get("/api/auth/me").json()["username"])
    monkeypatch.delenv("ALLOW_REGISTRATION")
    db = SessionLocal()
    db.query(models.AccountRequest).delete()
    db.commit()
    db.close()
    client.put("/api/claude/settings", json={"api_key": KEY, "auto_topics": False})
    return client


def ask(name="emma", password="secret123", username=None):
    who = {"username": username or f"{name}-{uuid.uuid4().hex[:6]}", "name": name.title(), "password": password}
    r = TestClient(app).post("/api/auth/request", json=who)
    return who, r


def join(owner, family=True, name="emma"):
    who, r = ask(name)
    assert r.status_code == 200, r.text
    req = next(q for q in owner.get("/api/auth/requests").json() if q["username"] == who["username"])
    assert owner.post(f"/api/auth/requests/{req['id']}/approve", json={"family": family}).status_code == 200
    c = TestClient(app)
    assert c.post("/api/auth/login", json=who).status_code == 200
    c.put("/api/claude/settings", json={"auto_topics": False})
    c.who = who
    return c


@pytest.fixture
def emma(aaron):
    return join(aaron)


def ids(client):
    return [q["id"] for q in client.get("/api/engine/queue").json()]


def recording(client, title="Cell structure"):
    rec = make_recording(client, title=title)
    return rec, upload_part(client, rec["id"], pieces=(b"her ", b"audio"))


# ---------- asking for an account ----------

def test_request_waits_for_approval(aaron):
    who, r = ask()
    assert r.status_code == 200 and "set-cookie" not in r.headers
    c = TestClient(app)
    for path in ("login", "token"):
        r = c.post(f"/api/auth/{path}", json=who)
        assert r.status_code == 403 and "waiting for approval" in r.json()["detail"]
        # The wrong password doesn't reveal that there's a request.
        assert c.post(f"/api/auth/{path}", json={**who, "password": "wrong-password"}).status_code == 401
    assert c.get("/api/auth/me").status_code == 401
    assert aaron.get("/api/auth/me").json()["account_requests"] == 1
    [req] = aaron.get("/api/auth/requests").json()
    assert req["name"] == "Emma" and not req["taken"] and "password" not in str(req)
    assert aaron.post(f"/api/auth/requests/{req['id']}/approve", json={}).json() == []
    assert c.post("/api/auth/token", json=who).status_code == 200
    r = c.post("/api/auth/login", json=who)
    assert r.status_code == 200 and r.json()["is_admin"] is False and r.json()["account_requests"] == 0
    assert c.get("/api/family").json()["membership"] is None  # approving alone doesn't share anything


def test_declined_request_cant_sign_in(aaron):
    who, _ = ask()
    [req] = aaron.get("/api/auth/requests").json()
    assert aaron.delete(f"/api/auth/requests/{req['id']}").json() == []
    assert TestClient(app).post("/api/auth/login", json=who).status_code == 401
    assert aaron.post(f"/api/auth/requests/{req['id']}/approve", json={}).status_code == 404


def test_only_the_owner_handles_requests(aaron, emma):
    ask("mallory")
    [req] = aaron.get("/api/auth/requests").json()
    assert emma.get("/api/auth/requests").status_code == 403
    assert emma.post(f"/api/auth/requests/{req['id']}/approve", json={}).status_code == 403
    assert emma.delete(f"/api/auth/requests/{req['id']}").status_code == 403
    assert TestClient(app).get("/api/auth/requests").status_code == 401


def test_taken_username_looks_the_same_but_cant_be_approved(aaron):
    mine = aaron.get("/api/auth/me").json()["username"]
    _, normal = ask()
    who, r = ask(username=mine)
    assert (r.status_code, r.json()) == (normal.status_code, normal.json())
    req = next(q for q in aaron.get("/api/auth/requests").json() if q["username"] == mine)
    assert req["taken"]
    assert aaron.post(f"/api/auth/requests/{req['id']}/approve", json={}).status_code == 409
    assert TestClient(app).post("/api/auth/login", json={**who, "password": "secret123"}).status_code == 200  # still Aaron's


def test_a_second_request_cant_replace_the_first(aaron):
    who, _ = ask()
    ask(username=who["username"], password="attacker-pw")
    reqs = aaron.get("/api/auth/requests").json()
    assert len(reqs) == 2 and all(q["repeated"] for q in reqs)
    aaron.post(f"/api/auth/requests/{reqs[0]['id']}/approve", json={})
    c = TestClient(app)
    assert c.post("/api/auth/login", json=who).status_code == 200
    assert c.post("/api/auth/login", json={**who, "password": "attacker-pw"}).status_code != 200


def test_requests_are_checked_and_capped(aaron):
    assert ask(password="short")[1].status_code == 400
    assert ask(username="x" * 41)[1].status_code == 400
    for _ in range(10):
        assert ask()[1].status_code == 200
    assert ask()[1].status_code == 429
    assert len(aaron.get("/api/auth/requests").json()) == 10


def test_owner_is_notified(aaron, emma, monkeypatch):
    sent = []
    monkeypatch.setattr(push, "send_to_user", lambda db, user, payload, ttl=0: sent.append((user.username, payload)))
    ask("grace")
    [(to, payload)] = sent
    assert to == aaron.get("/api/auth/me").json()["username"]
    assert "Grace" in payload["body"] and payload["path"] == "/settings#people"


# ---------- the whole journey: her recording, his Mac, his key ----------

def test_her_recording_goes_through_his_mac_and_key(aaron, emma, fake):
    rec, part = recording(emma)
    # Aaron's Mac app is signed in as Aaron only. These are the calls Engine.swift makes.
    [item] = aaron.get("/api/engine/queue").json()
    assert item["id"] == part["id"] and item["status"] == "waiting" and item["owner_name"] == "Emma"
    url = f"/api/parts/{part['id']}"
    assert aaron.post(f"{url}/claim").status_code == 200
    assert aaron.get(f"{url}/audio").content == b"her audio"
    assert aaron.post(f"{url}/progress", json={"progress": 40}).status_code == 200
    assert emma.get(f"/api/recordings/{rec['id']}").json()["progress"] == 40
    assert aaron.post(f"{url}/transcript", json={"lines": LINES, "processing_sec": 3}).status_code == 200
    assert ids(aaron) == []
    # The transcript is hers, and only hers.
    full = emma.get(f"/api/recordings/{rec['id']}").json()
    assert full["status"] == "transcribed" and full["parts"][0]["lines"][0]["text"] == LINES[0]["text"]
    assert emma.get("/api/search?q=mitosis").json()["lectures"]
    assert not aaron.get("/api/search?q=mitosis").json()["lectures"]
    assert aaron.get(f"/api/recordings/{rec['id']}").status_code == 404
    assert aaron.get("/api/recordings").json() == []
    assert emma.get("/api/auth/me").json()["mac_owner"] == "Alice" and aaron.get("/api/auth/me").json()["mac_owner"] == ""
    # Her summary goes out with his key.
    assert emma.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "batch"}).status_code == 200
    assert fake.sent == [KEY]
    fake.done = True
    db = SessionLocal()
    summaries.check_all(db)  # the once-a-minute background check
    db.close()
    out = emma.get(f"/api/recordings/{rec['id']}").json()
    assert out["summary_status"] == "done" and "Four phases" in out["summary_md"]
    assert aaron.get(f"/api/recordings/{rec['id']}").status_code == 404


def test_every_kind_of_request_uses_his_key(aaron, emma, fake, monkeypatch, new_class):
    keys = []
    monkeypatch.setattr(summaries, "_spawn", lambda job_id, key, params: keys.append(key))
    klass = new_class(emma)
    rec = make_recording(emma, class_id=klass["id"])
    part = upload_part(emma, rec["id"])
    transcribe(aaron, part["id"], LINES)
    assert emma.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "standard", "with_topics": True}).status_code == 200
    assert keys == [KEY, KEY]  # the summary and its topics
    r = emma.post(f"/api/recordings/{rec['id']}/explain", json={"passage": "four phases"})
    assert r.status_code == 200, r.text
    a = emma.post(f"/api/assignments/class/{klass['id']}",
                  json={"title": "Exam 1", "due_date": "2027-02-01", "type": "exam"}).json()
    db = SessionLocal()
    me = emma.get("/api/auth/me").json()["id"]
    topic = models.Topic(owner_id=me, class_id=klass["id"], name="Mitosis", key="mitosis")
    db.add(topic)
    db.flush()
    db.add(models.RecordingTopic(recording_id=rec["id"], topic_id=topic.id))
    db.commit()
    db.close()
    r = emma.post(f"/api/assignments/{a['id']}/lectures/match", json={})
    assert r.status_code == 200, r.text
    assert fake.sent == [KEY, KEY]  # the explanation and the match
    g = emma.get(f"/api/exams/{a['id']}/guide")
    assert g.status_code == 200, g.text
    emma.patch(f"/api/study-guides/{g.json()['id']}", json={"recording_ids": [rec["id"]], "source": "transcripts"})
    r = emma.post(f"/api/study-guides/{g.json()['id']}/build", json={"mode": "standard"})
    assert r.status_code == 200, r.text
    assert keys == [KEY] * 3
    db = SessionLocal()
    me = emma.get("/api/auth/me").json()["id"]
    him = aaron.get("/api/auth/me").json()["id"]
    assert {j.billed_to for j in db.query(models.SummaryJob).filter(models.SummaryJob.owner_id == me)} == {him}
    db.close()


def test_no_request_path_reads_a_users_key_directly():
    """A new kind of request must go through family.py, or it won't work for family members."""
    import pathlib
    root = pathlib.Path(models.__file__).parent
    users = {p.relative_to(root).as_posix() for p in root.rglob("*.py") if re.search(r"\.anthropic_api_key\b", p.read_text(encoding="utf-8"))}
    assert users == {"family.py", "routers/claude.py"}


# ---------- the key and credit ----------

def test_she_never_sees_the_key(aaron, emma):
    s = emma.get("/api/claude/settings").json()
    assert s["has_key"] and s["shared_key_from"] == "Alice" and s["key_hint"] == ""
    aaron.put("/api/claude/settings", json={"api_key": ""})
    s = emma.get("/api/claude/settings").json()
    assert not s["has_key"] and s["family_owner"] == "Alice" and not s["family_has_key"]
    aaron.put("/api/claude/settings", json={"api_key": KEY})
    for path in ("/api/claude/settings", "/api/claude/usage", "/api/family", "/api/auth/me"):
        text = emma.get(path).text
        assert KEY not in text and "1234" not in text
    # Removing "the key" on her side touches only her own.
    emma.put("/api/claude/settings", json={"api_key": ""})
    assert aaron.get("/api/claude/settings").json()["key_hint"] == "…1234"


def test_her_own_key_wins(aaron, emma, fake):
    rec, part = recording(emma)
    transcribe(aaron, part["id"], LINES)
    emma.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "batch"})
    s = emma.put("/api/claude/settings", json={"api_key": HER_KEY}).json()
    assert s["shared_key_from"] == "" and s["key_hint"] == "…9876"
    assert s["family_owner"] == "Alice" and s["family_has_key"]  # so the page can say whose key hers replaces
    # The one already sent is still collected with the key it was sent with.
    fake.done = True
    assert emma.post(f"/api/recordings/{rec['id']}/summary/check").json()["summary_status"] == "done"
    emma.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "batch"})
    assert fake.sent == [KEY, HER_KEY]


def test_her_spending_comes_off_his_credit(aaron, emma, fake):
    aaron.post("/api/claude/topups", json={"amount_usd": 10, "date": "2027-01-01"})
    rec, part = recording(emma, title="Private title")
    transcribe(aaron, part["id"], LINES)
    fake.done = True
    emma.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "batch"})
    emma.post(f"/api/recordings/{rec['id']}/summary/check")
    his, hers = aaron.get("/api/claude/usage").json(), emma.get("/api/claude/usage").json()
    cost = hers["spent_usd"]
    assert cost > 0 and hers["shared_key_from"] == "Alice" and hers["remaining_usd"] is None
    assert his["spent_usd"] == cost and his["remaining_usd"] == pytest.approx(10 - cost)
    assert his["family"] == [{"name": "Emma", "spent_usd": cost, "requests": 1}]
    assert his["jobs"] == [] and "Private title" not in json.dumps(his)
    [m] = aaron.get("/api/family").json()["members"]
    assert m["spent_usd"] == cost


# ---------- privacy ----------

def test_his_mac_gets_only_what_it_is_transcribing(aaron, emma):
    rec, part = recording(emma)
    url = f"/api/parts/{part['id']}"
    assert aaron.get(f"{url}/audio").status_code in (404, 409)  # not before taking it
    transcribe(aaron, part["id"], LINES)
    assert aaron.get(f"{url}/audio").status_code in (404, 409)  # nor after
    assert aaron.post(f"{url}/retry").status_code == 404
    assert aaron.delete(url).status_code == 404
    assert aaron.patch(f"/api/recordings/{rec['id']}", json={"title": "x"}).status_code in (404, 405)
    assert emma.get(f"{url}/audio").status_code == 200


def test_sharing_goes_one_way(aaron, emma):
    _, part = recording(aaron)
    assert ids(emma) == [] and ids(aaron) == [part["id"]]
    assert emma.post(f"/api/parts/{part['id']}/claim").status_code == 404
    assert emma.get(f"/api/parts/{part['id']}/audio").status_code == 404


def test_people_outside_the_family_get_nothing(aaron, emma, fake):
    stranger = join(aaron, family=False, name="sam")
    rec, part = recording(stranger)
    assert ids(aaron) == []
    assert aaron.post(f"/api/parts/{part['id']}/claim").status_code == 404
    transcribe(stranger, part["id"], LINES)
    assert stranger.get("/api/claude/settings").json()["has_key"] is False
    assert stranger.post(f"/api/recordings/{rec['id']}/summarize", json={}).status_code == 400
    assert fake.sent == []
    _, hers = recording(emma)
    assert stranger.post(f"/api/parts/{hers['id']}/claim").status_code == 404


def test_two_macs_cant_take_the_same_part(aaron, emma):
    _, part = recording(emma)
    url = f"/api/parts/{part['id']}"
    assert emma.post(f"{url}/claim").status_code == 200
    assert aaron.post(f"{url}/claim").status_code in (404, 409)
    assert aaron.post(f"{url}/transcript", json={"lines": LINES}).status_code == 404
    assert aaron.post(f"{url}/release").status_code == 404


def test_queue_runs_oldest_first_and_failures_are_hers_to_retry(aaron, emma):
    _, a = recording(aaron)
    _, b = recording(emma)
    _, c = recording(aaron)
    assert ids(aaron) == [a["id"], b["id"], c["id"]]
    aaron.post(f"/api/parts/{b['id']}/claim")
    assert aaron.post(f"/api/parts/{b['id']}/fail", json={"error": "Model crashed"}).status_code == 200
    assert emma.post(f"/api/parts/{b['id']}/retry").json()["status"] == "waiting"
    aaron.post(f"/api/parts/{b['id']}/claim")
    assert aaron.post(f"/api/parts/{b['id']}/release").json()["status"] == "waiting"


# ---------- inviting and leaving ----------

def test_invitation_must_be_accepted(aaron, fake):
    emma = join(aaron, family=False)
    out = aaron.post("/api/family/invite", json={"username": "@" + emma.who["username"].upper()}).json()
    assert out["members"][0]["status"] == "invited"
    _, part = recording(emma)
    assert ids(aaron) == [] and emma.get("/api/claude/settings").json()["has_key"] is False
    assert emma.get("/api/family").json()["membership"]["owner_name"] == "Alice"
    assert emma.post("/api/family/accept").json()["membership"]["status"] == "joined"
    assert ids(aaron) == [part["id"]] and emma.get("/api/claude/settings").json()["has_key"] is True


def test_who_can_invite(aaron, emma):
    assert emma.post("/api/family/invite", json={"username": "anyone"}).status_code == 403
    assert emma.get("/api/family").json()["can_invite"] is False
    me = aaron.get("/api/auth/me").json()["username"]
    for name, status in ((me, 400), ("nobody-here", 404), (emma.who["username"], 409)):
        assert aaron.post("/api/family/invite", json={"username": name}).status_code == status
    row = aaron.get("/api/family").json()["members"][0]["id"]
    stranger = join(aaron, family=False, name="sam")
    assert stranger.delete(f"/api/family/members/{row}").status_code == 404
    assert stranger.post("/api/family/accept").status_code == 404


@pytest.mark.parametrize("who", ["aaron", "emma"])
def test_leaving_stops_sharing_but_finishes_what_was_sent(aaron, emma, fake, who):
    rec, part = recording(emma)
    transcribe(aaron, part["id"], LINES)
    emma.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "batch"})
    _, second = recording(emma)
    aaron.post(f"/api/parts/{second['id']}/claim")
    row = aaron.get("/api/family").json()["members"][0]["id"]
    assert {"aaron": aaron, "emma": emma}[who].delete(f"/api/family/members/{row}").status_code == 200
    # His Mac loses the one it was working on, and it goes back in her line.
    assert aaron.get(f"/api/parts/{second['id']}/audio").status_code == 404
    assert aaron.post(f"/api/parts/{second['id']}/transcript", json={"lines": LINES}).status_code == 404
    assert ids(aaron) == [] and emma.get("/api/engine/queue").json()[0]["status"] == "waiting"
    # No more key, but the summary already on its way arrives.
    assert emma.get("/api/claude/settings").json()["has_key"] is False
    assert emma.post(f"/api/recordings/{rec['id']}/explain", json={"passage": "four phases"}).status_code == 400
    fake.done = True
    assert emma.post(f"/api/recordings/{rec['id']}/summary/check").json()["summary_status"] == "done"
