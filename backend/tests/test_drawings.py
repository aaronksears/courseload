"""Handwritten pages: saving, clashes, deleting, reading back, search, Obsidian, exports, and what stays private."""
import datetime
import io
import json
import os
import uuid
import zipfile

import pytest

from app import models, summaries
from app.database import SessionLocal
from helpers import make_recording, transcribe, upload_part
from test_study_guides import add_exam
from test_topics import FakeClaude, KEY

PDF = b"%PDF-1.4 "


def put(c, did=None, ink=b"ink", base=0, client="ipad", **fields):
    did = did or str(uuid.uuid4())
    return c.put(f"/api/drawings/{did}", data={"base_rev": str(base), "client": client, **fields},
                 files={"ink": ("a", io.BytesIO(ink)), "pdf": ("a.pdf", io.BytesIO(PDF + ink), "application/pdf")})


def page(c, **kw):
    r = put(c, **kw)
    assert r.status_code == 200, r.text
    return r.json()["drawing"]


def ink_of(c, d):
    return c.get(f"/api/drawings/{d['id']}/ink").content


def term(c, name="Winter 2027"):
    assert c.put(f"/api/terms/{name}", json={"start_date": "2027-01-06", "end_date": "2027-01-15"}).status_code == 200


def test_save_and_read_back(client, new_class):
    k = new_class(client)
    d = page(client, ink=b"one", class_id=k["id"], title="Mechanisms", paper="lined", date="2027-01-07")
    assert (d["title"], d["paper"], d["class_id"], d["term"], d["date"], d["kind"]) == (
        "Mechanisms", "lined", k["id"], "Winter 2027", "2027-01-07", "page")
    assert ink_of(client, d) == b"one"
    r = client.get(f"/api/drawings/{d['id']}/pdf")
    assert r.content == PDF + b"one" and r.headers["content-type"] == "application/pdf"
    d2 = page(client, did=d["id"], ink=b"two", base=d["ink_rev"])
    assert d2["id"] == d["id"] and d2["ink_rev"] > d["ink_rev"] and d2["title"] == "Mechanisms"
    assert ink_of(client, d) == b"two"
    # A device that asks for a version that's been replaced is told, instead of getting another one.
    assert client.get(f"/api/drawings/{d['id']}/ink?rev={d['ink_rev']}").status_code == 409
    assert client.get(f"/api/drawings/{d['id']}/ink?rev={d2['ink_rev']}").content == b"two"


def test_only_the_files_in_use_stay_on_disk(client, data_dir):
    d = page(client, ink=b"1")
    for i in range(3):
        d = page(client, did=d["id"], ink=b"x%d" % i, base=d["ink_rev"])
    found = [f for base, _, files in os.walk(os.path.join(data_dir, "ink")) if d["id"] in base for f in files]
    assert sorted(f.rsplit(".", 1)[1] for f in found) == ["ink", "pdf"]


def test_changes_feed(client):
    a = page(client, title="A")
    first = client.get("/api/drawings/changes").json()
    assert [d["id"] for d in first["drawings"]] == [a["id"]] and first["full"] and first["user"]
    assert client.get(f"/api/drawings/changes?since={first['rev']}").json()["drawings"] == []
    b = page(client, title="B")
    client.delete(f"/api/drawings/{a['id']}")
    later = client.get(f"/api/drawings/changes?since={first['rev']}").json()
    assert {d["id"]: bool(d["deleted_at"]) for d in later["drawings"]} == {a["id"]: True, b["id"]: False}
    ahead = client.get("/api/drawings/changes?since=9999").json()
    assert ahead["reset"] and len(ahead["drawings"]) == 2
    assert client.get("/api/notes/changes").json()["drawings_rev"] == later["rev"]


def test_a_clash_keeps_both(client):
    d = page(client, ink=b"start", title="Page")
    page(client, did=d["id"], ink=b"from ipad", base=d["ink_rev"], client="ipad")
    r = put(client, did=d["id"], ink=b"from mini", base=d["ink_rev"], client="mini").json()
    assert ink_of(client, r["drawing"]) == b"from ipad"
    assert ink_of(client, r["copy"]) == b"from mini" and r["copy"]["title"] == "Page (other copy)"
    # The answer got lost, so it's sent again with more on it: still one copy.
    again = put(client, did=d["id"], ink=b"from mini, more", base=d["ink_rev"], client="mini").json()
    assert again["copy"]["id"] == r["copy"]["id"] and ink_of(client, again["copy"]) == b"from mini, more"
    assert len(client.get("/api/drawings").json()["drawings"]) == 2


