"""Calendar links: reading feeds, repeating events, and keeping the link private."""
import datetime

import pytest

from app import calendars, models, sync
from app.database import SessionLocal

D = datetime.date
LINK = "https://calendar.google.com/calendar/ical/someone/private-abc123/basic.ics"


def ics(*events: str) -> str:
    return "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" + "".join(
        f"BEGIN:VEVENT\r\nUID:u{i}\r\n{e.strip()}\r\nEND:VEVENT\r\n" for i, e in enumerate(events)) + "END:VCALENDAR\r\n"


def dates(text, first=D(2027, 1, 1), last=D(2027, 12, 31)):
    return [(e["start_date"].isoformat(), e["start_time"]) for e in calendars.expand(text, first, last)]


@pytest.fixture
def feed(monkeypatch):
    """What the link answers. Set feed["text"] to change it, or to an exception to make it fail."""
    box = {"text": ics("SUMMARY:Career fair\nDTSTART;VALUE=DATE:20270115\nDTEND;VALUE=DATE:20270116"), "asked": []}

    def get(url, token="", **_):
        box["asked"].append(url)
        if isinstance(box["text"], Exception):
            raise box["text"]
        return box["text"].encode(), {}
    monkeypatch.setattr(calendars, "_http_get", get)
    return box


def test_a_timed_event_is_in_local_time():
    e = calendars.expand(ics("SUMMARY:Devotional\\, spring\nLOCATION:Marriott Center\n"
                             "DTSTART:20270112T180500Z\nDTEND:20270112T190000Z"), D(2027, 1, 1), D(2027, 2, 1))[0]
    assert (e["title"], e["place"]) == ("Devotional, spring", "Marriott Center")
    assert (e["start_date"], e["start_time"], e["end_time"]) == (D(2027, 1, 12), "11:05", "12:00")


def test_all_day_events_end_on_their_last_day():
    e = calendars.expand(ics("SUMMARY:Trip\nDTSTART;VALUE=DATE:20270115\nDTEND;VALUE=DATE:20270118"), D(2027, 1, 17), D(2027, 1, 17))
    assert [(x["start_date"], x["end_date"], x["start_time"]) for x in e] == [(D(2027, 1, 15), D(2027, 1, 17), "")]


def test_a_weekly_event_keeps_its_time_when_the_clocks_change():
    got = dates(ics("SUMMARY:Choir\nDTSTART;TZID=America/Denver:20270307T190000\nDTEND;TZID=America/Denver:20270307T200000\n"
                    "RRULE:FREQ=WEEKLY;COUNT=3"))
    assert got == [("2027-03-07", "19:00"), ("2027-03-14", "19:00"), ("2027-03-21", "19:00")]


def test_repeats_stop_at_until_and_skip_removed_dates():
    got = dates(ics("SUMMARY:Club\nDTSTART;TZID=America/Denver:20270105T170000\n"
                    "RRULE:FREQ=WEEKLY;BYDAY=TU,TH;UNTIL=20270120T000000Z\n"  # 5 PM on the 19th, local
                    "EXDATE;TZID=America/Denver:20270107T170000\nEXDATE;TZID=America/Denver:20270114T170000"))
    assert got == [("2027-01-05", "17:00"), ("2027-01-12", "17:00"), ("2027-01-19", "17:00")]


def test_an_old_yearly_event_still_shows():
    assert dates(ics("SUMMARY:Birthday\nDTSTART;VALUE=DATE:19990820\nRRULE:FREQ=YEARLY")) == [("2027-08-20", "")]


def test_one_moved_and_one_cancelled_date():
    text = ics("SUMMARY:Lab\nDTSTART;TZID=America/Denver:20270104T100000\nRRULE:FREQ=WEEKLY;COUNT=4")
    changed = ("BEGIN:VEVENT\r\nUID:u0\r\nSUMMARY:Lab moved\r\nDTSTART:20270112T210000Z\r\nRECURRENCE-ID:20270111T170000Z\r\nEND:VEVENT\r\n"
               "BEGIN:VEVENT\r\nUID:u0\r\nSTATUS:CANCELLED\r\nDTSTART;TZID=America/Denver:20270118T100000\r\n"
               "RECURRENCE-ID;TZID=America/Denver:20270118T100000\r\nEND:VEVENT\r\n")
    assert dates(text.replace("END:VCALENDAR", changed + "END:VCALENDAR")) == [
        ("2027-01-04", "10:00"), ("2027-01-12", "14:00"), ("2027-01-25", "10:00")]


