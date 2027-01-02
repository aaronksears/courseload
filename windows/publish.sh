#!/usr/bin/env bash
# Puts the newest Windows installer on your CourseLoad server, which offers it as an
# update inside the app and at /windows/CourseLoad.msi for a new PC.
#
#   bash windows/publish.sh
#
# GitHub builds the installer after each change (.github/workflows/windows.yml). This
# downloads the newest one that passed its checks, so it needs the GitHub tool `gh`,
# signed in. Only the server's owner can publish. Set COURSELOAD_SERVER to skip the
# first question, and NOTES="what changed" to show a line with the update.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v gh >/dev/null || { echo "Install GitHub's tool first: brew install gh, then gh auth login."; exit 1; }
RUN="$(gh run list --workflow windows.yml --branch main --status success --limit 1 --json databaseId --jq '.[0].databaseId // empty')"
[[ -n "$RUN" ]] || { echo "GitHub has no finished Windows build yet. Look under Actions on the repository's page."; exit 1; }
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
echo "Downloading the installer from GitHub…"
gh run download "$RUN" --name CourseLoad-windows --dir "$OUT"
BUILD="$(tr -dc 0-9 < "$OUT/build.txt")"

SERVER="${COURSELOAD_SERVER:-}"
[[ -n "$SERVER" ]] || read -r -p "Your CourseLoad server (like https://courseload.example.com): " SERVER
SERVER="${SERVER%/}"
read -r -p "CourseLoad username: " USERNAME
read -r -s -p "Password: " PASSWORD; echo
TOKEN="$(USERNAME="$USERNAME" PASSWORD="$PASSWORD" python3 -c '
import json, os, sys, urllib.request
req = urllib.request.Request(sys.argv[1] + "/api/auth/token", method="POST",
    data=json.dumps({"username": os.environ["USERNAME"], "password": os.environ["PASSWORD"]}).encode(),
    headers={"Content-Type": "application/json", "User-Agent": "CourseLoad-build"})
try:
    print(json.load(urllib.request.urlopen(req))["token"])
except Exception as e:
    sys.exit(f"Sign-in failed: {e}")
' "$SERVER")"
unset PASSWORD
echo "Uploading build $BUILD to ${SERVER}…"
RESULT="$(curl -sS -w '\n%{http_code}' -H "Authorization: Bearer $TOKEN" \
  -F "msi=@$OUT/CourseLoad.msi;type=application/octet-stream" \
  --form-string "build=$BUILD" --form-string "notes=${NOTES:-}" "$SERVER/api/windows/build")"
case "${RESULT##*$'\n'}" in
  200) echo "Published. PCs with the app offer build $BUILD the next time it's opened."
       echo "New PCs: open $SERVER/windows/CourseLoad.msi" ;;
  404|405) echo "Your server doesn't know about the Windows app yet. Press Update now in Settings > Server, then run this again."; exit 1 ;;
  *) echo "The server refused it: ${RESULT%$'\n'*}"; exit 1 ;;
esac