def test_a_save_sent_twice_is_not_a_clash(client):
    did = str(uuid.uuid4())
    a = page(client, did=did, ink=b"one")
    b = page(client, did=did, ink=b"one and more", base=0)  # the first answer never arrived
    assert b["id"] == a["id"] and ink_of(client, b) == b"one and more"
    c = put(client, did=did, ink=b"one and more", base=0).json()
    assert c["copy"] is None and c["drawing"]["ink_rev"] == b["ink_rev"]
    assert len(client.get("/api/drawings").json()["drawings"]) == 1


def test_an_erased_page_never_wins(client):
    d = page(client, ink=b"full")
    page(client, did=d["id"], ink=b"fuller", base=d["ink_rev"], client="a")
    r = put(client, did=d["id"], ink=b"nothing", base=d["ink_rev"], client="b", blank="true").json()
    assert r["copy"] is None and ink_of(client, d) == b"fuller"


def test_one_handwritten_page_for_a_lecture(client, new_class):
    term(client)
    k = new_class(client)
    spot = {"kind": "lecture", "class_id": k["id"], "date": "2027-01-08"}
    a = page(client, ink=b"a", client="ipad", **spot)
    assert a["kind"] == "lecture" and a["number"] == 2
    b = page(client, ink=b"b", client="mini", **spot)  # made offline on another device
    assert b["kind"] == "page" and b["copy_of"] == a["id"] and "(other copy)" in b["title"]
    assert ink_of(client, a) == b"a" and ink_of(client, b) == b"b"
    client.delete(f"/api/drawings/{a['id']}")
    c = page(client, ink=b"c", **spot)
    assert c["kind"] == "lecture"
    assert client.post(f"/api/drawings/{a['id']}/restore").json()["drawing"]["kind"] == "page"
    assert put(client, kind="lecture", date="2027-01-08").status_code == 400  # a lecture needs its class


def test_delete_restore_and_forget(client):
    d = page(client, ink=b"keep", title="Old")
    client.put(f"/api/drawings/{d['id']}/text", json={"text": "words", "ink_rev": d["ink_rev"]})
    newer = page(client, did=d["id"], ink=b"keep 2", base=d["ink_rev"])
    assert client.delete(f"/api/drawings/{d['id']}?base_rev={d['ink_rev']}").status_code == 409
    assert client.delete(f"/api/drawings/{d['id']}?base_rev={newer['ink_rev']}").status_code == 200
    assert client.get("/api/drawings").json()["drawings"] == []
    assert [x["id"] for x in client.get("/api/drawings?deleted=true").json()["drawings"]] == [d["id"]]
    client.post(f"/api/drawings/{d['id']}/restore")
    assert ink_of(client, d) == b"keep 2"
    client.delete(f"/api/drawings/{d['id']}")
    back = page(client, did=d["id"], ink=b"wrote after", base=newer["ink_rev"])  # writing wins over deleting
    assert back["deleted_at"] is None
    client.delete(f"/api/drawings/{d['id']}")
    from app import drawings
    db = SessionLocal()
    drawings.purge(db)
    assert ink_of(client, d) == b"wrote after"  # not 30 days yet
    db.query(models.Drawing).filter_by(id=d["id"]).update({"deleted_at": datetime.datetime.utcnow() - datetime.timedelta(days=31)})
    db.commit()
    drawings.purge(db)
    db.close()
    assert client.get(f"/api/drawings/{d['id']}/ink").status_code == 404
    assert client.get("/api/drawings?deleted=true").json()["drawings"] == []
    assert client.post(f"/api/drawings/{d['id']}/restore").status_code == 404
    assert client.get("/api/drawings/changes?since=1").json()["drawings"][-1]["deleted_at"]  # other devices still hear of it


