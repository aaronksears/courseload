"""Notes: one per lecture, kept in step with the schedule, and never losing what's written."""
import datetime
import json
import threading
import uuid

import pytest

from app import digest, models, notes
from app.database import SessionLocal
from test_study_guides import add_exam, lecture


@pytest.fixture(autouse=True)
def december(monkeypatch):
    """Winter 2027 hasn't started or ended."""
    monkeypatch.setattr(digest, "local_now", lambda: datetime.datetime(2026, 12, 23, 12, 0))


def term(c, name="Winter 2027", start="2027-01-06", end="2027-01-20", **more):
    r = c.put(f"/api/terms/{name}", json={"start_date": start, "end_date": end, **more})
    assert r.status_code == 200, r.text


def listed(c, **params):
    return c.get("/api/notes", params=params).json()["notes"]


def dates(c, **params):
    return [str(n["date"])[5:] for n in listed(c, **params) if n["kind"] == "lecture"]


def write(c, n, body, base=None, client="web", **more):
    r = c.patch(f"/api/notes/{n['id']}", json={"body": body, "base_rev": n["body_rev"] if base is None else base, "client": client, **more})
    assert r.status_code == 200, r.text
    return r.json()


def paths(c):
    folders = {f["id"]: f["path"] for f in c.get("/api/notes").json()["folders"]}
    return sorted(f"{folders[n['folder_id']]}/{n['path']}" for n in listed(c))


def on(c, date):
    return next(n for n in listed(c) if n["date"] == date and n["kind"] == "lecture")


def test_a_class_gets_a_blank_note_per_meeting(client, new_class):
    term(client, days_off=[{"start": "2027-01-18", "label": "MLK Day"}])
    k = new_class(client)
    got = listed(client, class_id=k["id"])
    assert dates(client) == ["01-06", "01-08", "01-11", "01-13", "01-15", "01-20"]
    assert [n["number"] for n in got] == [1, 2, 3, 4, 5, 6]
    assert not any(n["written"] for n in got) and all(n["scheduled"] for n in got)
    assert paths(client)[0] == "Winter 2027/Biology 210/Lecture notes/2027-01-06 Biology 210.md"


def test_dates_set_after_the_class_and_meeting_days_changed(client, new_class):
    k = new_class(client)
    assert dates(client) == []
    term(client)
    assert len(dates(client)) == 7
    client.put(f"/api/classes/{k['id']}", json={"name": "Biology 210", "term": "Winter 2027", "meeting_days": "T,Th"})
    assert dates(client) == ["01-07", "01-12", "01-14", "01-19"]


def test_changed_dates_move_blank_notes_and_keep_written_ones(client, new_class):
    term(client)
    new_class(client)
    write(client, on(client, "2027-01-06"), "Cells are the unit of life.")
    term(client, start="2027-01-11", end="2027-01-22")
    assert dates(client) == ["01-06", "01-11", "01-13", "01-15", "01-18", "01-20", "01-22"]
    kept = on(client, "2027-01-06")
    assert kept["written"] and not kept["scheduled"] and kept["number"] is None
    assert client.get(f"/api/notes/{kept['id']}").json()["body"] == "Cells are the unit of life."
    assert on(client, "2027-01-11")["number"] == 1
    # and back again: the same notes return, with no doubles
    term(client)
    assert dates(client) == ["01-06", "01-08", "01-11", "01-13", "01-15", "01-18", "01-20"]
    assert on(client, "2027-01-06")["number"] == 1


def test_a_lecture_note_you_deleted_or_renamed_stays_that_way(client, new_class):
    term(client)
    new_class(client)
    client.delete(f"/api/notes/{on(client, '2027-01-08')['id']}")
    n = on(client, "2027-01-11")
    client.patch(f"/api/notes/{n['id']}", json={"title": "Photosynthesis lab"})
    term(client, end="2027-01-15")
    term(client)
    assert "01-08" not in dates(client)
    assert on(client, "2027-01-11")["title"] == "Photosynthesis lab"
    # Even blank, a note you renamed isn't cleared away by a new day off.
    term(client, days_off=[{"start": "2027-01-11"}])
    assert on(client, "2027-01-11")["title"] == "Photosynthesis lab"


