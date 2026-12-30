"""Schedules by day, and what family members can see of each other."""
import datetime
import json

import pytest

from app import digest, models
from app.database import SessionLocal

MON, TUE = "2027-01-11", "2027-01-12"


def uid(c):
    return c.get("/api/auth/me").json()["id"]


@pytest.fixture
def family(client, other_client):
    """Alice's family, with Bob joined. Alice is put in charge directly: only the first account can invite."""
    db = SessionLocal()
    db.add(models.FamilyMember(owner_id=uid(client), member_id=uid(other_client), status="joined"))
    db.commit()
    db.close()
    return client, other_client


def add_event(c, title, start, end=None, times=("", ""), shared=True, event_uid=None, **more):
    db = SessionLocal()
    cal = models.Calendar(owner_id=uid(c), url="x", name="Campus", color="#2D6296", shared=shared)
    db.add(cal)
    db.flush()
    db.add(models.CalendarEvent(calendar_id=cal.id, owner_id=cal.owner_id, uid=event_uid or title, title=title, place="Hall",
                                start_date=datetime.date.fromisoformat(start), end_date=datetime.date.fromisoformat(end or start),
                                start_time=times[0], end_time=times[1], **more))
    db.commit()
    db.close()


@pytest.fixture
def busy(family, new_class):
    """Bob has a class, an assignment, a planned time and an event on Monday."""
    alice, bob = family
    k = new_class(bob, meeting_days="M,W,F", room="140", location="MSB", notes="SECRETNOTE", professor="Dr. Hidden")
    a = bob.post(f"/api/assignments/class/{k['id']}", json={"title": "Lab report", "type": "homework", "due_date": TUE,
                                           "due_time": "23:59", "scheduled_date": MON, "description": "SECRETDESC", "points": "SECRET77"}).json()
    done = bob.post(f"/api/assignments/class/{k['id']}", json={"title": "Old quiz", "type": "quiz", "due_date": MON, "due_time": "08:00"}).json()
    bob.put(f"/api/assignments/{done['id']}", json={"status": "done"})
    bob.post("/api/blocks", json={"date": MON, "assignment_id": a["id"], "start": "14:00", "minutes": 60})
    bob.post("/api/blocks", json={"date": MON, "title": "Gym", "start": "17:00", "minutes": 45})
    add_event(bob, "Career fair", MON, times=("12:00", "13:00"))
    return alice, bob, a


def see(viewer, whose, view="day", start=MON, end=None):
    r = viewer.get("/api/schedule", params={"person": uid(whose), "view": view, "start": start, "end": end or start})
    assert r.status_code == 200, r.text
    return r.json()


def test_nothing_is_shared_until_turned_on(busy):
    alice, bob, _ = busy
    got = see(alice, bob)
    assert got["shares"] == {"classes": False, "week": False, "day": False}
    assert got["classes"] == [] and got["days"] == [{"date": MON, "meetings": [], "events": [], "blocks": [], "work": []}]
    assert [(p["name"], p["me"], p["day"]) for p in alice.get("/api/schedule/people").json()] == [("Alice", True, False), ("Bob", False, False)]


def test_class_schedule_alone_shows_only_classes(busy):
    alice, bob, _ = busy
    bob.put("/api/schedule/sharing", json={"classes": True})
    for view in ("day", "week"):
        got = see(alice, bob, view)
        d = got["days"][0]
        assert [(m["title"], m["start"], m["place"]) for m in d["meetings"]] == [("Biology 210", "10:00", "MSB 140")]
        assert not (d["events"] or d["blocks"] or d["work"])
        assert got["classes"][0]["days"] == "M,W,F"


def test_the_day_and_the_week_are_separate(busy):
    alice, bob, _ = busy
    bob.put("/api/schedule/sharing", json={"day": True})
    day, week = see(alice, bob), see(alice, bob, "week")
    d = day["days"][0]
    assert [b["title"] for b in d["blocks"]] == ["Lab report", "Gym"]
    assert [e["title"] for e in d["events"]] == ["Career fair"] and len(d["meetings"]) == 1
    assert [(w["title"], w["due"]) for w in d["work"]] == [("Lab report", False)]
    assert day["classes"] == []  # the class list is its own switch
    assert week["days"][0]["events"] == [] and week["days"][0]["meetings"] == []
    bob.put("/api/schedule/sharing", json={"day": False, "week": True})
    days = see(alice, bob, "week", MON, TUE)["days"]
    assert [(w["title"], w["due"]) for x in days for w in x["work"]] == [("Lab report", False), ("Lab report", True)]
    assert days[0]["blocks"] == [] and see(alice, bob)["days"][0]["blocks"] == []


def test_private_details_never_leave(busy):
    alice, bob, a = busy
    bob.put("/api/schedule/sharing", json={"classes": True, "week": True, "day": True})
    text = json.dumps([see(alice, bob), see(alice, bob, "week", MON, TUE)])
    for secret in ("SECRETNOTE", "SECRETDESC", "Dr. Hidden", "SECRET77", "Old quiz", "progress", "status", a["id"], a["class_id"]):
        assert secret not in text, secret