def test_name_paper_and_place(client, new_class):
    k = new_class(client)
    d = page(client, title="A")
    assert d["class_id"] is None and d["term"] == "Winter 2027"  # General, in the current semester
    url = f"/api/drawings/{d['id']}"
    r = client.patch(url, json={"title": "  B  ", "paper": "dotted", "class_id": k["id"]}).json()["drawing"]
    assert (r["title"], r["paper"], r["class_id"]) == ("B", "dotted", k["id"]) and r["ink_rev"] == d["ink_rev"]
    r = client.patch(url, json={"class_id": None, "term": "Fall 2027"}).json()["drawing"]
    assert r["class_id"] is None and r["term"] == "Fall 2027"
    assert client.patch(url, json={"paper": "wallpaper"}).status_code == 400
    assert client.patch(url, json={"class_id": "nope"}).status_code == 400


def test_read_text_and_search(client, other_client):
    d = page(client, title="Chapter 4")
    url = f"/api/drawings/{d['id']}/text"
    r = client.put(url, json={"text": "backside attack\nrate = k", "ink_rev": d["ink_rev"]}).json()["drawing"]
    assert r["text"].startswith("backside") and r["text_rev"] == d["ink_rev"] and r["rev"] > d["rev"]
    found = client.get("/api/search?q=attack backside").json()
    assert [x["id"] for x in found["drawings"]] == [d["id"]] and "backside attack" in found["drawings"][0]["snippet"]
    assert found["notes"] == []  # older apps open everything in that list as a typed note
    assert client.get("/api/search?q=chapter").json()["drawings"]
    assert other_client.get("/api/search?q=attack").json()["drawings"] == []
    newer = page(client, did=d["id"], ink=b"more", base=d["ink_rev"])
    assert newer["text"].startswith("backside")  # still findable until it's read again
    assert client.put(url, json={"text": "late", "ink_rev": d["ink_rev"]}).status_code == 409
    client.delete(f"/api/drawings/{d['id']}")
    assert client.get("/api/search?q=attack").json()["drawings"] == []


def test_search_names_a_lecture_by_its_number(client, new_class):
    term(client)
    d = page(client, kind="lecture", class_id=new_class(client)["id"], date="2027-01-08")
    client.put(f"/api/drawings/{d['id']}/text", json={"text": "backside attack", "ink_rev": d["ink_rev"]})
    found = client.get("/api/search?q=backside").json()["drawings"]
    assert found[0]["title"] == "Lecture 2"


def test_bad_uploads(client, monkeypatch):
    from app import drawings
    assert put(client, did="../../etc").status_code in (400, 404, 405)
    assert put(client, did="not-an-id").status_code == 400
    assert put(client, paper="wallpaper").status_code == 400
    assert put(client, kind="other").status_code == 400
    assert put(client, class_id="nope").status_code == 400
    assert put(client, ink=b"").status_code == 400
    r = client.put(f"/api/drawings/{uuid.uuid4()}", data={"base_rev": "0"},
                   files={"ink": ("a", io.BytesIO(b"x")), "pdf": ("a", io.BytesIO(b"<html>"))})
    assert r.status_code == 400
    monkeypatch.setattr(drawings, "MAX_BYTES", 10)
    assert put(client, ink=b"x" * 11).status_code == 413
    assert client.get("/api/drawings").json()["drawings"] == []


def test_only_the_owner(client, other_client, new_class):
    k = new_class(client)
    d = page(client, class_id=k["id"], title="Private")
    url = f"/api/drawings/{d['id']}"
    for r in (other_client.get(url), other_client.get(url + "/ink"), other_client.get(url + "/pdf"), other_client.delete(url),
              other_client.patch(url, json={"title": "x"}), other_client.post(url + "/restore"),
              other_client.put(url + "/text", json={"text": "x", "ink_rev": 1})):
        assert r.status_code == 404
    assert put(other_client, did=d["id"], ink=b"mine now").status_code == 400
    assert put(other_client, class_id=k["id"]).status_code == 400
    assert ink_of(client, d) == b"ink"


