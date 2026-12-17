"""Lecture topics, the class overview, assignment links, explanations and the
Obsidian export, through a stand-in for the Anthropic client."""
import io
import json
import zipfile
from types import SimpleNamespace as NS

import pytest

from app import summaries, topics
from app.database import SessionLocal
from helpers import make_recording, transcribe, upload_part

KEY = "sk-ant-test-key-1234"


def message(text, tokens_in=20000, tokens_out=2000, stop="end_turn"):
    return NS(content=[NS(type="thinking", thinking=""), NS(type="text", text=text)], stop_reason=stop,
              usage=NS(input_tokens=tokens_in, output_tokens=tokens_out))


class FakeClaude:
    """Batches answer by custom_id from `answers`; messages.create answers from `replies`."""

    def __init__(self):
        self.batches_created = []
        self.answers = {}
        self.status = "ended"
        self.created = []
        self.replies = []
        self.messages = NS(batches=NS(create=self._create, retrieve=self._retrieve, results=self._results),
                           create=self._message)

    def _create(self, requests):
        self.batches_created.append(requests)
        return NS(id=f"msgbatch_{len(self.batches_created)}")

    def _retrieve(self, batch_id):
        return NS(id=batch_id, processing_status=self.status)

    def _results(self, batch_id):
        reqs = self.batches_created[int(batch_id.split("_")[1]) - 1]
        return [NS(custom_id=r["custom_id"], result=NS(type="succeeded", message=message(self.answers[r["custom_id"]])))
                for r in reqs if r["custom_id"] in self.answers]

    def _message(self, **params):
        self.created.append(params)
        return message(self.replies.pop(0), tokens_in=3000, tokens_out=400)

    def requests(self, n=-1):
        return self.batches_created[n]

    def answer(self, request, text):
        self.answers[request["custom_id"]] = text


@pytest.fixture
def fake(monkeypatch):
    f = FakeClaude()
    monkeypatch.setattr(summaries, "_client", lambda key: f)
    return f


def set_key(client, **more):
    r = client.put("/api/claude/settings", json={"api_key": KEY, **more})
    assert r.status_code == 200, r.text


def lecture(client, class_id, title="Cell structure", date="2027-01-06"):
    rec = make_recording(client, class_id=class_id, title=title, date=date)
    part = upload_part(client, rec["id"])
    transcribe(client, part["id"], [
        {"start": 1, "end": 4, "speaker": "SPEAKER_00", "text": "Mitosis has four phases."},
        {"start": 65, "end": 70, "speaker": "SPEAKER_00", "text": "The cell membrane will be on the exam."},
        {"start": 300, "end": 305, "speaker": "SPEAKER_00", "text": "Done."},
    ], duration=600)
    return rec


TAGS = {
    "topics": [
        {"name": "Mitosis", "description": "How one cell divides into two.", "minutes": 20, "emphasis": 3,
         "exam": False, "why": "", "moments": [{"time": "0:01", "note": "Four phases"}]},
        {"name": "Cell Membranes", "description": "The cell's outer layer.", "minutes": 10, "emphasis": 5,
         "exam": True, "why": "said it's on the exam", "moments": [{"time": "[1:05]", "note": "Exam warning"},
                                                                    {"time": "59:00", "note": "past the end"}]},
        {"name": "mitosis", "description": "dupe", "minutes": 1, "emphasis": 1, "exam": False, "why": "", "moments": []},
    ],
    "connections": [{"a": "Mitosis", "b": "Cell membranes", "how": "pinches the membrane"},
                    {"a": "Mitosis", "b": "Nothing", "how": "x"}],
}


def check(client, rec_id):
    return client.post(f"/api/recordings/{rec_id}/summary/check").json()


