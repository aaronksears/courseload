"""A class's icon, and the syllabus kept with its files."""
import sqlite3

from conftest import make_class


def _body(k, **changes):
    return {**{f: v for f, v in k.items() if f not in ("id", "owner_id")}, **changes}


def test_icon_is_saved_and_older_apps_cannot_clear_it(client):
    k = make_class(client, icon="flask")
    assert k["icon"] == "flask"
    # The website and older apps save the whole class without an icon.
    old = _body(k, name="Chemistry")
    old.pop("icon")
    r = client.put(f"/api/classes/{k['id']}", json=old).json()
    assert (r["name"], r["icon"]) == ("Chemistry", "flask")
    assert client.put(f"/api/classes/{k['id']}", json=_body(r, icon="")).json()["icon"] == ""


def test_icon_must_be_a_plain_short_name(client):
    k = make_class(client)
    assert not k["icon"]
    for bad in ("<b>", "Flask Fill", "x" * 41):
        assert client.put(f"/api/classes/{k['id']}", json=_body(k, icon=bad)).status_code == 422


def test_icon_color_is_separate_from_the_class_color(client):
    k = make_class(client, color="#4F7088", icon_color="#C98E82")
    assert (k["color"], k["icon_color"]) == ("#4F7088", "#C98E82")
    old = _body(k, color="#6B7F3A")
    old.pop("icon_color")
    r = client.put(f"/api/classes/{k['id']}", json=old).json()
    assert (r["color"], r["icon_color"]) == ("#6B7F3A", "#C98E82")
    assert client.put(f"/api/classes/{k['id']}", json=_body(r, icon_color="")).json()["icon_color"] == ""
    for bad in ("red", "#12345", "#12345G", "#1234567"):
        assert client.put(f"/api/classes/{k['id']}", json=_body(k, icon_color=bad)).status_code == 422


def test_syllabus_is_a_kind_of_file(client):
    k = make_class(client)
    up = client.post(f"/api/classes/{k['id']}/materials", data={"kind": "syllabus"},
                     files={"files": ("syllabus.txt", b"Office hours on Monday", "text/plain")})
    assert up.status_code == 200
    m = up.json()[0]
    assert (m["kind"], m["kind_label"], m["lecture_date"]) == ("syllabus", "Syllabus", None)
    assert client.get(f"/api/classes/{k['id']}/study").json()["kinds"]["syllabus"] == "Syllabus"


def test_a_class_lists_its_assignments_files(client, other_client):
    k, other = make_class(client), make_class(client, name="Another")
    for c, name in ((k, "handout.pdf"), (other, "elsewhere.pdf")):
        a = client.post(f"/api/assignments/class/{c['id']}", json={"title": f"Reads {name}", "due_date": "2027-02-01"}).json()
        assert client.post(f"/api/assignments/{a['id']}/files", files={"files": (name, b"%PDF-1.4", "application/pdf")}).status_code == 200
    rows = client.get(f"/api/classes/{k['id']}/files").json()
    assert [(r["file"]["filename"], r["assignment"]) for r in rows] == [("handout.pdf", "Reads handout.pdf")]
    assert other_client.get(f"/api/classes/{k['id']}/files").status_code == 404
