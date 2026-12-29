"""Exam study guides, class materials and share links."""
import io
import json

import pytest

from app import estimates, study_guides, summaries
from app.database import SessionLocal
from app import models
from helpers import make_recording, transcribe, upload_part
from test_summaries import KEY, fake, set_key, succeeded  # noqa: F401  (fake is a fixture)


def add_exam(client, class_id, title, due, type_="exam", window_start=None):
    body = {"title": title, "type": type_, "due_date": due}
    if window_start:
        body["window_start"] = window_start
    r = client.post(f"/api/assignments/class/{class_id}", json=body)
    assert r.status_code == 200, r.text
    return r.json()


def lecture(client, class_id, date, title, text="Mitosis has four phases."):
    rec = make_recording(client, class_id=class_id, title=title, date=date)
    part = upload_part(client, rec["id"])
    transcribe(client, part["id"], [{"start": 5, "end": 9, "speaker": "SPEAKER_00", "text": text}])
    return rec


def setup_class(client, new_class):
    klass = new_class(client)
    l1 = lecture(client, klass["id"], "2027-01-06", "Lecture 1", "Cells are the unit of life.")
    l2 = lecture(client, klass["id"], "2027-01-08", "Lecture 2", "Mitosis has four phases.")
    l3 = lecture(client, klass["id"], "2027-02-03", "Lecture 3", "Meiosis makes gametes.")
    midterm = add_exam(client, klass["id"], "Midterm 1", "2027-01-20")
    final = add_exam(client, klass["id"], "Midterm 2", "2027-02-17")
    return klass, (l1, l2, l3), midterm, final


def test_guide_defaults_to_lectures_since_the_previous_exam(client, new_class):
    klass, (l1, l2, l3), midterm, second = setup_class(client, new_class)
    assert client.get(f"/api/exams/{midterm['id']}/guide-status").json() == {"status": "none", "built_at": None, "lectures_in_range": 2}
    g1 = client.get(f"/api/exams/{midterm['id']}/guide").json()
    assert g1["recording_ids"] == [l1["id"], l2["id"]]
    g2 = client.get(f"/api/exams/{second['id']}/guide").json()
    assert g2["recording_ids"] == [l3["id"]]
    assert g2["default_start"] == "2027-01-20"
    # Opening it again returns the same guide
    assert client.get(f"/api/exams/{second['id']}/guide").json()["id"] == g2["id"]

    study = client.get(f"/api/classes/{klass['id']}/study").json()
    assert [e["title"] for e in study["exams"]] == ["Midterm 1", "Midterm 2"]
    assert [e["lectures_in_range"] for e in study["exams"]] == [2, 1]
    assert len(study["lectures"]) == 3


def test_testing_window_ends_the_range_at_its_first_day(client, new_class):
    klass = new_class(client)
    lecture(client, klass["id"], "2027-01-06", "Lecture 1")
    late = lecture(client, klass["id"], "2027-01-19", "Lecture 2")
    exam = add_exam(client, klass["id"], "Exam 1", "2027-01-22", window_start="2027-01-18")
    g = client.get(f"/api/exams/{exam['id']}/guide").json()
    assert late["id"] not in g["recording_ids"]


def test_not_for_homework_and_not_for_other_people(client, other_client, new_class):
    klass, _, midterm, _ = setup_class(client, new_class)
    hw = client.post(f"/api/assignments/class/{klass['id']}", json={"title": "HW", "due_date": "2027-01-10"}).json()
    assert client.get(f"/api/exams/{hw['id']}/guide").status_code == 400
    assert other_client.get(f"/api/exams/{midterm['id']}/guide").status_code == 404
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    assert other_client.patch(f"/api/study-guides/{g['id']}", json={"source": "transcripts"}).status_code == 404
    assert other_client.get(f"/api/classes/{klass['id']}/study").status_code == 404


