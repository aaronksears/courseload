"""Importing assignments from a spreadsheet, into one class and into several."""
CSV = "title,type,due_date,due_time\nSet 1,homework,2027-01-20,23:59\nNo date,homework,,\n"


def send(client, path, text):
    return client.post(path, files={"file": ("work.csv", text, "text/csv")})


def test_into_one_class(client):
    k = client.post("/api/classes", json={"name": "Biology"}).json()
    r = send(client, f"/api/import/class/{k['id']}/csv", CSV)
    assert r.status_code == 200, r.text
    assert (r.json()["created"], len(r.json()["errors"]), r.json()["classes_created"]) == (1, 1, [])
    assert send(client, f"/api/import/class/{k['id']}/csv", CSV).json()["duplicates_skipped"] == 1


def test_into_every_class_makes_the_new_ones_and_their_note_folders(client):
    r = send(client, "/api/import/csv", "class,title,due_date\nChemistry,Lab 1,2027-01-20\n")
    assert r.status_code == 200, r.text
    assert r.json()["classes_created"] == ["Chemistry"]
    k = next(c for c in client.get("/api/classes").json() if c["name"] == "Chemistry")
    assert k["id"] in [f["class_id"] for f in client.get("/api/notes").json()["folders"]]
