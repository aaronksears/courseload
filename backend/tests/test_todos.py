"""The to-do list: basic changes, and that nobody else can see it."""
import datetime

from app import models, schedule
from app.database import SessionLocal


def add(client, **body):
    r = client.post("/api/todos", json={"title": "Renew registration", **body})
    assert r.status_code == 200, r.text
    return r.json()


def test_add_change_and_delete(client):
    t = add(client, title="  Call   dentist ")
    assert (t["title"], t["date"], t["status"]) == ("Call dentist", None, "not_started")
    put = lambda **body: client.put(f"/api/todos/{t['id']}", json=body)  # noqa: E731
    assert put(date="2027-01-06").json()["date"] == "2027-01-06"
    changed = put(status="in_progress").json()
    assert (changed["title"], changed["date"], changed["status"]) == ("Call dentist", "2027-01-06", "in_progress")
    assert put(date=None).json()["date"] is None
    assert client.get("/api/todos").json() == [{**changed, "date": None}]
    assert client.delete(f"/api/todos/{t['id']}").status_code == 200
    assert client.get("/api/todos").json() == []


def test_empty_titles_and_unknown_statuses_are_refused(client):
    t = add(client)
    assert client.post("/api/todos", json={"title": "  "}).status_code == 422
    assert client.put(f"/api/todos/{t['id']}", json={"title": ""}).status_code == 422
    assert client.put(f"/api/todos/{t['id']}", json={"status": "later"}).status_code == 422
    assert client.put(f"/api/todos/{t['id']}", json={"status": None}).status_code == 422
    assert client.get("/api/todos").json() == [t]


def test_private_to_each_person(client, other_client):
    t = add(client)
    assert other_client.get("/api/todos").json() == []
    assert other_client.put(f"/api/todos/{t['id']}", json={"status": "done"}).status_code == 404
    assert other_client.delete(f"/api/todos/{t['id']}").status_code == 404
    assert client.get("/api/todos").json() == [t]


def test_never_in_a_shared_schedule(client):
    add(client, title="Secret gift", date="2027-01-06")
    db = SessionLocal()
    try:
        user = db.get(models.User, client.get("/api/auth/me").json()["id"])
        user.share_classes = user.share_week = user.share_day = True
        day = datetime.date(2027, 1, 6)
        for view in schedule.VIEWS:
            assert "Secret gift" not in str(schedule.build(db, user, view, day, day, mine=False))
    finally:
        db.close()