def test_materials_text_and_files(client, new_class):
    klass = new_class(client)
    r = client.post(f"/api/classes/{klass['id']}/materials/text",
                    json={"title": "Chapter 4 notes", "kind": "reading", "text": "Osmosis moves water across membranes."})
    assert r.status_code == 200, r.text
    assert r.json()["words"] == 5 and r.json()["usable"]

    files = {"files": ("old-exam.txt", io.BytesIO(b"1. Name the phases of mitosis."), "text/plain")}
    r = client.post(f"/api/classes/{klass['id']}/materials", files=files, data={"kind": "old_exam"})
    assert r.status_code == 200, r.text
    m = r.json()[0]
    assert m["kind"] == "old_exam" and m["usable"] and m["title"] == "old-exam"

    r = client.post(f"/api/classes/{klass['id']}/materials",
                    files={"files": ("photo.heic", io.BytesIO(b"\x00\x01"), "image/heic")})
    assert not r.json()[0]["usable"] and r.json()[0]["note"]

    assert client.get(f"/api/materials/{m['id']}/file").content == b"1. Name the phases of mitosis."
    assert client.patch(f"/api/materials/{m['id']}", json={"title": "2025 midterm"}).json()["title"] == "2025 midterm"
    assert client.delete(f"/api/materials/{m['id']}").status_code == 200
    assert len(client.get(f"/api/classes/{klass['id']}/study").json()["materials"]) == 2


def test_pptx_and_docx_text(tmp_path):
    from docx import Document
    from pptx import Presentation

    pres = Presentation()
    slide = pres.slides.add_slide(pres.slide_layouts[1])
    slide.shapes.title.text = "Krebs cycle"
    slide.placeholders[1].text = "Makes NADH and FADH2"
    pres.save(tmp_path / "s.pptx")
    text, note = study_guides.extract_text(str(tmp_path / "s.pptx"), "s.pptx", "")
    assert "Krebs cycle" in text and "Slide 1" in text and not note

    doc = Document()
    doc.add_paragraph("Glycolysis happens in the cytoplasm.")
    doc.save(tmp_path / "r.docx")
    text, _ = study_guides.extract_text(str(tmp_path / "r.docx"), "r.docx", "")
    assert "Glycolysis" in text


def test_build_sends_lectures_and_materials_and_saves_the_guide(client, new_class, fake):
    klass, (l1, l2, l3), midterm, _ = setup_class(client, new_class)
    set_key(client)
    mat = client.post(f"/api/classes/{klass['id']}/materials/text",
                      json={"title": "Old midterm", "kind": "old_exam", "text": "Q1. What is a cell?"}).json()
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    g = client.patch(f"/api/study-guides/{g['id']}", json={"material_ids": [mat["id"], "not-mine"],
                                                           "source": "transcripts"}).json()
    assert g["material_ids"] == [mat["id"]]

    est = client.get(f"/api/study-guides/{g['id']}/estimate").json()
    assert est["material_words"] == 5 and est["cost_usd"] > 0

    r = client.post(f"/api/study-guides/{g['id']}/build", json={"model": "claude-haiku-5-5", "mode": "batch"})
    assert r.status_code == 200, r.text
    assert r.json()["status"] == "queued"
    params = fake.created[-1][0]["params"]
    prompt = params["messages"][0]["content"]
    # The estimate is close to the size of what was really sent.
    assert est["input_tokens"] == pytest.approx(estimates.chars(params) / estimates.CHARS_PER_TOKEN, abs=400)
    assert params["model"] == "claude-haiku-5-5"
    assert '<lecture id="L1" title="Lecture 1"' in prompt and "Cells are the unit of life." in prompt
    assert '<lecture id="L2"' in prompt and "Meiosis" not in prompt
    assert "Q1. What is a cell?" in prompt and "Midterm 1" in prompt
    # Can't start a second one while the first is on its way
    assert client.post(f"/api/study-guides/{g['id']}/build", json={}).status_code == 400

    fake.status = "ended"
    fake.result = succeeded("## Topics\n- Cells [L1 0:05]", tokens_in=4000, tokens_out=2000)
    g = client.post(f"/api/study-guides/{g['id']}/check").json()
    assert g["status"] == "done" and g["content_md"].startswith("## Topics")
    assert g["lectures"]["L1"]["recording_id"] == l1["id"]

    jobs = client.get(f"/api/study-guides/{g['id']}/jobs").json()
    assert jobs[0]["status"] == "done" and jobs[0]["cost_usd"] > 0
    usage = client.get("/api/claude/usage").json()
    assert any(j["recording_title"] == "Study guide: Midterm 1" for j in usage["jobs"])

    # Recording summaries are untouched
    assert client.get(f"/api/recordings/{l1['id']}").json()["summary_status"] in ("none", None)

    r = client.get(f"/api/study-guides/{g['id']}/download")
    assert r.headers["content-disposition"].endswith('.md"') and "Cells" in r.text