def test_class_and_semester_changes(client, new_class):
    term(client)
    k = new_class(client)
    a = page(client, title="In class", class_id=k["id"])
    lec = page(client, kind="lecture", class_id=k["id"], date="2027-01-06")
    g = page(client, title="General one")
    since = client.get("/api/drawings/changes").json()["rev"]
    client.put("/api/terms/Winter 2027", json={"name": "Winter 27"})
    now = {d["id"]: d for d in client.get("/api/drawings").json()["drawings"]}
    assert {d["term"] for d in now.values()} == {"Winter 27"}
    assert g["id"] in {d["id"] for d in client.get(f"/api/drawings/changes?since={since}").json()["drawings"]}
    assert client.delete(f"/api/classes/{k['id']}").status_code == 200
    now = {d["id"]: d for d in client.get("/api/drawings").json()["drawings"]}
    assert now[a["id"]]["class_id"] is None and now[a["id"]]["term"] == "Winter 27"
    assert now[lec["id"]]["kind"] == "page" and "Biology 210" in now[lec["id"]]["title"]
    assert ink_of(client, lec) == b"ink"


def test_writing_on_a_file(client, other_client, new_class):
    k = new_class(client)
    url = f"/api/classes/{k['id']}/materials"
    m = client.post(url, files={"files": ("a.txt", io.BytesIO(b"slides"), "text/plain")}).json()
    m = m[0] if isinstance(m, list) else m
    spot = {"kind": "file", "file_kind": "material", "file_id": m["id"], "file_page": "3"}
    d = page(client, ink=b"on slide", **spot)
    assert (d["file_kind"], d["file_id"], d["file_page"], d["class_id"]) == ("material", m["id"], 3, k["id"])
    twin = page(client, ink=b"offline", client="mini", **spot)
    assert twin["kind"] == "page" and twin["copy_of"] == d["id"]
    assert put(other_client, **spot).status_code == 400
    assert put(client, kind="file", file_kind="material", file_id="nope").status_code == 400
    client.delete(f"/api/materials/{m['id']}")
    assert [x["id"] for x in client.get("/api/drawings").json()["drawings"]] == [twin["id"]]
    back = client.post(f"/api/drawings/{d['id']}/restore").json()["drawing"]  # the file is gone, the writing isn't
    assert back["kind"] == "page" and ink_of(client, back) == b"on slide"


def test_obsidian(client, new_class):
    term(client)
    k = new_class(client)
    d = page(client, title="SN1: notes", class_id=k["id"], date="2027-01-08")
    client.put(f"/api/drawings/{d['id']}/text", json={"text": "# one [[step]]", "ink_rev": d["ink_rev"]})
    g = page(client, title="Ideas")
    page(client, title="Erased", class_id=k["id"], blank="true")
    old = client.get("/api/notes/vault").json()  # a Mac app from before handwriting
    assert "pdfs" not in old and not any("Handwriting" in p for f in old["folders"].values() for p in f)
    v = client.get("/api/notes/vault?drawings=true").json()
    where = {f["id"]: f for f in client.get("/api/notes").json()["folders"]}
    mine = next(i for i, f in where.items() if f["class_id"] == k["id"])
    top = next(i for i, f in where.items() if f["kind"] == "term" and f["term"] == "Winter 2027")
    note = v["folders"][mine]["CourseLoad/Handwriting/SN1 notes.md"]
    assert "![[Winter 2027/Biology 210/CourseLoad/Handwriting/PDFs/SN1 notes.pdf]]" in note
    assert "\\# one" in note and "[[step]]" not in note
    assert "Handwriting/SN1 notes" in v["folders"][mine]["CourseLoad/Biology 210.md"]
    assert v["pdfs"][mine] == {"CourseLoad/Handwriting/PDFs/SN1 notes.pdf": {"id": d["id"], "rev": d["ink_rev"]}}
    assert v["pdfs"][top] == {"CourseLoad/Handwriting/PDFs/Ideas.pdf": {"id": g["id"], "rev": g["ink_rev"]}}
    assert client.get(f"/api/notes/vault?drawings=true&since={v['stamp']}").json()["changed"] is False
    page(client, did=d["id"], ink=b"more", base=d["ink_rev"])
    assert client.get(f"/api/notes/vault?drawings=true&since={v['stamp']}").json()["changed"] is True


def test_semester_download(client, new_class):
    k = new_class(client)
    page(client, title="Mechanisms", class_id=k["id"], ink=b"abc")
    page(client, title="Ideas")
    z = zipfile.ZipFile(io.BytesIO(client.get("/api/semester/export.zip?term=Winter 2027").content))
    names = z.namelist()
    inside = next(n for n in names if n.endswith("Biology 210/Handwriting/Mechanisms.pdf"))
    assert z.read(inside) == PDF + b"abc" and any(n.endswith("Notes/Handwriting/Ideas.pdf") for n in names)


