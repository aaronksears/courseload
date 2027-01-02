import asyncio
import logging
import mimetypes
import os

from fastapi import FastAPI
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles

from .database import Base, engine, SessionLocal, run_light_migrations
from . import sync as sync_service
from .routers import auth_router, classes, assignments, import_xml, import_csv, sync, update, files, blocks, templates, preferences, subtasks, studyplan, recordings, photos, search, claude, terms, topics, study, notifications, server, semester, iosapp, androidapp, windowsapp, family, calendars, schedule, notes, drawings, todos

Base.metadata.create_all(bind=engine)
run_light_migrations()

app = FastAPI(title="Homework Tracker")

app.include_router(auth_router.router)
app.include_router(classes.router)
app.include_router(assignments.router)
app.include_router(import_xml.router)
app.include_router(import_csv.router)
app.include_router(sync.router)
app.include_router(update.router)
app.include_router(files.router)
app.include_router(blocks.router)
app.include_router(templates.router)
app.include_router(preferences.router)
app.include_router(subtasks.router)
app.include_router(studyplan.router)
app.include_router(recordings.router)
app.include_router(photos.router)
app.include_router(search.router)
app.include_router(claude.router)
app.include_router(family.router)
app.include_router(calendars.router)
app.include_router(schedule.router)
app.include_router(notes.router)
app.include_router(drawings.router)
app.include_router(todos.router)
app.include_router(terms.router)
app.include_router(topics.router)
app.include_router(study.router)
app.include_router(study.public)
app.include_router(notifications.router)
app.include_router(server.router)
app.include_router(semester.router)
app.include_router(iosapp.router)
app.include_router(iosapp.public)
app.include_router(androidapp.router)
app.include_router(androidapp.public)
app.include_router(windowsapp.router)
app.include_router(windowsapp.public)

# Background sync of Canvas / Learning Suite sources. Set SYNC_INTERVAL_HOURS=0 to turn it off.
SYNC_INTERVAL_HOURS = float(os.environ.get("SYNC_INTERVAL_HOURS", "4"))
log = logging.getLogger("homework_tracker.sync")


def _sync_everyone():
    db = SessionLocal()
    try:
        results = sync_service.run_all(db)
        if results:
            log.info("Background sync: %s", results)
    finally:
        db.close()


async def _sync_loop():
    await asyncio.sleep(60)  # let the app finish starting
    while True:
        try:
            await run_in_threadpool(_sync_everyone)
        except Exception:
            log.exception("Background sync failed")
        await asyncio.sleep(SYNC_INTERVAL_HOURS * 3600)


@app.on_event("startup")
async def _start_sync_loop():
    if SYNC_INTERVAL_HOURS > 0:
        app.state.sync_task = asyncio.create_task(_sync_loop())


# Google Calendar links. Set CALENDAR_REFRESH_MINUTES=0 to turn it off.
CALENDAR_REFRESH_MINUTES = float(os.environ.get("CALENDAR_REFRESH_MINUTES", "30"))


def _refresh_calendars():
    from . import calendars
    db = SessionLocal()
    try:
        calendars.refresh_all(db)
    finally:
        db.close()


async def _calendar_loop():
    await asyncio.sleep(30)
    while True:
        try:
            await run_in_threadpool(_refresh_calendars)
        except Exception:
            logging.getLogger("homework_tracker.calendars").exception("Calendar refresh failed")
        await asyncio.sleep(CALENDAR_REFRESH_MINUTES * 60)


@app.on_event("startup")
async def _start_calendar_loop():
    if CALENDAR_REFRESH_MINUTES > 0:
        app.state.calendar_task = asyncio.create_task(_calendar_loop())


# Lecture summaries: check Claude batches that are still running, once a minute.
SUMMARY_CHECK_SECONDS = float(os.environ.get("SUMMARY_CHECK_SECONDS", "60"))


def _check_summaries():
    from . import summaries
    db = SessionLocal()
    try:
        summaries.check_all(db)
    finally:
        db.close()


