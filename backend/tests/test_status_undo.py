"""Undoing a status change restores the exact checklist (done_items)."""


def make(client, steps=3):
    c = client.post("/api/classes", json={"name": "Biology"}).json()
    a = client.post(f"/api/assignments/class/{c['id']}", json={"title": "Essay", "type": "homework", "due_date": "2027-01-06"}).json()
    for i in range(steps):
        a = client.post(f"/api/assignments/{a['id']}/subtasks", json={"title": f"Step {i}"}).json()
    return a


def ticks(a):
    return [s["done"] for s in a["subtasks"]]


def test_undo_restores_a_partly_ticked_checklist(client):
    a = make(client)
    first = a["subtasks"][0]["id"]
    before = client.put(f"/api/subtasks/{first}", json={"done": True}).json()
    put = lambda **body: client.put(f"/api/assignments/{a['id']}", json=body).json()  # noqa: E731
    assert ticks(put(status="done")) == [True, True, True]
    assert ticks(put(status="not_started")) == [False, False, False]
    after = put(status=before["status"], progress=before["progress"], done_items=[first])
    assert after == before


def test_items_from_elsewhere_are_ignored(client):
    a, other = make(client), make(client)
    body = {"status": "in_progress", "done_items": [other["subtasks"][0]["id"]]}
    assert ticks(client.put(f"/api/assignments/{a['id']}", json=body).json()) == [False, False, False]
    assert ticks(client.get(f"/api/assignments/{other['id']}").json()) == [False, False, False]


def test_without_a_checklist(client):
    a = make(client, steps=0)
    put = lambda **body: client.put(f"/api/assignments/{a['id']}", json=body).json()  # noqa: E731
    before = put(status="in_progress", progress=40)
    put(status="done", progress=100)
    assert put(status="in_progress", progress=40) == before


def test_reopening_never_stays_at_100(client):
    a = make(client, steps=0)
    put = lambda **body: client.put(f"/api/assignments/{a['id']}", json=body).json()  # noqa: E731
    for again in ("not_started", "in_progress"):
        put(status="done", progress=100)
        after = put(status=again)
        assert (after["status"], after["progress"]) == (again, 0)
    put(status="in_progress", progress=40)
    put(status="done")
    assert put(status="in_progress")["progress"] == 40


def test_reopening_a_finished_checklist_leaves_its_last_step(client):
    a = make(client)
    put = lambda **body: client.put(f"/api/assignments/{a['id']}", json=body).json()  # noqa: E731
    put(status="done")
    after = put(status="in_progress")
    assert (ticks(after), after["progress"]) == ([True, True, False], 67)


def test_old_reopened_assignments_are_repaired(client):
    from sqlalchemy import text
    from app.database import engine, run_light_migrations
    stuck, listed, done = make(client, steps=0), make(client, steps=1), make(client, steps=0)
    client.put(f"/api/assignments/{done['id']}", json={"status": "done", "progress": 100})
    with engine.begin() as conn:
        conn.execute(text("UPDATE assignments SET progress = 100, status = 'not_started' WHERE id = :i"), {"i": stuck["id"]})
        conn.execute(text("UPDATE assignments SET progress = 100, status = 'in_progress' WHERE id = :i"), {"i": listed["id"]})
    run_light_migrations()
    get = lambda a: client.get(f"/api/assignments/{a['id']}").json()["progress"]  # noqa: E731
    assert (get(stuck), get(listed), get(done)) == (0, 100, 100)
