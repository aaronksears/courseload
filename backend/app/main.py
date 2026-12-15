import os

from fastapi import FastAPI
from fastapi.responses import FileResponse
from fastapi.staticfiles import StaticFiles

from .database import Base, engine
from .routers import auth_router, classes, assignments, import_xml, import_csv

Base.metadata.create_all(bind=engine)

app = FastAPI(title="Homework Tracker")

app.include_router(auth_router.router)
app.include_router(classes.router)
app.include_router(assignments.router)
app.include_router(import_xml.router)
app.include_router(import_csv.router)

STATIC_DIR = os.environ.get("STATIC_DIR", "/app/static")

if os.path.isdir(STATIC_DIR):
    app.mount("/assets", StaticFiles(directory=os.path.join(STATIC_DIR, "assets")), name="assets")

    @app.get("/{full_path:path}")
    async def spa_catch_all(full_path: str):
        candidate = os.path.join(STATIC_DIR, full_path)
        if full_path and os.path.isfile(candidate):
            return FileResponse(candidate)
        return FileResponse(os.path.join(STATIC_DIR, "index.html"))