async def _summary_loop():
    while True:
        await asyncio.sleep(SUMMARY_CHECK_SECONDS)
        try:
            await run_in_threadpool(_check_summaries)
        except Exception:
            logging.getLogger("homework_tracker.summaries").exception("Summary check failed")


@app.on_event("startup")
async def _start_summary_loop():
    if SUMMARY_CHECK_SECONDS > 0:
        app.state.summary_task = asyncio.create_task(_summary_loop())


# Once a minute: send morning digests when their time comes, and make the
# nightly database backup. CLOCK_CHECK_SECONDS=0 turns both off (tests do).
CLOCK_CHECK_SECONDS = float(os.environ.get("CLOCK_CHECK_SECONDS", "60"))


def _clock_tick():
    from . import backups, digest
    db = SessionLocal()
    try:
        notifications.send_due_digests(db)
    except Exception:
        logging.getLogger("homework_tracker.digest").exception("Morning digest failed")
    finally:
        db.close()
    now = digest.local_now()
    _tidy_notes(now.date())
    if backups.BACKUP_HOUR >= 0 and now.hour >= backups.BACKUP_HOUR:
        try:
            if backups.make_nightly(now.date()):
                logging.getLogger("homework_tracker.backups").info("Nightly backup made")
        except Exception:
            logging.getLogger("homework_tracker.backups").exception("Nightly backup failed")


def _tidy_notes(day):
    """Once a day, and when the server starts: lecture notes in line with the classes, old deleted ones forgotten."""
    from . import drawings as drawing_store, notes as note_store
    if getattr(app.state, "notes_day", None) == day:
        return
    db = SessionLocal()
    try:
        note_store.reconcile_everyone(db)
        note_store.purge(db)
        drawing_store.purge(db)
        app.state.notes_day = day
    except Exception:
        logging.getLogger("homework_tracker.notes").exception("Tidying notes failed")
    finally:
        db.close()


async def _clock_loop():
    await asyncio.sleep(20)
    while True:
        await run_in_threadpool(_clock_tick)
        await asyncio.sleep(CLOCK_CHECK_SECONDS)


@app.on_event("startup")
async def _start_clock_loop():
    if CLOCK_CHECK_SECONDS > 0:
        app.state.clock_task = asyncio.create_task(_clock_loop())


def _tidy_recording_titles():
    """Early recordings were titled "<class> lecture 15"; the class shows next to
    titles anyway, so make those "Lecture 15" (and "Review session", "Recording")."""
    import re
    from . import models
    db = SessionLocal()
    try:
        names = {c.id: c.name for c in db.query(models.ClassModel)}
        for r in db.query(models.Recording).filter(models.Recording.class_id.isnot(None)):
            name = names.get(r.class_id)
            m = name and re.fullmatch(re.escape(name) + r" (lecture|review|recording)( \d+)?", r.title or "")
            if m:
                word = {"lecture": "Lecture", "review": "Review session", "recording": "Recording"}[m.group(1)]
                r.title = word + (m.group(2) or "")
        db.commit()
    finally:
        db.close()


_tidy_recording_titles()


STATIC_DIR = os.environ.get("STATIC_DIR", "/app/static")

if os.path.isdir(STATIC_DIR):
    app.mount("/assets", StaticFiles(directory=os.path.join(STATIC_DIR, "assets")), name="assets")

    mimetypes.add_type("application/manifest+json", ".webmanifest")
    # The page and service worker must be re-checked on every load so updates show up;
    # everything under /assets has a content hash and can be cached forever.
    NO_CACHE = {"Cache-Control": "no-cache"}

    @app.get("/{full_path:path}")
    async def spa_catch_all(full_path: str):
        candidate = os.path.realpath(os.path.join(STATIC_DIR, full_path))
        inside = candidate.startswith(os.path.realpath(STATIC_DIR) + os.sep)
        if full_path and inside and os.path.isfile(candidate):
            headers = NO_CACHE if full_path in ("sw.js", "manifest.webmanifest") else None
            return FileResponse(candidate, headers=headers)
        return FileResponse(os.path.join(STATIC_DIR, "index.html"), headers=NO_CACHE)
