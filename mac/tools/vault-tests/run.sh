#!/bin/sh
# Builds Sources/CourseLoad/VaultEngine.swift with these cases and runs them against a throwaway
# server it starts itself, with vaults in a temporary folder.
# PYTHON: a Python with backend/requirements.txt installed.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
pid=""
trap '[ -n "$pid" ] && kill "$pid" 2>/dev/null; rm -rf "$out"' EXIT
mkdir "$out/data"
port="${PORT:-8791}"
( cd "$here/../../../backend" && DATA_DIR="$out/data" STATIC_DIR=/none SECRET_KEY=vault-tests ALLOW_REGISTRATION=true \
    SYNC_INTERVAL_HOURS=0 CALENDAR_REFRESH_MINUTES=0 SUMMARY_CHECK_SECONDS=0 CLOCK_CHECK_SECONDS=0 PYTHONDONTWRITEBYTECODE=1 \
    exec "${PYTHON:-python3}" -m uvicorn app.main:app --port "$port" --log-level warning ) &
pid=$!
swiftc -swift-version 5 -o "$out/t" "$here/main.swift" "$here/../../Sources/CourseLoad/VaultEngine.swift"
export SERVER="http://127.0.0.1:$port"
if [ $# -gt 0 ]; then WORK="$out/work" "$out/t" "$@"; exit; fi
# The long case runs beside the rest.
WORK="$out/work1" "$out/t" random > "$out/random.txt" & long=$!
bad=0
WORK="$out/work2" "$out/t" "not random" || bad=1
wait "$long" || bad=1
cat "$out/random.txt"
exit $bad