def test_finished_and_archived_semesters_get_no_new_notes(client, new_class):
    term(client, "Fall 2026", "2026-09-02", "2026-12-10")
    new_class(client, name="History", term="Fall 2026")
    term(client)
    k = new_class(client, archived=True)
    assert listed(client) == []
    client.put(f"/api/classes/{k['id']}", json={"name": "Biology 210", "term": "Winter 2027", "meeting_days": "MWF", "archived": False})
    assert len(listed(client)) == 7
    client.post("/api/classes/archive-term", json={"term": "Winter 2027"})
    assert len(listed(client)) == 7


def test_a_mistyped_year_makes_no_notes(client, new_class):
    term(client, end="2072-01-20")
    new_class(client)
    assert listed(client) == []


def test_class_rename_and_move(client, new_class):
    term(client)
    k = new_class(client)
    write(client, on(client, "2027-01-06"), "Written")
    folder = next(f for f in client.get("/api/notes").json()["folders"] if f["kind"] == "class")
    client.put(f"/api/classes/{k['id']}", json={"name": "Bio: Cells", "term": "Winter 2027", "meeting_days": "MWF"})
    after = next(f for f in client.get("/api/notes").json()["folders"] if f["kind"] == "class")
    assert (after["id"], after["path"]) == (folder["id"], "Winter 2027/Bio Cells")
    # Written notes keep their file name, so links to them keep working.
    assert paths(client)[:2] == ["Winter 2027/Bio Cells/Lecture notes/2027-01-06 Biology 210.md",
                                 "Winter 2027/Bio Cells/Lecture notes/2027-01-08 Bio Cells.md"]
    client.put(f"/api/classes/{k['id']}", json={"name": "Bio: Cells", "term": "Spring 2027", "meeting_days": "MWF"})
    after = next(f for f in client.get("/api/notes").json()["folders"] if f["kind"] == "class")
    assert (after["id"], after["path"]) == (folder["id"], "Spring 2027/Bio Cells")
    assert dates(client) == ["01-06"]  # no dates for that semester yet


def test_semester_renamed_and_merged(client, new_class):
    term(client)
    new_class(client)
    client.post("/api/notes", json={"title": "Books", "term": "Winter 2027", "body": "one"})
    client.put("/api/terms/Winter 2027", json={"name": "W27"})
    assert {p.split("/")[0] for p in paths(client)} == {"W27"} and len(paths(client)) == 8
    client.post("/api/notes", json={"title": "Books", "term": "Other", "body": "two"})
    client.put("/api/terms/W27", json={"name": "Other", "merge": True})
    got = paths(client)
    assert {p.split("/")[0] for p in got} == {"Other"} and len(got) == 9
    assert "Other/General/Books.md" in got and "Other/General/Books (2).md" in got
    assert [f["path"] for f in client.get("/api/notes").json()["folders"]] == ["Other", "Other/Biology 210"]


def test_class_deleted(client, new_class):
    term(client)
    k = new_class(client)
    write(client, on(client, "2027-01-06"), "Keep me")
    gone = client.post("/api/notes", json={"class_id": k["id"], "title": "Old", "body": "text"}).json()["note"]
    client.delete(f"/api/notes/{gone['id']}")
    client.delete(f"/api/classes/{k['id']}")
    assert paths(client) == ["Winter 2027/General/Biology 210/Lecture notes/2027-01-06 Biology 210.md"]
    assert client.post(f"/api/notes/{gone['id']}/restore").status_code == 200
    assert "Winter 2027/General/Biology 210/Old.md" in paths(client)


def test_same_names_get_their_own_folders(client, new_class):
    a, b = new_class(client, name="General"), new_class(client, name="general")
    new_class(client, name="CourseLoad", term="CourseLoad")
    got = [f["path"] for f in client.get("/api/notes").json()["folders"] if f["kind"] == "class"]
    assert sorted(got) == ["CourseLoad (2)/CourseLoad (2)", "Winter 2027/General (2)", "Winter 2027/general (3)"]