def test_the_old_guide_keeps_its_links_until_the_new_one_arrives(client, new_class, fake):
    klass, (l1, l2, l3), midterm, _ = setup_class(client, new_class)
    set_key(client)
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    client.patch(f"/api/study-guides/{g['id']}", json={"recording_ids": [l1["id"], l2["id"]]})
    client.post(f"/api/study-guides/{g['id']}/build", json={"model": "claude-haiku-5-5", "mode": "batch"})
    fake.status = "ended"
    fake.result = succeeded("## One\n[L1 0:05]")
    client.post(f"/api/study-guides/{g['id']}/check")
    fake.status = "in_progress"
    client.patch(f"/api/study-guides/{g['id']}", json={"recording_ids": [l2["id"]]})
    g = client.post(f"/api/study-guides/{g['id']}/build", json={"model": "claude-haiku-5-5", "mode": "batch"}).json()
    assert g["status"] == "queued" and g["lectures"]["L1"]["recording_id"] == l1["id"]
    fake.status = "ended"
    fake.result = succeeded("## Two\n[L1 0:05]")
    g = client.post(f"/api/study-guides/{g['id']}/check").json()
    assert g["content_md"].startswith("## Two") and g["lectures"]["L1"]["recording_id"] == l2["id"]


def test_summaries_are_used_when_there_are_some(client, new_class, fake):
    klass, (l1, l2, l3), midterm, _ = setup_class(client, new_class)
    set_key(client)
    client.patch(f"/api/recordings/{l1['id']}", json={"summary_md": "SUMMARY OF ONE"})
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    client.post(f"/api/study-guides/{g['id']}/build", json={})
    prompt = fake.created[-1][0]["params"]["messages"][0]["content"]
    assert "SUMMARY OF ONE" in prompt and 'kind="summary"' in prompt
    assert "Mitosis has four phases." in prompt  # lecture 2 has no summary: its transcript goes instead
    fake.status, fake.result = "ended", succeeded("Guide")  # finish it so no job is left waiting
    assert client.post(f"/api/study-guides/{g['id']}/check").json()["status"] == "done"


def test_needs_a_key_and_a_lecture(client, new_class):
    klass, _, midterm, _ = setup_class(client, new_class)
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    r = client.post(f"/api/study-guides/{g['id']}/build", json={})
    assert r.status_code == 400 and "API key" in r.json()["detail"]
    set_key(client)
    client.patch(f"/api/study-guides/{g['id']}", json={"recording_ids": []})
    r = client.post(f"/api/study-guides/{g['id']}/build", json={})
    assert r.status_code == 400 and "lecture" in r.json()["detail"]


def test_share_links(client, other_client, new_class):
    klass, _, midterm, _ = setup_class(client, new_class)
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    assert client.post(f"/api/study-guides/{g['id']}/shares", json={}).status_code == 400  # nothing to share yet
    client.patch(f"/api/study-guides/{g['id']}", json={"content_md": "## Topics\n- **Cells** [L1 0:05]\n<script>alert(1)</script>"})

    link = client.post(f"/api/study-guides/{g['id']}/shares", json={"label": "Sam"}).json()
    token = link["path"].rsplit("/", 1)[1]
    assert len(token) >= 40

    anon = other_client.__class__(other_client.app)  # no cookies at all
    r = anon.get(link["path"])
    assert r.status_code == 200
    assert "<strong>Cells</strong>" in r.text and "Lecture 1, 0:05" in r.text
    assert "<script>" not in r.text and "&lt;script&gt;" in r.text
    assert r.headers["x-robots-tag"].startswith("noindex") and "default-src 'none'" in r.headers["content-security-policy"]
    assert "Midterm 1 study guide" in r.text and klass["name"] in r.text

    shares = client.get(f"/api/study-guides/{g['id']}/shares").json()
    assert shares[0]["views"] == 1 and shares[0]["label"] == "Sam"
    assert other_client.delete(f"/api/shares/{link['id']}").status_code == 404

    assert client.delete(f"/api/shares/{link['id']}").status_code == 200
    assert anon.get(link["path"]).status_code == 404
    assert anon.get("/share/not-a-real-token-but-long-enough-xx").status_code == 404


