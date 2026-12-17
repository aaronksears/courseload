"""Lecture summaries through a stand-in for the Anthropic client."""
from types import SimpleNamespace as NS

import pytest

from app import summaries
from app.database import SessionLocal
from helpers import make_recording, transcribe, upload_part

KEY = "sk-ant-test-key-1234"


class FakeBatches:
    def __init__(self):
        self.created = []
        self.status = "in_progress"
        self.result = None

    def create(self, requests):
        self.created.append(requests)
        return NS(id=f"msgbatch_{len(self.created)}", processing_status="in_progress")

    def retrieve(self, batch_id):
        return NS(id=batch_id, processing_status=self.status)

    def results(self, batch_id):
        req = self.created[-1][0]
        return [NS(custom_id=req["custom_id"], result=self.result)]


@pytest.fixture
def fake(monkeypatch):
    batches = FakeBatches()
    client = NS(messages=NS(batches=batches))
    monkeypatch.setattr(summaries, "_client", lambda key: client)
    return batches


def succeeded(text, tokens_in=20000, tokens_out=3000, stop="end_turn"):
    msg = NS(content=[NS(type="thinking", thinking=""), NS(type="text", text=text)], stop_reason=stop,
             usage=NS(input_tokens=tokens_in, output_tokens=tokens_out))
    return NS(type="succeeded", message=msg)


def transcribed_recording(client, class_id=None):
    rec = make_recording(client, class_id=class_id)
    part = upload_part(client, rec["id"])
    transcribe(client, part["id"], [
        {"start": 1, "end": 4, "speaker": "SPEAKER_00", "text": "Mitosis has four phases."},
        {"start": 65, "end": 70, "speaker": "SPEAKER_01", "text": "Is this on the exam?"},
    ])
    return rec


def set_key(client, key=KEY):
    # Topic tagging (on by default) has its own tests in test_topics.py.
    r = client.put("/api/claude/settings", json={"api_key": key, "auto_topics": False})
    assert r.status_code == 200, r.text
    return r.json()


def test_settings_hide_the_key(client):
    out = set_key(client)
    assert out["has_key"] and out["key_hint"] == "…1234" and KEY not in str(out)
    assert client.put("/api/claude/settings", json={"api_key": "nope"}).status_code == 400
    assert client.get("/api/claude/settings").json()["default_instructions"] == summaries.DEFAULT_INSTRUCTIONS


def test_summarize_needs_key_and_transcript(client, fake):
    rec = transcribed_recording(client)
    r = client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    assert r.status_code == 400 and "API key" in r.json()["detail"]
    set_key(client)
    empty = make_recording(client, title="Empty")
    r = client.post(f"/api/recordings/{empty['id']}/summarize", json={})
    assert r.status_code == 400 and "transcript" in r.json()["detail"]


def test_summary_round_trip_and_usage(client, fake):
    set_key(client)
    rec = transcribed_recording(client)
    client.patch(f"/api/recordings/{rec['id']}", json={"marks": [70], "speaker_names": {"SPEAKER_00": "Dr. Lee"}})
    out = client.post(f"/api/recordings/{rec['id']}/summarize", json={}).json()
    assert out["summary_status"] == "queued"
    params = fake.created[0][0]["params"]
    assert params["model"] == "claude-sonnet-5-5"
    prompt = params["messages"][0]["content"]
    assert "[0:01] Dr. Lee: Mitosis has four phases." in prompt
    assert "[1:05] Speaker 2: Is this on the exam?" in prompt
    assert "[0:40]-[1:10]" in prompt  # the mark covers the 30 seconds before it
    assert summaries.DEFAULT_INSTRUCTIONS in prompt
    # A second press while one is running is refused.
    assert client.post(f"/api/recordings/{rec['id']}/summarize", json={}).status_code == 400

    db = SessionLocal()
    assert summaries.check_all(db) == 1  # still running
    fake.status = "ended"
    fake.result = succeeded("## Key points\n- Four phases [0:01]")
    assert summaries.check_all(db) == 0
    db.close()

    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert full["summary_status"] == "done" and full["summary_md"].startswith("## Key points")
    usage = client.get("/api/claude/usage").json()
    job = usage["jobs"][0]
    # Batch prices: $1 per million in, $5 per million out.
    assert job["input_tokens"] == 20000 and job["output_tokens"] == 3000
    assert job["cost_usd"] == pytest.approx(0.02 + 0.015)
    assert usage["remaining_usd"] is None and usage["low"] is False


