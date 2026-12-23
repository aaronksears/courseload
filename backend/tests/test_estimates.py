"""Cost estimates, the model list, and the check for newer models."""
from types import SimpleNamespace as NS

import pytest

from app import estimates, models, summaries
from app.database import SessionLocal
from app.routers import claude as claude_router
from helpers import make_recording, transcribe, upload_part
from test_topics import FakeClaude, message, set_key


@pytest.fixture
def fake(monkeypatch):
    f = FakeClaude()
    monkeypatch.setattr(summaries, "_client", lambda key: f)
    return f


def lecture(client, lines=200, class_id=None):
    rec = make_recording(client, class_id=class_id)
    part = upload_part(client, rec["id"])
    transcribe(client, part["id"], [{"start": i * 10, "end": i * 10 + 9, "speaker": "SPEAKER_00",
                                     "text": "The mitochondria makes most of the energy a cell uses."} for i in range(lines)])
    return rec


def estimate(client, rec):
    return client.get(f"/api/recordings/{rec['id']}/summary/estimate").json()


def user_id(client):
    return client.get("/api/auth/me").json()["id"]


def past_job(client, **fields):
    db = SessionLocal()
    db.add(models.SummaryJob(owner_id=user_id(client), status="done", model="claude-sonnet-5-6", **fields))
    db.commit()
    db.close()


def test_estimate_is_sized_by_the_text_that_is_sent(client, fake):
    set_key(client)
    short, long = lecture(client, 100), lecture(client, 400)
    e_short, e_long = estimate(client, short), estimate(client, long)
    assert 3 < e_long["input_tokens"] / e_short["input_tokens"] < 4.2
    client.post(f"/api/recordings/{long['id']}/summarize", json={"with_topics": False})
    params = fake.batches_created[-1][0]["params"]
    assert e_long["input_tokens"] == round(estimates.chars(params) / estimates.CHARS_PER_TOKEN)
    db = SessionLocal()
    job = db.query(models.SummaryJob).filter_by(recording_id=long["id"]).one()
    assert job.input_chars == estimates.chars(params)
    db.close()


def test_estimate_learns_from_finished_requests(client, other_client, fake):
    set_key(client)
    rec = lecture(client)
    before = estimate(client, rec)
    assert before["output_tokens"] == summaries.TOKENS_OUT
    # Two characters a token, and short answers. Tiny requests don't count towards the size.
    for _ in range(3):
        past_job(client, input_chars=40000, input_tokens=20000, output_tokens=1000)
    past_job(client, input_chars=100, input_tokens=5000, output_tokens=9000, kind="explain")
    after = estimate(client, rec)
    assert after["input_tokens"] == pytest.approx(before["input_tokens"] * estimates.CHARS_PER_TOKEN / 2, rel=0.01)
    assert after["output_tokens"] == 1000
    # Another account's history doesn't matter.
    set_key(other_client)
    assert estimate(other_client, lecture(other_client))["output_tokens"] == summaries.TOKENS_OUT


def test_one_odd_answer_does_not_move_the_output_guess(client, fake):
    set_key(client)
    past_job(client, input_chars=40000, input_tokens=12000, output_tokens=15000)
    assert estimate(client, lecture(client))["output_tokens"] == summaries.TOKENS_OUT


def test_a_study_guide_does_not_count_as_a_summary(client, fake):
    set_key(client)
    for _ in range(3):
        past_job(client, input_chars=40000, input_tokens=12000, output_tokens=20000, study_guide_id="g")
    assert estimate(client, lecture(client))["output_tokens"] == summaries.TOKENS_OUT
    assert client.get("/api/claude/settings").json()["guide_estimate"]["output_tokens"] == 20000


def test_new_models_have_prices_and_sonnet_5_6_is_the_default(client):
    s = client.get("/api/claude/settings").json()
    assert s["model"] == "claude-sonnet-5-6"
    prices = {m["id"]: (m["input"], m["output"]) for m in s["models"]}
    assert prices["claude-sonnet-5-6"] == (2, 10) and prices["claude-opus-5-6"] == (4, 20)
    # A model picked earlier is kept.
    client.put("/api/claude/settings", json={"summary_model": "claude-sonnet-5-5"})
    assert client.get("/api/claude/settings").json()["model"] == "claude-sonnet-5-5"


def test_an_answer_that_broke_the_format_is_not_used(client, fake, new_class, monkeypatch):
    set_key(client)
    rec = lecture(client, class_id=new_class(client)["id"])
    monkeypatch.setattr(summaries, "_spawn", summaries.run_standard)

    class Stream:
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def get_final_message(self): return message('{"topics": [], "connections": []}', stop="schema_enforcement_failed")

    fake.messages.stream = lambda **p: Stream()
    r = client.post(f"/api/recordings/{rec['id']}/topics", json={"mode": "standard"})
    assert r.status_code == 200, r.text
    out = client.get(f"/api/recordings/{rec['id']}/topics").json()
    assert out["status"] == "failed" and "incomplete" in out["error"]
    assert client.get("/api/claude/usage").json()["jobs"][0]["cost_usd"] > 0  # it was still billed


def test_newer_models_only():
    ids = ["claude-haiku-5-5", "claude-haiku-4-5-20251001", "claude-sonnet-5-6", "claude-sonnet-5", "claude-opus-5-7",
           "claude-opus-6", "claude-opus-4-1-20250805", "claude-fable-5-1", "claude-mythos-5-2", "claude-next"]
    found = summaries.newer_models([NS(id=i, display_name=i.title()) for i in ids])
    assert [m["id"] for m in found] == ["claude-opus-6"]


def test_new_models_notice(client, fake):
    calls = []

    def listed(limit):
        calls.append(limit)
        return [NS(id="claude-haiku-6", display_name="Claude Haiku 6"), NS(id="claude-opus-5-6", display_name="x")]

    fake.with_options = lambda **k: fake
    fake.models = NS(list=listed)
    claude_router._new_models.clear()
    assert client.get("/api/claude/new-models").json() == {"models": []} and not calls  # no key, nothing asked
    set_key(client)
    for _ in range(2):
        assert client.get("/api/claude/new-models").json() == {"models": [{"id": "claude-haiku-6", "name": "Claude Haiku 6"}]}
    assert len(calls) == 1  # remembered for a while

    def broken(limit):
        raise RuntimeError("offline")
    claude_router._new_models.clear()
    fake.models = NS(list=broken)
    assert client.get("/api/claude/new-models").json() == {"models": []}
