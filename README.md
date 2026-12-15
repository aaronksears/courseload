# Coursework — Homework Tracker

A self-hosted, multi-user homework/assignment tracker: per-class pages, XML bulk
import, a unified dashboard (list + calendar), a drag-and-drop weekly planner,
and progress tracking — all color-coded by class and assignment type.

- **Backend:** FastAPI + SQLAlchemy + SQLite (Python)
- **Frontend:** React (Vite) + Tailwind CSS + framer-motion + dnd-kit
- **Auth:** per-user accounts (username/password), sessions via signed cookie
- **Runs as:** a single small Docker container (~100-150MB RAM at idle)

See **HOMEWORK_TRACKER_GUIDE.md** for full Proxmox + Docker + Cloudflare Tunnel
setup instructions.

## Quick start (any Docker host)

```bash
cp .env.example .env
# edit .env and set SECRET_KEY to the output of: openssl rand -hex 32
docker compose build
docker compose up -d
```

Then open `http://<host>:8000`, register the first account, and go.

## Project layout

```
backend/    FastAPI app (app/), SQLite data lives in the /data volume at runtime
frontend/   React + Vite + Tailwind source
Dockerfile  Multi-stage build: builds the frontend, then bundles it with the API
            into one small container
docker-compose.yml
sample_assignments.xml   Example/reference file for the XML bulk-import format
```