def test_private_free_and_folded_events():
    e = calendars.expand(ics("SUMMARY:A long na\r\n me\nCLASS:PRIVATE\nTRANSP:TRANSPARENT\nDTSTART;VALUE=DATE:20270115\n"
                             "BEGIN:VALARM\nSUMMARY:Alarm\nEND:VALARM"), D(2027, 1, 1), D(2027, 2, 1))[0]
    assert (e["title"], e["private"], e["busy"]) == ("A long name", True, False)


def test_an_unreadable_event_does_not_hide_the_rest():
    assert dates(ics("SUMMARY:Broken\nDTSTART:soon", "SUMMARY:Odd rule\nDTSTART;VALUE=DATE:20270201\nRRULE:FREQ=SOMETIMES",
                     "SUMMARY:Fine\nDTSTART;VALUE=DATE:20270202")) == [("2027-02-01", ""), ("2027-02-02", "")]


def test_adding_a_calendar_never_shows_the_link(client, feed):
    r = client.post("/api/calendars", json={"url": LINK.replace("https", "webcal"), "name": "Campus", "color": "#2D6296"})
    assert r.status_code == 200, r.text
    assert feed["asked"] == [LINK]
    assert "private-abc123" not in r.text + client.get("/api/calendars").text
    assert [(c["name"], c["shared"], c["error"]) for c in r.json()] == [("Campus", True, "")]
    assert client.post("/api/calendars", json={"url": LINK}).status_code == 409


def test_the_wrong_link_explains_which_one_to_copy(client, feed):
    feed["text"] = "<!doctype html><title>Google Calendar</title>"
    r = client.post("/api/calendars", json={"url": "https://calendar.google.com/calendar/u/0/r"})
    assert r.status_code == 400 and "Secret address in iCal format" in r.json()["detail"]
    assert client.get("/api/calendars").json() == []


def test_a_failed_refresh_keeps_the_events(client, feed):
    today = datetime.datetime.now(sync.APP_TZ).strftime("%Y%m%d")
    feed["text"] = ics(f"SUMMARY:Fair\nDTSTART;VALUE=DATE:{today}")
    assert client.post("/api/calendars", json={"url": LINK}).json()[0]["events"] == 1
    feed["text"] = sync.SyncError("Couldn't reach the calendar.")
    c = client.post("/api/calendars/refresh").json()[0]
    assert (c["events"], c["error"]) == (1, "Couldn't reach the calendar.")
    feed["text"] = ics()
    c = client.post("/api/calendars/refresh").json()[0]
    assert (c["events"], c["error"]) == (0, "")


def test_other_people_cannot_change_or_see_it(client, other_client, feed):
    cid = client.post("/api/calendars", json={"url": LINK}).json()[0]["id"]
    assert other_client.get("/api/calendars").json() == []
    assert other_client.patch(f"/api/calendars/{cid}", json={"name": "x"}).status_code == 404
    assert other_client.delete(f"/api/calendars/{cid}").status_code == 404
    assert client.patch(f"/api/calendars/{cid}", json={"shared": False, "name": " "}).json()[0]["shared"] is False
    assert client.delete(f"/api/calendars/{cid}").json() == []
    db = SessionLocal()
    assert db.query(models.CalendarEvent).filter(models.CalendarEvent.calendar_id == cid).count() == 0
    db.close()


def test_a_private_address_is_refused(client):
    r = client.post("/api/calendars", json={"url": "http://127.0.0.1:8000/basic.ics"})
    assert r.status_code == 400 and "private network" in r.json()["detail"]


def day(n: int) -> datetime.date:
    return datetime.datetime.now(sync.APP_TZ).date() + datetime.timedelta(days=n)


def shown(client, n=21) -> list:
    r = client.get("/api/schedule", params={"view": "week", "start": day(0).isoformat(), "end": day(n).isoformat()})
    assert r.status_code == 200, r.text
    return [e["title"] for d in r.json()["days"] for e in d["events"]]