def test_one_off_notes(client, new_class):
    term(client)
    k = new_class(client)
    n = client.post("/api/notes", json={"class_id": k["id"], "title": "Exam 1: ideas?", "body": "# Plan\n\nRead **ch 3**"}).json()["note"]
    assert (n["title"], n["path"], n["kind"], str(n["date"])) == ("Exam 1 ideas", "Exam 1 ideas.md", "note", "2026-12-23")
    assert (n["preview"], n["words"]) == ("Plan Read ch 3", 5)
    again = client.post("/api/notes", json={"class_id": k["id"], "title": "Exam 1 ideas"}).json()["note"]
    assert again["path"] == "Exam 1 ideas (2).md"
    loose = client.post("/api/notes", json={"title": "Reading list"}).json()["note"]
    assert (loose["path"], loose["term"], loose["class_id"]) == ("General/Reading list.md", "Winter 2027", None)
    moved = client.patch(f"/api/notes/{loose['id']}", json={"class_id": k["id"]}).json()["note"]
    assert (moved["path"], moved["class_id"]) == ("Reading list.md", k["id"])
    back = client.patch(f"/api/notes/{loose['id']}", json={"class_id": None, "term": "Winter 2027"}).json()["note"]
    assert (back["path"], back["class_id"]) == ("General/Reading list.md", None)


# ---------- both sides at once ----------

def test_a_clash_keeps_both(client, new_class):
    term(client)
    new_class(client)
    n = on(client, "2027-01-06")
    write(client, n, "from the phone", client="phone")
    r = write(client, n, "from Obsidian", client="mac")
    assert r["note"]["body"] == "from the phone"
    assert (r["copy"]["body"], r["copy"]["title"]) == ("from Obsidian", "2027-01-06 Biology 210 (other copy)")
    # The same save sent again doesn't make a third.
    assert write(client, n, "from Obsidian", client="mac")["copy"]["id"] == r["copy"]["id"]
    assert len(listed(client)) == 8


def test_a_lost_answer_isnt_a_clash(client, new_class):
    term(client)
    new_class(client)
    n = on(client, "2027-01-06")
    write(client, n, "abc", client="phone")
    r = write(client, n, "abcd", client="phone")  # never heard back about "abc"
    assert r["copy"] is None and r["note"]["body"] == "abcd"


def test_renaming_and_editing_dont_clash(client, new_class):
    k = new_class(client)
    n = client.post("/api/notes", json={"class_id": k["id"], "title": "Ideas", "body": "one"}).json()["note"]
    client.patch(f"/api/notes/{n['id']}", json={"title": "Better ideas"})
    r = write(client, n, "two", client="mac")
    assert r["copy"] is None and (r["note"]["title"], r["note"]["body"]) == ("Better ideas", "two")


def test_writing_beats_deleting(client, new_class):
    k = new_class(client)
    n = client.post("/api/notes", json={"class_id": k["id"], "title": "Ideas", "body": "one"}).json()["note"]
    client.delete(f"/api/notes/{n['id']}")
    r = write(client, n, "one more", client="mac")
    assert r["note"]["deleted_at"] is None and r["note"]["body"] == "one more"
    # and a delete that hadn't seen the new text doesn't happen
    assert client.delete(f"/api/notes/{n['id']}", params={"base_rev": n["body_rev"]}).status_code == 409
    assert client.get(f"/api/notes/{n['id']}").json()["deleted_at"] is None


def test_two_saves_at_the_same_moment(client, new_class):
    k = new_class(client)
    n = client.post("/api/notes", json={"class_id": k["id"], "title": "Ideas", "body": "start"}).json()["note"]
    go = threading.Barrier(4)

    def save(i):
        go.wait()
        write(client, n, f"version {i}", client=f"c{i}")

    threads = [threading.Thread(target=save, args=(i,)) for i in range(4)]
    [t.start() for t in threads], [t.join() for t in threads]
    bodies = {client.get(f"/api/notes/{x['id']}").json()["body"] for x in listed(client)}
    assert bodies == {f"version {i}" for i in range(4)}