def test_custom_and_class_instructions(client, fake, new_class):
    set_key(client)
    klass = new_class(client, name="Organic Chemistry")
    client.put(f"/api/classes/{klass['id']}", json={**klass, "summary_instructions": "List every reaction."})
    rec = transcribed_recording(client, class_id=klass["id"])
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    assert "List every reaction." in fake.created[-1][0]["params"]["messages"][0]["content"]
    assert "Class: Organic Chemistry" in fake.created[-1][0]["params"]["messages"][0]["content"]

    fake.status, fake.result = "ended", succeeded("First")
    db = SessionLocal()
    summaries.check_all(db)
    out = client.post(f"/api/recordings/{rec['id']}/summarize", json={"instructions": "Only the exam hints."}).json()
    assert out["summary_instructions"] == "Only the exam hints."
    assert "Only the exam hints." in fake.created[-1][0]["params"]["messages"][0]["content"]
    # A failed re-summary keeps the summary that was there.
    fake.result = NS(type="expired")
    summaries.check_all(db)
    db.close()
    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert full["summary_md"] == "First" and full["summary_status"] == "done"
    jobs = client.get(f"/api/recordings/{rec['id']}/summary/jobs").json()
    assert jobs[0]["status"] == "failed" and "expired" in jobs[0]["error"]


def test_refusal_is_reported(client, fake):
    set_key(client)
    rec = transcribed_recording(client)
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    fake.status, fake.result = "ended", succeeded("", stop="refusal")
    client.post(f"/api/recordings/{rec['id']}/summary/check")
    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert full["summary_status"] == "failed"


def test_credit_estimate_and_warning(client, fake):
    set_key(client)
    client.put("/api/claude/settings", json={"credit_warn_below": 4.99})
    client.post("/api/claude/topups", json={"amount_usd": 5, "date": "2027-01-02", "note": "First top-up"})
    rec = transcribed_recording(client)
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    fake.status, fake.result = "ended", succeeded("Done", tokens_in=100000, tokens_out=10000)
    db = SessionLocal()
    summaries.check_all(db)
    db.close()
    usage = client.get("/api/claude/usage").json()
    assert usage["added_usd"] == 5 and usage["spent_usd"] == pytest.approx(0.15)
    assert usage["remaining_usd"] == pytest.approx(4.85) and usage["low"] is True
    assert usage["by_month"][0]["summaries"] == 1
    tid = usage["topups"][0]["id"]
    assert client.delete(f"/api/claude/topups/{tid}").status_code == 200
    assert client.get("/api/claude/usage").json()["remaining_usd"] is None


def test_deleting_recording_keeps_usage(client, fake):
    set_key(client)
    rec = transcribed_recording(client)
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    assert client.delete(f"/api/recordings/{rec['id']}").status_code == 200
    jobs = client.get("/api/claude/usage").json()["jobs"]
    assert jobs[0]["recording_id"] is None and jobs[0]["recording_title"] == "Cell structure"


def test_usage_is_private(client, other_client, fake):
    set_key(client)
    client.post("/api/claude/topups", json={"amount_usd": 10, "date": "2027-01-02"})
    assert other_client.get("/api/claude/usage").json()["topups"] == []
    rec = transcribed_recording(client)
    assert other_client.post(f"/api/recordings/{rec['id']}/summarize", json={}).status_code == 404