def test_calendars_and_events_can_stay_private(family):
    alice, bob = family
    bob.put("/api/schedule/sharing", json={"day": True})
    add_event(bob, "Surprise party", MON, shared=False)
    add_event(bob, "Doctor", MON, times=("09:00", "10:00"), private=True)
    got = see(alice, bob)["days"][0]["events"]
    assert [(e["title"], e["place"], e["start"]) for e in got] == [("Busy", "", "09:00")]
    mine = bob.get("/api/schedule", params={"start": MON}).json()["days"][0]["events"]
    assert {e["title"] for e in mine} == {"Surprise party", "Doctor"}


def test_strangers_and_invited_people_see_nothing(client, other_client):
    params = {"person": uid(client), "start": MON}
    assert other_client.get("/api/schedule", params=params).status_code == 404
    assert client.put("/api/schedule/sharing", json={"day": True}).status_code == 400
    db = SessionLocal()
    db.add(models.FamilyMember(owner_id=uid(client), member_id=uid(other_client), status="invited"))
    db.commit()
    db.close()
    assert other_client.get("/api/schedule", params=params).status_code == 404
    assert len(client.get("/api/schedule/people").json()) == 1


def test_leaving_the_family_stops_sharing(busy):
    alice, bob, _ = busy
    for c in (alice, bob):
        assert c.put("/api/schedule/sharing", json={"day": True, "week": True, "classes": True}).status_code == 200
    bob_id = uid(bob)
    row = bob.get("/api/family").json()["membership"]["id"]
    assert bob.delete(f"/api/family/members/{row}").status_code == 200
    assert alice.get("/api/schedule", params={"person": bob_id, "start": MON}).status_code == 404
    for c in (alice, bob):
        me = c.get("/api/schedule/people").json()
        assert len(me) == 1 and not (me[0]["day"] or me[0]["week"] or me[0]["classes"])


def test_an_event_past_midnight_is_on_both_days(client):
    add_event(client, "Late show", MON, TUE, ("22:00", "01:00"))
    add_event(client, "Dance", MON, TUE, ("20:00", "00:00"))
    days = client.get("/api/schedule", params={"start": MON, "end": TUE}).json()["days"]
    assert [(e["title"], e["start"], e["end"]) for e in days[0]["events"]] == [("Dance", "20:00", "24:00"), ("Late show", "22:00", "24:00")]
    assert [(e["title"], e["start"], e["end"]) for e in days[1]["events"]] == [("Late show", "00:00", "01:00")]
    only = client.get("/api/schedule", params={"start": TUE}).json()["days"][0]["events"]
    assert [e["title"] for e in only] == ["Late show"]


def test_classes_skip_days_off(client, new_class):
    new_class(client, meeting_days="M")
    client.put("/api/terms/Winter%202027", json={"start_date": "2027-01-04", "end_date": "2027-04-20",
                                                "days_off": [{"start": "2027-01-18", "end": "2027-01-18", "label": "MLK"}]})
    days = client.get("/api/schedule", params={"start": "2026-12-28", "end": "2027-01-18"}).json()["days"]
    assert [d["date"] for d in days if d["meetings"]] == ["2027-01-04", "2027-01-11"]


def test_the_range_is_limited(client):
    assert client.get("/api/schedule", params={"start": MON, "end": "2027-12-31"}).status_code == 400
    assert client.get("/api/schedule", params={"start": TUE, "end": MON}).status_code == 400


def test_the_digest_lists_todays_events(client):
    add_event(client, "Career fair", MON, times=("12:00", "13:00"))
    db = SessionLocal()
    got = digest.build(db, db.get(models.User, uid(client)), datetime.date.fromisoformat(MON))
    db.close()
    assert "Calendar: Career fair 12pm" in got["body"]
    assert [s["label"] for s in got["sections"]] == ["On your calendar"]


def test_a_hidden_event_is_gone_from_every_calendar_and_from_both(family):
    alice, bob = family
    bob.put("/api/schedule/sharing", json={"day": True, "week": True})
    alice.put("/api/schedule/sharing", json={"day": True, "week": True})
    for who in (alice, alice, bob):  # Alice was invited in two of her calendars; Bob has it too
        add_event(who, "Bio lecture", MON, times=("09:00", "09:50"), event_uid="bio@google.com")
        add_event(who, "Bio lecture", "2027-01-20", times=("09:00", "09:50"), event_uid="bio_R20270119T160000@google.com")
    titles = lambda viewer, whose, view="week": [e["title"] for e in see(viewer, whose, view)["days"][0]["events"]]  # noqa: E731
    assert len(titles(alice, alice)) == 2 and len(titles(alice, bob)) == 1
    first, second = [c["id"] for c in alice.get("/api/calendars").json() if c["events"]][:2]
    db = SessionLocal()
    db.add(models.HiddenSeries(calendar_id=first, series="bio@google.com"))
    db.commit()
    db.close()
    assert titles(alice, alice) == titles(alice, alice, "day") == titles(alice, bob) == []
    assert titles(bob, alice) == []        # Alice hid it, so Bob doesn't see it on hers
    assert len(titles(bob, bob)) == 1      # his own is untouched
    r = alice.put(f"/api/calendars/{second}/series", json={"key": "bio@google.com", "hidden": False})
    assert r.status_code == 200 and len(titles(alice, alice)) == 2