def test_deleted_notes_come_back_for_30_days(client, new_class):
    k = new_class(client)
    n = client.post("/api/notes", json={"class_id": k["id"], "title": "Ideas", "body": "one"}).json()["note"]
    client.post("/api/notes", json={"class_id": k["id"], "title": "Other", "body": "x"})
    client.delete(f"/api/notes/{n['id']}")
    assert [x["title"] for x in listed(client, deleted=True)] == ["Ideas"]
    client.post("/api/notes", json={"class_id": k["id"], "title": "Ideas", "body": "new"})
    assert client.post(f"/api/notes/{n['id']}/restore").json()["note"]["title"] == "Ideas (2)"
    client.delete(f"/api/notes/{n['id']}")
    db = SessionLocal()
    db.get(models.Note, n["id"]).deleted_at = datetime.datetime.utcnow() - datetime.timedelta(days=31)
    db.commit()
    notes.purge(db)
    assert db.get(models.Note, n["id"]).body == ""
    db.close()
    assert listed(client, deleted=True) == []


# ---------- the Mac ----------

def folder_of(c, kind):
    return next(f["id"] for f in c.get("/api/notes").json()["folders"] if f["kind"] == kind)


def test_the_change_feed(client, new_class):
    term(client)
    new_class(client)
    first = client.get("/api/notes/changes").json()
    assert first["full"] and len(first["notes"]) == 7 and first["notes"][0]["body"] == ""
    assert client.get("/api/notes/changes", params={"since": first["rev"]}).json()["notes"] == []
    n = on(client, "2027-01-06")
    write(client, n, "hello")
    client.delete(f"/api/notes/{on(client, '2027-01-08')['id']}")
    got = client.get("/api/notes/changes", params={"since": first["rev"]}).json()
    assert [(x["body"], bool(x["deleted_at"])) for x in got["notes"]] == [("hello", False), ("", True)]
    # A restored backup is behind the device: it's told so, and gets everything, deletions included.
    reset = client.get("/api/notes/changes", params={"since": 9999}).json()
    assert reset["reset"] and len(reset["notes"]) == 7 and any(x["deleted_at"] for x in reset["notes"])


def test_files_from_the_mac(client, new_class):
    term(client)
    k = new_class(client)
    cls, top = folder_of(client, "class"), folder_of(client, "term")

    def add(folder, path, body="text"):
        return client.post("/api/notes", json={"folder_id": folder, "path": path, "body": body, "client": "mac"})

    n = add(cls, "Labs/What now?.md").json()["note"]
    assert (n["path"], n["class_id"], n["title"]) == ("Labs/What now?.md", k["id"], "What now?")
    assert add(cls, "Labs/What now?.md").json()["note"]["id"] == n["id"]  # sent twice
    assert add(cls, "labs/what now?.md", "different").json()["copy"]["path"] == "Labs/What now? (other copy).md"
    assert add(top, "Loose.md").json()["note"]["class_id"] is None
    # A file for a lecture that has a blank note fills it in.
    filled = add(cls, "Lecture notes/2027-01-06 Biology 210.md", "typed").json()
    assert filled["copy"] is None and filled["note"]["id"] == on(client, "2027-01-06")["id"]
    second = add(cls, "Lecture notes/2027-01-06 Biology 210.md", "another file").json()
    assert (second["note"]["body"], second["copy"]["body"]) == ("typed", "another file")
    moved = client.patch(f"/api/notes/{n['id']}", json={"folder_id": top, "path": "General/What now?.md"}).json()["note"]
    assert (moved["class_id"], moved["path"]) == (None, "General/What now?.md")


@pytest.mark.parametrize("path", ["../x.md", "a/../x.md", "/x.md", ".obsidian/x.md", "a//x.md", "x.txt", ".md", "x\x00.md",
                                  "a\\b.md", "CourseLoad/x.md", "courseload/Topics/x.md", "n" * 300 + ".md"])
def test_paths_that_could_leave_the_folder_are_refused(client, new_class, path):
    new_class(client)
    r = client.post("/api/notes", json={"folder_id": folder_of(client, "class"), "path": path, "body": "x"})
    assert r.status_code == 400
    assert not any(n["written"] for n in listed(client))


