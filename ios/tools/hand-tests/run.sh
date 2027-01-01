#!/bin/sh
# Builds Core/HandStore.swift with these cases and runs them against a throwaway server
# it starts itself. PYTHON: a Python with backend/requirements.txt installed.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
pid=""
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$out"' EXIT
mkdir "$out/data"
port="${PORT:-8794}"
( cd "$here/../../../backend" && DATA_DIR="$out/data" STATIC_DIR=/none SECRET_KEY=hand-tests ALLOW_REGISTRATION=true \
    SYNC_INTERVAL_HOURS=0 CALENDAR_REFRESH_MINUTES=0 SUMMARY_CHECK_SECONDS=0 CLOCK_CHECK_SECONDS=0 PYTHONDONTWRITEBYTECODE=1 \
    exec "${PYTHON:-python3}" -m uvicorn app.main:app --port "$port" --log-level warning ) &
pid=$!
swiftc -swift-version 5 -o "$out/t" "$here/main.swift" "$here/../../Core/NoteStore.swift" "$here/../../Core/NoteText.swift" "$here/../../Core/HandStore.swift"
SERVER="http://127.0.0.1:$port" WORK="$out" "$out/t"