def test_hand_edits_are_kept_until_resummarized(client, fake):
    set_key(client)
    rec = transcribed_recording(client)
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    # Can't edit while Claude is still writing.
    assert client.patch(f"/api/recordings/{rec['id']}", json={"summary_md": "mine"}).status_code == 409
    db = SessionLocal()
    fake.status = "ended"
    fake.result = succeeded("## Key points\n- Four phases")
    summaries.check_all(db)
    out = client.patch(f"/api/recordings/{rec['id']}", json={"summary_md": "## Key points\n- **Four** phases\n"}).json()
    assert out["summary_md"] == "## Key points\n- **Four** phases" and out["summary_edited"] is True
    # A new Claude summary replaces the edit and clears the flag.
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    fake.result = succeeded("## New")
    summaries.check_all(db)
    db.close()
    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert full["summary_md"] == "## New" and full["summary_edited"] is False
    # Clearing it by hand leaves no summary.
    out = client.patch(f"/api/recordings/{rec['id']}", json={"summary_md": "  "}).json()
    assert out["summary_status"] == "none" and out["summary_edited"] is False


class FakeStream:
    def __init__(self, owner):
        self.owner = owner

    def __enter__(self):
        return self

    def __exit__(self, *a):
        return False

    def get_final_message(self):
        return self.owner.message


def test_pick_model_and_standard_mode(client, fake, monkeypatch):
    set_key(client)
    rec = transcribed_recording(client)
    est = client.get(f"/api/recordings/{rec['id']}/summary/estimate").json()
    assert est["model"] == "claude-sonnet-5-5" and est["mode"] == "batch"
    prices = {(o["model"], o["mode"]): o["cost_usd"] for o in est["options"]}
    assert prices[("claude-sonnet-5-5", "standard")] == pytest.approx(2 * prices[("claude-sonnet-5-5", "batch")])
    assert prices[("claude-haiku-5-5", "batch")] < prices[("claude-sonnet-5-5", "batch")] < prices[("claude-opus-5-5", "batch")]

    sent = {}

    def stream(**params):
        sent.update(params)
        return FakeStream(stream)
    stream.message = succeeded("## Quick", tokens_in=10000, tokens_out=2000).message
    fake_client = NS(messages=NS(batches=fake, stream=stream))
    monkeypatch.setattr(summaries, "_client", lambda key: fake_client)
    monkeypatch.setattr(summaries, "_spawn", summaries.run_standard)  # run inline

    out = client.post(f"/api/recordings/{rec['id']}/summarize",
                      json={"model": "claude-opus-5-5", "mode": "standard"}).json()
    assert sent["model"] == "claude-opus-5-5" and not fake.created
    full = client.get(f"/api/recordings/{rec['id']}").json()
    assert full["summary_status"] == "done" and full["summary_md"] == "## Quick"
    job = client.get("/api/claude/usage").json()["jobs"][0]
    assert job["model"] == "claude-opus-5-5" and job["mode"] == "standard"
    assert job["cost_usd"] == pytest.approx(10000 / 1e6 * 4 + 2000 / 1e6 * 20)
    assert out["summary_status"] in ("queued", "done")

    # Unknown choices are refused; the account default can be changed.
    assert client.post(f"/api/recordings/{rec['id']}/summarize", json={"model": "gpt"}).status_code == 400
    s = client.put("/api/claude/settings", json={"summary_model": "claude-haiku-5-5", "summary_mode": "standard"}).json()
    assert s["model"] == "claude-haiku-5-5" and s["mode"] == "standard"


def test_haiku_long_prompt_costs_more():
    short = summaries.cost_usd("claude-haiku-5-5", 100_000, 0, "standard")
    long = summaries.cost_usd("claude-haiku-5-5", 100_001, 0, "standard")
    assert short == pytest.approx(0.01) and long == pytest.approx(100_001 / 1e6 * 0.5, abs=1e-6)
