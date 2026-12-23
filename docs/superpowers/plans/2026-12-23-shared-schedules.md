# Shared Schedules and Google Calendar Implementation Plan

**Goal:** family members can see each other's classes, week and day, and Google Calendar events appear in the planner.

**Architecture:** `calendars.py` fetches iCal links and stores expanded events. `schedule.py` builds one person's
schedule by day, applying that person's sharing switches in one place. Web and iPhone render what it returns.

**Tech Stack:** FastAPI, SQLAlchemy, python-dateutil (new, for repeat rules), React, SwiftUI.

**Spec:** `docs/superpowers/specs/2026-12-23-shared-schedules-design.md`

## Global Constraints

- Sharing is off by default; leaving the family turns it off.
- Never send a calendar link to a browser, or another person's notes, points, progress, descriptions or ids.
- Calendar requests go through `netguard` (public addresses only).
- Refresh every 30 minutes; events kept from 90 days back to 400 ahead; free times are 30+ minutes from 8 AM to 10 PM.
- Tests never use the network or the real database. No emojis; plain wording.

## Review Focus

- A weekly event across a daylight saving change stays at the same local time (Task 1).
- One moved or cancelled date in a repeating event replaces or drops only that date (Task 1).
- Pasting the calendar's normal web address explains which link to copy (Task 1).
- Someone outside the family, or invited but not joined, gets 404 for a schedule (Task 2).
- An event past midnight shows on both days (Task 2).

### Task 1: Calendars on the server

**Files:** create `backend/app/calendars.py`, `backend/app/routers/calendars.py`, `backend/tests/test_calendars.py`;
modify `models.py`, `sync.py` (`_http_get`: size limit), `main.py` (loop, router), `requirements.txt`, `tests/conftest.py`.

**Produces:** `models.Calendar(owner_id, name, url, color, shared, last_synced_at, last_status)`,
`models.CalendarEvent(calendar_id, owner_id, uid, title, place, start_date, start_time, end_date, end_time, private, busy)`
(all-day: empty times, `end_date` inclusive); `calendars.expand(text, first, last) -> list[dict]`,
`calendars.refresh(db, cal) -> bool`, `calendars.refresh_all(db)`; `/api/calendars` GET, POST, PATCH, DELETE, POST `/refresh`.

- [ ] Tests: timed, all-day, multi-day, weekly with UNTIL/COUNT/EXDATE (two lines), daylight saving, moved and
  cancelled dates, private and free events, wrong link, failed refresh keeps events, link never returned, other people's calendars 404
- [ ] Implement, run, commit

### Task 2: Schedule and sharing on the server

**Files:** create `backend/app/schedule.py`, `backend/app/routers/schedule.py`, `backend/tests/test_schedule.py`;
modify `models.py` and `database.py` (`users.share_classes/share_week/share_day`), `family.py` (`people`, `end`), `digest.py`.

**Consumes:** Task 1 models. **Produces:**
`GET /api/schedule/people -> [{id, name, me, classes, week, day}]`, `PUT /api/schedule/sharing {classes?, week?, day?}`,
`GET /api/schedule?view=day|week&start&end&person= -> {person, shares, classes, days: [{date, meetings, events, blocks, work}]}`.

- [ ] Tests: off by default, each switch alone, no private fields in the reply, outsiders and invited people 404,
  leaving turns sharing off, unshared calendar hidden, private event is "Busy", event past midnight, days off, digest lists today's events
- [ ] Implement, run, commit

### Task 3: Website

**Files:** create `lib/schedule.js` (`freeTimes`, `splitShared`, `useSchedule`, `usePeople`), `components/PersonPicker.jsx`,
`SharedDay.jsx`, `SharedWeek.jsx`, `DayEvents.jsx`, `CalendarsCard.jsx`, `SharingCard.jsx`, `tests/schedule.test.mjs`;
modify the desktop and touch Day, Week, Dashboard and Settings pages.

- [ ] Tests for `freeTimes` and `splitShared`; build
- [ ] Check in a browser as two people, desktop and phone width, light and dark; commit

### Task 4: iPhone

**Files:** create `ios/App/Native/Schedules.swift`; modify `DayPlanner.swift`, `Week.swift`, `Home.swift`, `Settings.swift`, `People.swift`.

- [ ] Same screens and settings; build; check in the simulator; commit

### Task 5: Docs

- [ ] `docs/usage.md`, `PARITY.md`, README, handoff file, vault; full tests; push
