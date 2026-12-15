import asyncio
import logging
import os

from fastapi import FastAPI
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles

from .database import Base, engine, SessionLocal, run_light_migrations
from . import sync as sync_service
from .routers import auth_router, classes, assignments, import_xml, import_csv, sync, update, files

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

STATIC_DIR = os.environ.get("STATIC_DIR", "/app/static")

if os.path.isdir(STATIC_DIR):
    app.mount("/assets", StaticFiles(directory=os.path.join(STATIC_DIR, "assets")), name="assets")

    @app.get("/{full_path:path}")
    async def spa_catch_all(full_path: str):
        candidate = os.path.join(STATIC_DIR, full_path)
        if full_path and os.path.isfile(candidate):
            return FileResponse(candidate)
        return FileResponse(os.path.join(STATIC_DIR, "index.html"))