def test_a_repeating_event_can_be_hidden_and_shown_again(client, other_client, feed):
    mon = day((7 - day(0).weekday()) % 7)
    client.post("/api/classes", json={"name": "Biology 210", "color": "#3F7D58", "meeting_days": "M,W,F",
                                      "start_time": "09:00", "end_time": "09:50"})
    # The class, split in two by a "this and following" change; a monthly one; a one-off; all repeating but the last.
    bio = "SUMMARY:BIO lecture\nDTSTART;TZID=America/Denver:{}T090000\nDTEND;TZID=America/Denver:{}T095000\nRRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT={}"
    later = mon + datetime.timedelta(days=14)
    text = ics(bio.format(*[f"{mon:%Y%m%d}"] * 2, 6), bio.format(*[f"{later:%Y%m%d}"] * 2, 30),
               f"SUMMARY:Rent\nDTSTART;VALUE=DATE:{day(3):%Y%m%d}\nRRULE:FREQ=MONTHLY;COUNT=5",
               f"SUMMARY:Concert\nDTSTART;VALUE=DATE:{day(2):%Y%m%d}")
    feed["text"] = text.replace("UID:u0", "UID:bio@google.com").replace("UID:u1", f"UID:bio_R{later:%Y%m%d}T160000@google.com")
    cid = client.post("/api/calendars", json={"url": LINK}).json()[0]["id"]
    url = f"/api/calendars/{cid}/series"
    got = client.get(url).json()
    assert [(s["title"], s["when"], s["same_as"], s["hidden"]) for s in got] == [
        ("BIO lecture", "Mon, Wed, Fri · 9am to 9:50am", "Biology 210", False),
        ("Rent", f"Next {day(3):%b} {day(3).day}", "", False)]
    assert "BIO lecture" in shown(client)

    got = client.put(url, json={"key": got[0]["key"], "hidden": True}).json()
    assert [s["hidden"] for s in got] == [True, False]
    assert set(shown(client)) == {"Rent", "Concert"}  # both halves are gone, nothing else is
    client.post("/api/calendars/refresh")
    assert "BIO lecture" not in shown(client)
    assert client.get("/api/calendars").json()[0]["hidden"] == 1

    assert client.put(url, json={"key": "made-up", "hidden": True}).status_code == 404
    assert other_client.get(url).status_code == 404
    assert other_client.put(url, json={"key": got[0]["key"], "hidden": False}).status_code == 404

    assert not any(s["hidden"] for s in client.put(url, json={"key": got[0]["key"], "hidden": False}).json())
    assert "BIO lecture" in shown(client)
    client.put(url, json={"key": got[0]["key"], "hidden": True})
    client.delete(f"/api/calendars/{cid}")
    db = SessionLocal()
    assert db.query(models.HiddenSeries).count() == 0
    db.close()


def test_hiding_covers_separate_copies_of_one_date(client, feed):
    """Google can hold one date of a repeating event under an id of its own, so it isn't in the series."""
    d = [f"{day(n):%Y%m%d}" for n in (1, 2, 8, 9)]
    one = "SUMMARY:{}\nDTSTART;TZID=America/Denver:{}T{}00\nDTEND;TZID=America/Denver:{}T{}00"
    text = ics(one.format("NDFS 356", d[2], "1400", d[2], "1515") + "\nRRULE:FREQ=WEEKLY;COUNT=10",
               one.format("NDFS  356 ", d[0], "1400", d[0], "1515"),   # a copy, with an unrelated id
               one.format("NDFS 356 moved", d[1], "1600", d[1], "1700"),  # one date, moved and renamed
               one.format("NDFS 356", d[3], "1900", d[3], "2000"),     # same name at another time: something else
               one.format("Study group", d[0], "1400", d[0], "1515"))
    feed["text"] = text.replace("UID:u0", "UID:abc@google.com").replace("UID:u2", f"UID:abc_{d[1]}T210000Z@google.com")
    cid = client.post("/api/calendars", json={"url": LINK}).json()[0]["id"]
    url = f"/api/calendars/{cid}/series"
    [s] = client.get(url).json()
    assert len(shown(client, 10)) == 5
    client.put(url, json={"key": s["key"], "hidden": True})
    assert sorted(shown(client, 10)) == ["NDFS 356", "Study group"]
    client.put(url, json={"key": s["key"], "hidden": False})
    assert len(shown(client, 10)) == 5
