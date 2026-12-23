#!/usr/bin/env python3
"""Fill a throwaway local CourseLoad server with a demo student, for checking the
iPhone app's screens in the simulator. Never point it at a real server.

    DATA_DIR=/tmp/cl-data uvicorn app.main:app --port 8765   # in backend/
    python3 ios/tools/seed_demo.py http://127.0.0.1:8765

Signs up (or reuses) the user "demo" with password "demo-pass-1" and adds a term,
five classes, assignments around today, checklists and a few work blocks.
"""
import datetime as dt
import json
import sys
import urllib.error
import urllib.request

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8765").rstrip("/") + "/api"
USER, PASSWORD = "demo", "demo-pass-1"
TOKEN = None


def call(method, path, body=None, ok=(200,)):
    req = urllib.request.Request(BASE + path, method=method, data=None if body is None else json.dumps(body).encode())
    req.add_header("Content-Type", "application/json")
    if TOKEN:
        req.add_header("Authorization", f"Bearer {TOKEN}")
    try:
        with urllib.request.urlopen(req) as r:
            return json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        if e.code in ok:
            return None
        raise SystemExit(f"{method} {path}: {e.code} {e.read().decode()}")


today = dt.date.today()
day = lambda n: (today + dt.timedelta(days=n)).isoformat()

call("POST", "/auth/register", {"username": USER, "name": "Demo Student", "password": PASSWORD}, ok=(400, 403))  # already signed up
TOKEN = call("POST", "/auth/token", {"username": USER, "password": PASSWORD})["token"]

if call("GET", "/classes"):
    print("Already seeded. Delete the DATA_DIR to start over.")
    sys.exit(0)

term = "Winter 2027"
classes = [
    dict(name="Organic Chemistry", class_number="CHEM 2310", professor="Dr. Alvarez", meeting_days="MWF",
         start_time="09:00", end_time="09:50", room="Science 120", color="#B5603E"),
    dict(name="Linear Algebra", class_number="MATH 2270", professor="Prof. Chen", meeting_days="TR",
         start_time="10:45", end_time="12:05", room="JWB 335", color="#2D6E6A"),
    dict(name="Western Civilization", class_number="HIST 1500", professor="Dr. Okafor", meeting_days="MW",
         start_time="13:25", end_time="14:45", room="Carlson 210", color="#85608F"),
    dict(name="Intro to Psychology", class_number="PSY 1010", professor="Dr. Reyes", meeting_days="TR",
         start_time="14:00", end_time="15:20", room="BEH S 115", color="#C4952F"),
    dict(name="Creative Writing", class_number="WRTG 2100", professor="Ms. Patel", meeting_days="F",
         start_time="11:00", end_time="12:50", room="LNCO 1100", color="#4F7088"),
]
ids = {}
for c in classes:
    ids[c["name"]] = call("POST", "/classes", {**c, "term": term})["id"]

call("PUT", f"/terms/{urllib.request.quote(term)}", {
    "start_date": day(-17), "end_date": day(88), "finals_start": day(91), "finals_end": day(95),
    "days_off": [{"start": day(4), "label": "MLK Day"}, {"start": day(46), "end": day(50), "label": "Spring break"}],
})

A = [
    ("Organic Chemistry", "Problem set 4", "homework", -2, "23:59", "done", 100, ["Mechanisms 1-6", "Spectroscopy 7-10"]),
    ("Organic Chemistry", "Lab report: recrystallization", "project", 1, "17:00", "in_progress", 45, ["Data table", "Discussion", "Cite sources"]),
    ("Organic Chemistry", "Midterm 1", "exam", 6, "09:00", "not_started", 0, []),
    ("Organic Chemistry", "Read chapter 7", "reading", 3, "", "not_started", 0, []),
    ("Linear Algebra", "Eigenvalues worksheet", "homework", 0, "23:59", "in_progress", 60, ["1-5", "6-10", "11-14"]),
    ("Linear Algebra", "Quiz 3", "quiz", 2, "10:45", "not_started", 0, []),
    ("Linear Algebra", "Problem set 5", "homework", 7, "23:59", "not_started", 0, []),
    ("Western Civilization", "Response paper: the Republic", "homework", -1, "23:59", "not_started", 0, ["Outline", "Draft", "Edit"]),
    ("Western Civilization", "Read Herodotus, book 1", "reading", 4, "", "not_started", 0, []),
    ("Western Civilization", "Map quiz", "quiz", 9, "13:25", "not_started", 0, []),
    ("Intro to Psychology", "Chapter 3 reading", "reading", 1, "", "done", 100, []),
    ("Intro to Psychology", "Research participation", "other", 12, "", "in_progress", 30, []),
    ("Intro to Psychology", "Exam 1", "exam", 14, "14:00", "not_started", 0, []),
    ("Creative Writing", "Short story draft", "project", 5, "11:00", "in_progress", 20, ["Characters", "First scene", "Ending"]),
    ("Creative Writing", "Workshop comments", "homework", 2, "23:59", "not_started", 0, []),
]
made = {}
for cls, title, kind, due, time, status, progress, subtasks in A:
    a = call("POST", f"/assignments/class/{ids[cls]}", {
        "title": title, "type": kind, "due_date": day(due), "due_time": time, "status": status, "progress": progress,
        "description": "Show all your work. Submit as one PDF." if kind == "homework" else "",
        "points": "20" if kind == "homework" else "",
    })
    made[title] = a["id"]
    for i, s in enumerate(subtasks):
        sub = call("POST", f"/assignments/{a['id']}/subtasks", {"title": s})
        if status == "done" or (status == "in_progress" and i == 0):
            last = sub["subtasks"][-1]
            call("PUT", f"/subtasks/{last['id']}", {"done": True})

call("PUT", f"/assignments/{made['Read chapter 7']}", {"scheduled_date": day(1)})
for start, mins, title in [("15:30", 60, "Lab report: recrystallization"), ("19:00", 45, "Eigenvalues worksheet")]:
    call("POST", "/blocks", {"date": day(0), "start": start, "minutes": mins, "assignment_id": made[title]})
call("POST", "/blocks", {"date": day(0), "start": "12:15", "minutes": 30, "title": "Lunch with study group"})

call("POST", "/templates", {"name": "Weekly problem set", "title": "Problem set", "type": "homework", "due_time": "23:59",
                            "points": "20", "subtasks": [{"title": "Do the problems"}, {"title": "Check answers"}]})
print(f"Seeded {len(classes)} classes and {len(A)} assignments. Sign in as {USER} / {PASSWORD} at {BASE[:-4]}")