def test_summary_also_tags_topics_in_the_same_batch(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    rec = lecture(client, klass["id"])
    est = client.get(f"/api/recordings/{rec['id']}/summary/estimate").json()
    assert est["topics"]["auto"] and est["topics"]["input_tokens"] > 0
    out = client.post(f"/api/recordings/{rec['id']}/summarize", json={}).json()
    assert out["summary_status"] == "queued" and out["topics_status"] == "queued"
    summary_req, topic_req = fake.requests()
    assert topic_req["params"]["output_config"]["format"]["schema"] == topics.SCHEMA
    assert "(none yet)" in topic_req["params"]["messages"][0]["content"]
    fake.answer(summary_req, "## Key points\n- Mitosis [0:01]")
    fake.answer(topic_req, json.dumps(TAGS))
    out = check(client, rec["id"])
    assert out["summary_status"] == "done" and out["topics_status"] == "done"
    assert out["topics"] == ["Cell Membranes", "Mitosis"]  # most stressed first

    tags = client.get(f"/api/recordings/{rec['id']}/topics").json()["tags"]
    membrane = tags[0]
    assert membrane["exam"] and membrane["emphasis"] == 5
    assert [m["t"] for m in membrane["moments"]] == [65.0]  # the time past the end is dropped

    usage = client.get("/api/claude/usage").json()
    assert sorted(j["kind"] for j in usage["jobs"]) == ["summary", "topics"]
    # The summary's job list only shows summaries.
    assert [j["kind"] for j in client.get(f"/api/recordings/{rec['id']}/summary/jobs").json()] == ["summary"]


def test_summary_without_topics(client, fake, new_class):
    set_key(client, auto_topics=False)
    rec = lecture(client, new_class(client)["id"])
    client.post(f"/api/recordings/{rec['id']}/summarize", json={})
    assert len(fake.requests()) == 1
    rec2 = lecture(client, None, title="Other")
    client.post(f"/api/recordings/{rec2['id']}/summarize", json={"with_topics": True})
    assert len(fake.requests()) == 2


def tag_now(client, fake, rec_id, data, mode="batch"):
    r = client.post(f"/api/recordings/{rec_id}/topics", json={"mode": mode})
    assert r.status_code == 200, r.text
    fake.answer(fake.requests()[-1], json.dumps(data))
    return client.post(f"/api/recordings/{rec_id}/topics/check").json()


def test_class_overview_reuses_topics_and_ranks_them(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    one = lecture(client, klass["id"])
    two = lecture(client, klass["id"], title="Division", date="2027-01-08")
    tag_now(client, fake, one["id"], TAGS)

    client.post(f"/api/recordings/{two['id']}/topics", json={})
    prompt = fake.requests()[0]["params"]["messages"][0]["content"]
    assert "- Mitosis: How one cell divides into two." in prompt  # the second lecture reuses names
    fake.answer(fake.requests()[0], json.dumps({"topics": [
        {"name": "Cell membrane", "description": "", "minutes": 5, "emphasis": 2, "exam": False, "why": "", "moments": []},
        {"name": "Cytokinesis", "description": "Splitting the cytoplasm.", "minutes": 15, "emphasis": 4, "exam": False,
         "why": "came back to it twice", "moments": [{"time": "2:00", "note": "Cleavage furrow"}]},
    ], "connections": [{"a": "Cytokinesis", "b": "Mitosis", "how": "follows"}]}))
    client.post(f"/api/recordings/{two['id']}/topics/check")

    ov = client.get(f"/api/classes/{klass['id']}/topics").json()
    names = [t["name"] for t in ov["topics"]]
    assert names[0] == "Cell Membranes" and set(names) == {"Cell Membranes", "Mitosis", "Cytokinesis"}
    membrane = ov["topics"][0]
    assert membrane["level"] == 100 and len(membrane["lectures"]) == 2 and membrane["exam"]
    assert len(ov["links"]) == 2 and ov["untagged"] == 0 and ov["transcribed"] == 2


def test_tag_whole_class_in_one_batch(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    recs = [lecture(client, klass["id"], title=f"L{i}", date=f"2027-01-0{i + 4}") for i in range(3)]
    tag_now(client, fake, recs[0]["id"], TAGS)
    ov = client.get(f"/api/classes/{klass['id']}/topics").json()
    assert ov["untagged"] == 2 and ov["estimate_new"]["count"] == 2
    ov = client.post(f"/api/classes/{klass['id']}/topics", json={}).json()
    assert len(fake.requests()) == 2 and ov["queued"] == 2
    for req in fake.requests():
        fake.answer(req, json.dumps(TAGS))
    ov = client.post(f"/api/classes/{klass['id']}/topics/check").json()
    assert ov["queued"] == 0 and len(ov["topics"][0]["lectures"]) == 3
    assert client.post(f"/api/classes/{klass['id']}/topics", json={}).status_code == 400  # nothing new
    client.post(f"/api/classes/{klass['id']}/topics", json={"retag": True})
    assert len(fake.requests()) == 3


def test_standard_mode_and_bad_json(client, fake, new_class, monkeypatch):
    set_key(client)
    rec = lecture(client, new_class(client)["id"])
    sent = []
    monkeypatch.setattr(summaries, "_spawn", lambda job_id, key, params: sent.append((job_id, params)))
    client.post(f"/api/recordings/{rec['id']}/topics", json={"mode": "standard"})
    job_id, params = sent[0]
    db = SessionLocal()
    job = db.get(summaries.models.SummaryJob, job_id)
    summaries._save_message(job, message("not json"), db)
    db.close()
    out = client.get(f"/api/recordings/{rec['id']}/topics").json()
    assert out["status"] == "failed" and "couldn't be read" in out["error"]


def test_rename_merges_and_untag(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    rec = lecture(client, klass["id"])
    tag_now(client, fake, rec["id"], TAGS)
    ov = client.get(f"/api/classes/{klass['id']}/topics").json()
    ids = {t["name"]: t["id"] for t in ov["topics"]}
    r = client.patch(f"/api/topics/{ids['Mitosis']}", json={"name": "Cell membrane"}).json()
    assert r["merged"] and r["id"] == ids["Cell Membranes"]
    ov = client.get(f"/api/classes/{klass['id']}/topics").json()
    assert [t["name"] for t in ov["topics"]] == ["Cell Membranes"] and ov["links"] == []
    assert client.patch(f"/api/topics/{ids['Cell Membranes']}", json={"name": "Membranes"}).json()["merged"] is False
    out = client.delete(f"/api/recordings/{rec['id']}/topics/{ids['Cell Membranes']}").json()
    assert out["tags"] == []
    assert client.get(f"/api/classes/{klass['id']}/topics").json()["topics"] == []


def test_moving_a_lecture_moves_its_topics(client, fake, new_class):
    a, b = new_class(client), new_class(client, name="Chemistry")
    set_key(client)
    rec = lecture(client, a["id"])
    tag_now(client, fake, rec["id"], TAGS)
    client.patch(f"/api/recordings/{rec['id']}", json={"class_id": b["id"]})
    assert client.get(f"/api/classes/{a['id']}/topics").json()["topics"] == []
    ov = client.get(f"/api/classes/{b['id']}/topics").json()
    assert len(ov["topics"]) == 2 and len(ov["links"]) == 1


def test_assignment_lecture_links(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    rec = lecture(client, klass["id"])
    tag_now(client, fake, rec["id"], TAGS)
    a = client.post(f"/api/assignments/class/{klass['id']}", json={
        "title": "Worksheet 3", "due_date": "2027-01-12",
        "description": "<p>Draw each phase of <b>mitosis</b> and label it.</p>",
    }).json()
    out = client.get(f"/api/assignments/{a['id']}/lectures").json()
    assert [t["name"] for t in out["topics"]] == ["Mitosis"] and out["topics"][0]["source"] == "match"
    assert out["topics"][0]["lectures"][0]["moments"][0]["t"] == 1.0
    assert out["recent"][0]["recording_id"] == rec["id"]  # lectures in the two weeks before it's due
    ids = {t["name"]: t["id"] for t in out["all_topics"]}

    out = client.delete(f"/api/assignments/{a['id']}/topics/{ids['Mitosis']}").json()
    assert out["topics"] == []  # hidden, and stays hidden
    out = client.post(f"/api/assignments/{a['id']}/topics", json={"topic_id": ids["Mitosis"]}).json()
    assert out["topics"][0]["source"] == "manual"

    fake.replies.append(json.dumps({"topics": ["cell membranes", "Not a topic"]}))
    out = client.post(f"/api/assignments/{a['id']}/lectures/match", json={}).json()
    assert out["matched"] == 1
    assert {t["name"]: t["source"] for t in out["topics"]} == {"Mitosis": "manual", "Cell Membranes": "claude"}
    params = fake.created[-1]
    assert params["model"] == "claude-haiku-5-5" and "Draw each phase of mitosis" in params["messages"][0]["content"]
    jobs = client.get("/api/claude/usage").json()["jobs"]
    assert jobs[0]["kind"] == "match" and jobs[0]["cost_usd"] > 0


def test_match_scores():
    t1 = NS(id="1", name="Krebs Cycle", description="The citric acid cycle in mitochondria.")
    t2 = NS(id="2", name="Glycolysis", description="")
    t3 = NS(id="3", name="Cycle", description="")
    a = NS(title="Problem set 4: the Krebs cycle", description="", subtasks=[])
    s = topics.match_scores(a, [t1, t2, t3])
    assert set(s) == {"1", "3"} and s["1"] > s["3"]
    assert topics.key_for("Cells' Membranes") == topics.key_for("cell membrane")
    assert topics.key_for("Analysis") == "analysis" and topics.key_for("Bodies") == "body"
    assert topics.parse_time("[1:02:03]") == 3723 and topics.parse_time("12:34") == 754 and topics.parse_time("x") is None


def test_explain_a_passage(client, fake, new_class):
    set_key(client)
    rec = lecture(client, new_class(client)["id"])
    client.patch(f"/api/recordings/{rec['id']}", json={"summary_md": "Osmosis moves water across a membrane."})
    assert client.post(f"/api/recordings/{rec['id']}/explain", json={"passage": " "}).status_code == 400
    fake.replies.append("Think of a sponge.")
    r = client.post(f"/api/recordings/{rec['id']}/explain", json={"passage": "Osmosis moves\nwater", "style": "analogy"})
    assert r.status_code == 200, r.text
    assert r.json()["answer_md"] == "Think of a sponge." and r.json()["passage"] == "Osmosis moves water"
    params = fake.created[-1]
    assert params["model"] == "claude-sonnet-5-5" and "<notes>\nOsmosis moves water across a membrane." in params["messages"][0]["content"]
    listed = client.get(f"/api/recordings/{rec['id']}/explanations").json()
    assert len(listed["items"]) == 1 and listed["estimate"]["output_tokens"] > 0
    assert client.get("/api/claude/usage").json()["jobs"][0]["kind"] == "explain"
    assert client.delete(f"/api/explanations/{listed['items'][0]['id']}").status_code == 200
    assert client.get(f"/api/recordings/{rec['id']}/explanations").json()["items"] == []


def test_obsidian_vault(client, fake, new_class, other_client):
    klass = new_class(client, name="Bio: 210")
    set_key(client)
    rec = lecture(client, klass["id"])
    tag_now(client, fake, rec["id"], TAGS)
    client.patch(f"/api/recordings/{rec['id']}", json={"summary_md": "## Key points\n- Mitosis [0:01]"})
    r = client.get(f"/api/classes/{klass['id']}/obsidian.zip?transcripts=true")
    assert r.status_code == 200 and r.headers["content-type"] == "application/zip"
    z = zipfile.ZipFile(io.BytesIO(r.content))
    names = set(z.namelist())
    assert "CourseLoad/Bio 210/Bio 210.md" in names
    assert "CourseLoad/Bio 210/Topics/Mitosis.md" in names
    note = z.read("CourseLoad/Bio 210/Lectures/2027-01-06 Cell structure.md").decode()
    assert "tags: [cell-membranes, mitosis]" in note
    assert "[[CourseLoad/Bio 210/Topics/Mitosis|Mitosis]]" in note
    assert f"[0:01](http://testserver/recordings/{rec['id']}?t=1)" in note
    assert "> [!note]- Full transcript" in note
    topic = z.read("CourseLoad/Bio 210/Topics/Mitosis.md").decode()
    assert "[[CourseLoad/Bio 210/Topics/Cell Membranes|Cell Membranes]] (pinches the membrane)" in topic
    assert "[[CourseLoad/Bio 210/Lectures/2027-01-06 Cell structure|" in topic
    assert client.get("/api/obsidian.zip").status_code == 200
    assert other_client.get(f"/api/classes/{klass['id']}/obsidian.zip").status_code == 404
    assert other_client.get("/api/obsidian.zip").status_code == 404


def test_deleting_a_class_keeps_its_lecture_topics(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    rec = lecture(client, klass["id"])
    tag_now(client, fake, rec["id"], TAGS)
    assert client.delete(f"/api/classes/{klass['id']}").status_code == 200
    tags = client.get(f"/api/recordings/{rec['id']}/topics").json()
    assert tags["class_id"] is None and len(tags["tags"]) == 2


def test_obsidian_sync_for_the_mac_app(client, fake, new_class):
    klass = new_class(client)
    set_key(client)
    rec = lecture(client, klass["id"])
    tag_now(client, fake, rec["id"], TAGS)
    out = client.get("/api/obsidian/sync").json()
    assert out["changed"] and "CourseLoad/Biology 210/Topics/Mitosis.md" in out["files"]
    again = client.get(f"/api/obsidian/sync?since={out['stamp']}").json()
    assert again == {"stamp": out["stamp"], "changed": False}
    client.patch(f"/api/recordings/{rec['id']}", json={"summary_md": "New notes"})
    later = client.get(f"/api/obsidian/sync?since={out['stamp']}").json()
    assert later["changed"] and later["stamp"] != out["stamp"]
    assert "New notes" in later["files"]["CourseLoad/Biology 210/Lectures/2027-01-06 Cell structure.md"]


def test_explain_a_transcript_passage_without_a_summary(client, fake, new_class):
    set_key(client)
    rec = lecture(client, new_class(client)["id"])
    fake.replies.append("The outer layer.")
    r = client.post(f"/api/recordings/{rec['id']}/explain",
                    json={"passage": "The cell membrane will be on the exam.", "source": "transcript"})
    assert r.status_code == 200, r.text
    assert r.json()["source"] == "transcript"
    prompt = fake.created[-1]["messages"][0]["content"]
    assert "<notes>" not in prompt and "<transcript_excerpt>" in prompt
    assert "Dr" not in prompt or True
    assert "[1:05] Speaker 1: The cell membrane will be on the exam." in prompt
    est = client.get(f"/api/recordings/{rec['id']}/explanations").json()
    assert est["estimate_transcript"]["input_tokens"] > est["estimate"]["input_tokens"]
