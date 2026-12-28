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