def test_after_an_old_backup_is_put_back(client):
    """Backups hold the database only. A row that names a file since replaced opens the newest one there is."""
    d = page(client, ink=b"old")
    db = SessionLocal()
    stored = db.get(models.Drawing, d["id"]).stored
    db.close()
    page(client, did=d["id"], ink=b"new", base=d["ink_rev"])
    db = SessionLocal()
    db.query(models.Drawing).filter_by(id=d["id"]).update({"stored": stored})
    db.commit()
    db.close()
    assert ink_of(client, d) == b"new"


def test_older_database_gets_handwriting(client):
    from sqlalchemy import inspect, text
    from app.database import engine, run_light_migrations
    with engine.begin() as conn:
        conn.execute(text("ALTER TABLE users DROP COLUMN drawings_rev"))
    run_light_migrations()
    assert "drawings_rev" in {c["name"] for c in inspect(engine).get_columns("users")}
    page(client)
    assert client.get("/api/drawings/changes").json()["rev"] == 1


@pytest.fixture
def fake(monkeypatch):
    f = FakeClaude()
    monkeypatch.setattr(summaries, "_client", lambda key: f)
    return f


def test_handwriting_never_reaches_claude(client, new_class, fake):
    """Aaron's rule: no drawing and none of its read text goes to Claude, by any route."""
    term(client)
    k = new_class(client)
    client.put("/api/claude/settings", json={"api_key": KEY})
    rec = make_recording(client, k["id"], date="2027-01-06")
    part = upload_part(client, rec["id"])
    transcribe(client, part["id"], [{"start": 0, "end": 5, "speaker": "A", "text": "Cells are the unit of life."}])
    secret = "zebrafish handwriting"
    ids = []
    for kw in ({"kind": "lecture", "date": "2027-01-06"}, {"title": secret, "date": "2027-01-06"}):
        d = page(client, class_id=k["id"], ink=secret.encode(), **kw)
        client.put(f"/api/drawings/{d['id']}/text", json={"text": secret, "ink_rev": d["ink_rev"]})
        ids.append(d["id"])
    exam = add_exam(client, k["id"], "Midterm", "2027-01-15")
    g = client.get(f"/api/exams/{exam['id']}/guide").json()
    assert not set(ids) & set(g["note_ids"])
    g = client.patch(f"/api/study-guides/{g['id']}", json={"note_ids": ids}).json()  # even if asked for by id
    assert g["note_ids"] == []
    study = client.get(f"/api/classes/{k['id']}/study").json()
    assert "zebrafish" not in json.dumps(study)
    asked = [client.post(f"/api/study-guides/{g['id']}/build", json={"mode": "batch"}),
             client.post(f"/api/classes/{k['id']}/topics", json={}),
             client.post(f"/api/recordings/{rec['id']}/summarize", json={"mode": "batch"})]
    fake.replies.append("ok")
    asked.append(client.post(f"/api/recordings/{rec['id']}/explain", json={"passage": "Cells are the unit of life.", "source": "transcript"}))
    assert [r.status_code for r in asked] == [200] * 4, [r.text for r in asked]
    sent = str(fake.batches_created) + str(fake.created)
    assert len(fake.batches_created) >= 2 and fake.created and "Cells are the unit" in sent
    assert "zebrafish" not in sent


def test_new_paper_with_the_same_ink(client):
    """The PDF shows the paper, so changing it saves a new PDF though nothing was written."""
    d = page(client, ink=b"same")
    did = d["id"]
    r = client.put(f"/api/drawings/{did}", data={"base_rev": str(d["ink_rev"]), "client": "ipad", "paper": "dotted"},
                   files={"ink": ("a", io.BytesIO(b"same")), "pdf": ("a", io.BytesIO(PDF + b"dotted"))}).json()
    assert r["copy"] is None and r["drawing"]["paper"] == "dotted" and r["drawing"]["ink_rev"] > d["ink_rev"]
    assert client.get(f"/api/drawings/{did}/pdf").content == PDF + b"dotted"
    assert page(client, did=did, ink=b"more", base=r["drawing"]["ink_rev"])["paper"] == "dotted"
