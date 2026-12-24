#!/bin/sh
# Builds App/Native/NoteStore.swift and NoteText.swift with these cases and runs them against a throwaway server
# it starts itself. PYTHON: a Python with backend/requirements.txt installed.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
pid=""
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$out"' EXIT
mkdir "$out/data"
port="${PORT:-8793}"
( cd "$here/../../../backend" && DATA_DIR="$out/data" STATIC_DIR=/none SECRET_KEY=note-tests ALLOW_REGISTRATION=true \
    SYNC_INTERVAL_HOURS=0 CALENDAR_REFRESH_MINUTES=0 SUMMARY_CHECK_SECONDS=0 CLOCK_CHECK_SECONDS=0 PYTHONDONTWRITEBYTECODE=1 \
    exec "${PYTHON:-python3}" -m uvicorn app.main:app --port "$port" --log-level warning ) &
pid=$!
swiftc -swift-version 5 -o "$out/t" "$here/main.swift" "$here/../../App/Native/NoteStore.swift" "$here/../../App/Native/NoteText.swift"
SERVER="http://127.0.0.1:$port" WORK="$out" "$out/t"
