#!/usr/bin/env bash
# Updates Homework Tracker in place: back up the database, pull the latest code
# from GitHub, rebuild, restart, and roll back the code if the new version
# doesn't start. Runs on the server (not inside Docker), usually started by the
# homework-tracker-updater systemd service when someone clicks "Update now" in
# Settings. You can also run it by hand:  sudo bash scripts/update.sh
set -Eeuo pipefail

APP_DIR="${HWT_APP_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# git rewrites this file during the update, and bash reads scripts as it goes,
# so run from a private copy instead of the file in the repo.
if [[ -z "${HWT_UPDATER_COPY:-}" ]]; then
  copy="$(mktemp /tmp/hwt-update.XXXXXX.sh)"
  cp "${BASH_SOURCE[0]}" "$copy"
  HWT_UPDATER_COPY="$copy" HWT_APP_DIR="$APP_DIR" exec bash "$copy" "$@"
fi
trap 'rm -f "$HWT_UPDATER_COPY"' EXIT

cd "$APP_DIR"
UPDATE_DIR="$APP_DIR/data/update"
BACKUP_DIR="$APP_DIR/data/backups"
KEEP_BACKUPS="${KEEP_BACKUPS:-10}"
SERVICE="homework-tracker"
mkdir -p "$UPDATE_DIR" "$BACKUP_DIR"

exec 9>"$UPDATE_DIR/.lock"
if ! flock -n 9; then
  echo "Another update is already running."
  exit 0
fi
LOG="$UPDATE_DIR/update.log"
: >"$LOG"
exec > >(tee -a "$LOG") 2>&1

STARTED="$(date -u +%FT%TZ)"
OLD=""; NEW=""; BACKUP=""

esc() { local s="${1//\\/\\\\}"; s="${s//\"/\\\"}"; printf '%s' "${s//$'\n'/ }"; }
status() { # state, message
  local finished=""
  [[ "$1" != running ]] && finished="$(date -u +%FT%TZ)"
  printf '{"state":"%s","message":"%s","started_at":"%s","finished_at":"%s","from":"%s","to":"%s","backup":"%s"}\n' \
    "$1" "$(esc "$2")" "$STARTED" "$finished" "$OLD" "$NEW" "$(esc "$BACKUP")" >"$UPDATE_DIR/status.json.tmp"
  mv "$UPDATE_DIR/status.json.tmp" "$UPDATE_DIR/status.json"
  echo "[$(date +%T)] $1: $2"
}
trap 'status failed "Update stopped unexpectedly at line $LINENO. See data/update/update.log on the server."' ERR

app_running() { [[ -n "$(docker compose ps -q --status running "$SERVICE" 2>/dev/null)" ]]; }

healthy() {
  for _ in $(seq 1 45); do
    if docker compose exec -T "$SERVICE" python -c \
      "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/api/health', timeout=3)" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

build_and_start() { # commit
  APP_VERSION="$1" docker compose build "$SERVICE" &&
    APP_VERSION="$1" docker compose up -d --no-deps --no-build "$SERVICE"
}

status running "Checking GitHub for a new version"
rm -f "$UPDATE_DIR/request.json"
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
git fetch --quiet origin "$BRANCH"
OLD="$(git rev-parse HEAD)"
NEW="$(git rev-parse FETCH_HEAD)"

RUNNING_VERSION=""
app_running && RUNNING_VERSION="$(docker compose exec -T "$SERVICE" printenv APP_VERSION 2>/dev/null | tr -d '\r' || true)"
if [[ "$OLD" == "$NEW" && "$RUNNING_VERSION" == "$NEW" ]]; then
  status up_to_date "Already on the latest version."
  exit 0
fi

if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  status failed "Files in $APP_DIR were edited on the server, so the update stopped. Run 'git status' there to see them."
  exit 1
fi
if ! git merge-base --is-ancestor "$OLD" "$NEW"; then
  status failed "The server has commits that aren't on GitHub, so the update stopped. Run 'git log' there to see them."
  exit 1
fi

status running "Backing up the database"
if [[ -f data/homework.db ]]; then
  BACKUP="data/backups/homework-$(date +%Y%m%d-%H%M%S).db"
  if app_running; then
    # SQLite's backup API makes a consistent copy even while the app is writing.
    docker compose exec -T "$SERVICE" python -c \
      "import sqlite3,sys; s=sqlite3.connect('/data/homework.db'); d=sqlite3.connect(sys.argv[1]); s.backup(d); d.close(); s.close()" \
      "/data/backups/$(basename "$BACKUP")"
  else
    cp data/homework.db "$BACKUP"
  fi
  [[ -s "$BACKUP" ]] || { status failed "The backup came out empty, so nothing was changed."; exit 1; }
  ls -1t data/backups/homework-*.db 2>/dev/null | tail -n +"$((KEEP_BACKUPS + 1))" | xargs -r rm -f --
fi

status running "Downloading the new version"
git merge --ff-only --quiet "$NEW"

status running "Building the new version (this takes a few minutes)"
if ! APP_VERSION="$NEW" docker compose build "$SERVICE"; then
  git reset --hard --quiet "$OLD"
  status failed "The new version didn't build, so the app is still on the old one."
  exit 1
fi

status running "Restarting the app"
APP_VERSION="$NEW" docker compose up -d --no-deps --no-build "$SERVICE"

if healthy; then
  status success "Updated to ${NEW:0:7}."
  docker image prune -f >/dev/null 2>&1 || true  # can take a while, and nobody needs to wait for it
  exit 0
fi

status running "The new version didn't start, so going back to the old one"
git reset --hard --quiet "$OLD"
if build_and_start "$OLD" && healthy; then
  NEW="$OLD"
  status failed "The new version didn't start, so the app went back to the old one. Your data backup is $BACKUP."
else
  status failed "The new version didn't start and going back failed too. Run 'docker compose logs $SERVICE' on the server."
fi
exit 1