def test_expired_link(client, new_class):
    klass, _, midterm, _ = setup_class(client, new_class)
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    client.patch(f"/api/study-guides/{g['id']}", json={"content_md": "Guide"})
    link = client.post(f"/api/study-guides/{g['id']}/shares", json={"expires_in_days": 7}).json()
    db = SessionLocal()
    try:
        row = db.get(models.ShareLink, link["id"])
        import datetime
        row.expires_at = datetime.datetime.utcnow() - datetime.timedelta(minutes=1)
        db.commit()
    finally:
        db.close()
    assert client.get(link["path"]).status_code == 404


def test_deleting_exam_or_class_cleans_up(client, new_class):
    klass, _, midterm, second = setup_class(client, new_class)
    g = client.get(f"/api/exams/{midterm['id']}/guide").json()
    client.patch(f"/api/study-guides/{g['id']}", json={"content_md": "Guide"})
    link = client.post(f"/api/study-guides/{g['id']}/shares", json={}).json()
    assert client.delete(f"/api/assignments/{midterm['id']}").status_code == 200
    assert client.get(link["path"]).status_code == 404

    g2 = client.get(f"/api/exams/{second['id']}/guide").json()
    client.post(f"/api/classes/{klass['id']}/materials",
                files={"files": ("n.txt", io.BytesIO(b"notes"), "text/plain")})
    assert client.delete(f"/api/classes/{klass['id']}").status_code == 200
    assert client.patch(f"/api/study-guides/{g2['id']}", json={}).status_code == 404
    db = SessionLocal()
    try:
        assert db.query(models.ClassMaterial).filter(models.ClassMaterial.class_id == klass["id"]).count() == 0
    finally:
        db.close()


def test_markdown_rendering_is_safe():
    from app.share_page import markdown_to_html

    out = markdown_to_html('# Title\n- [x](javascript:alert(1))\n- [ok](https://example.com)\n1. one\n\n"quoted" <b>')
    assert "javascript:" not in out
    assert 'href="https://example.com"' in out
    assert "<ol><li>one</li></ol>" in out
    assert "&lt;b&gt;" in out and "&quot;quoted&quot;" in out


def test_files_kept_with_a_lecture(client, other_client, new_class):
    """By class and day, so a lecture nobody recorded can have files; they're class materials too."""
    klass = new_class(client)
    url = f"/api/classes/{klass['id']}/materials"
    def add(name, **data):
        r = client.post(url, files={"files": (name, io.BytesIO(b"Osmosis moves water."), "text/plain")}, data=data)
        assert r.status_code == 200, r.text
        return r.json()[0]
    handout = add("handout.txt", kind="slides", lecture_date="2027-01-06")
    whole = add("syllabus.txt")
    assert handout["lecture_date"] == "2027-01-06" and whole["lecture_date"] is None
    assert [m["id"] for m in client.get(url, params={"lecture_date": "2027-01-06"}).json()] == [handout["id"]]
    assert {m["id"] for m in client.get(url).json()} == {handout["id"], whole["id"]}
    study = client.get(f"/api/classes/{klass['id']}/study").json()
    assert {m["title"]: m["lecture_date"] for m in study["materials"]} == {"handout": "2027-01-06", "syllabus": None}

    # Renaming leaves it with its lecture; sending null hands it to the whole class.
    one = f"/api/materials/{handout['id']}"
    assert client.patch(one, json={"title": "Osmosis handout"}).json()["lecture_date"] == "2027-01-06"
    assert client.patch(one, json={"lecture_date": None}).json()["lecture_date"] is None
    assert client.get(url, params={"lecture_date": "2027-01-06"}).json() == []

    assert client.post(url, files={"files": ("a.txt", io.BytesIO(b"a"), "text/plain")}, data={"lecture_date": "soon"}).status_code == 422
    assert other_client.get(url).status_code == 404


def test_older_database_gets_the_lecture_column(client, new_class):
    from sqlalchemy import inspect, text
    from app.database import engine, run_light_migrations
    with engine.begin() as conn:
        conn.execute(text("ALTER TABLE class_materials DROP COLUMN lecture_date"))
    run_light_migrations()
    assert "lecture_date" in {c["name"] for c in inspect(engine).get_columns("class_materials")}