def test_a_class_folder_isnt_a_semester_note(client, new_class):
    new_class(client)
    assert client.post("/api/notes", json={"folder_id": folder_of(client, "term"), "path": "biology 210/x.md"}).status_code == 400


def test_a_note_made_on_a_phone_and_sent_twice(client, new_class):
    k = new_class(client)
    body = {"id": str(uuid.uuid4()), "class_id": k["id"], "title": "Quick", "body": "a", "client": "phone"}
    client.post("/api/notes", json=body)
    r = client.post("/api/notes", json={**body, "body": "ab"}).json()
    assert r["note"]["body"] == "ab" and r["copy"] is None and len(listed(client)) == 1
    assert client.post("/api/notes", json={**body, "id": "../x"}).status_code == 400


def test_a_note_can_be_up_to_1_mb(client, new_class):
    k = new_class(client)
    assert client.post("/api/notes", json={"class_id": k["id"], "title": "Big", "body": "x" * (1024 * 1024 + 1)}).status_code == 400


def test_the_generated_notes_sit_in_the_class_folder(client, new_class):
    term(client)
    k = new_class(client)
    lecture(client, k["id"], "2027-01-06", "Cells")
    old = client.get("/api/obsidian/sync").json()["files"]
    assert all(p.startswith("CourseLoad/Biology 210/") for p in old) and "My" not in "".join(old.values())
    got = client.get("/api/notes/vault").json()
    files = got["folders"][folder_of(client, "class")]
    assert set(files) == {"CourseLoad/Biology 210.md", "CourseLoad/Lectures/2027-01-06 Cells.md"}
    link = "[[Winter 2027/Biology 210/Lecture notes/2027-01-06 Biology 210|2027-01-06 Biology 210]]"
    assert f"My notes: {link}" in files["CourseLoad/Lectures/2027-01-06 Cells.md"]
    assert f"- Lecture 1: {link}" in files["CourseLoad/Biology 210.md"]
    assert client.get("/api/notes/vault", params={"since": got["stamp"]}).json()["changed"] is False


# ---------- privacy, search, download, study guides ----------

def test_notes_are_private(client, other_client, new_class):
    k = new_class(client)
    n = client.post("/api/notes", json={"class_id": k["id"], "title": "Mine", "body": "secret"}).json()["note"]
    db = SessionLocal()
    ids = [c.get("/api/auth/me").json()["id"] for c in (client, other_client)]
    db.add(models.FamilyMember(owner_id=ids[0], member_id=ids[1], status="joined"))
    db.commit()
    db.close()
    c, url = other_client, f"/api/notes/{n['id']}"
    assert listed(c) == [] and c.get("/api/notes/changes").json()["notes"] == []
    assert c.get("/api/search", params={"q": "secret"}).json()["notes"] == []
    assert [c.get(url).status_code, c.patch(url, json={"body": "x", "base_rev": 0}).status_code, c.delete(url).status_code,
            c.post(url + "/restore").status_code] == [404] * 4
    assert c.post("/api/notes", json={"id": n["id"], "body": "x"}).status_code == 400
    assert c.post("/api/notes", json={"folder_id": n["folder_id"], "path": "x.md"}).status_code == 400
    assert c.post("/api/notes", json={"class_id": k["id"], "title": "x"}).status_code == 400
    assert c.post("/api/notes/lecture", json={"class_id": k["id"], "date": "2027-01-06"}).status_code == 404
    assert client.get(url).json()["body"] == "secret"


def test_search_and_semester_download(client, new_class):
    import io
    import zipfile
    k = new_class(client)
    client.post("/api/notes", json={"class_id": k["id"], "title": "Labs", "body": "Osmosis is 100% on the test"})
    client.post("/api/notes", json={"title": "Books", "term": "Winter 2027", "body": "Campbell"})
    assert [n["title"] for n in client.get("/api/search", params={"q": "test osmosis"}).json()["notes"]] == ["Labs"]
    assert client.get("/api/search", params={"q": "100%"}).json()["notes"][0]["snippet"] == "Osmosis is 100% on the test"
    assert client.get("/api/search", params={"q": "1%0"}).json()["notes"] == []
    z = zipfile.ZipFile(io.BytesIO(client.get("/api/semester/export.zip", params={"term": "Winter 2027"}).content))
    names = [n.split("/", 1)[1] for n in z.namelist()]
    assert "Biology 210/Notes/Labs.md" in names and "Notes/General/Books.md" in names


def test_highlight_colors_stay_out_of_the_way(client, new_class):
    """The tag that gives a highlight its color is kept in the note, but not in previews, search or Claude's copy."""
    from app import notes
    body = 'The <mark style="background: #BBFABBA6;">**mitochondria**</mark> makes ==ATP=='
    new_class(client)
    n = client.post("/api/notes", json={"title": "Cells", "body": body}).json()["note"]
    assert n["body"] == body and n["preview"] == "The mitochondria makes ATP"
    assert notes.plain(body) == "The ==**mitochondria**== makes ==ATP=="
    found = lambda q: [(x["title"], x["snippet"]) for x in client.get("/api/search", params={"q": q}).json()["notes"]]
    assert found("mitochondria atp") == [("Cells", "The mitochondria makes ATP")]
    assert found("cells") and found("background") == [] and found("mark") == []


def test_study_guide_notes(client, new_class):
    from app import study_guides
    term(client, end="2027-02-26")
    k = new_class(client)
    first = add_exam(client, k["id"], "Midterm 1", "2027-01-20")
    second = add_exam(client, k["id"], "Midterm 2", "2027-02-17")
    write(client, on(client, "2027-01-08"), "---\ntags: [bio]\n---\nOsmosis moves water")
    later = write(client, on(client, "2027-02-03"), "Meiosis makes gametes")["note"]
    assert [n["words"] for n in client.get(f"/api/classes/{k['id']}/study").json()["notes"]] == [3, 3]  # blank ones aren't offered
    g1 = client.get(f"/api/exams/{first['id']}/guide").json()
    g2 = client.get(f"/api/exams/{second['id']}/guide").json()
    assert g1["note_ids"] == [on(client, "2027-01-08")["id"]] and g2["note_ids"] == [later["id"]]

    db = SessionLocal()
    g = db.get(models.StudyGuide, g1["id"])
    user = db.get(models.User, g.owner_id)
    # An app that doesn't know about notes never picked them, so they aren't sent without being shown.
    with pytest.raises(study_guides.GuideError):
        study_guides.build_prompt(g, user, db)
    before = client.get(f"/api/study-guides/{g1['id']}/estimate").json()
    client.patch(f"/api/study-guides/{g1['id']}", json={"note_ids": g1["note_ids"]})
    after = client.get(f"/api/study-guides/{g1['id']}/estimate").json()
    assert before["note_words"] == 0 and after["note_words"] == 3 and after["input_tokens"] > before["input_tokens"]
    db.expire_all()
    prompt, _ = study_guides.build_prompt(g, user, db)
    assert '<note name="2027-01-08 Biology 210" date="2027-01-08">\nOsmosis moves water\n</note>' in prompt
    assert "tags" not in prompt and "Meiosis" not in prompt and "<lectures>" not in prompt
    db.close()
    client.patch(f"/api/study-guides/{g1['id']}", json={"note_ids": []})
    assert client.get(f"/api/study-guides/{g1['id']}").status_code in (200, 405)
    assert client.get(f"/api/exams/{first['id']}/guide").json()["note_ids"] == []


def test_opening_the_note_for_an_extra_session(client, new_class):
    term(client)
    k = new_class(client)
    a = client.post("/api/notes/lecture", json={"class_id": k["id"], "date": "2027-01-09"}).json()["note"]
    b = client.post("/api/notes/lecture", json={"class_id": k["id"], "date": "2027-01-09"}).json()["note"]
    assert a["id"] == b["id"] and a["scheduled"] is False
    assert client.post("/api/notes/lecture", json={"class_id": k["id"], "date": "2027-01-06"}).json()["note"]["number"] == 1
