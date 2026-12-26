#!/usr/bin/env bash
# Starts a new 7 days for an iPhone or iPad app installed from Xcode with a free Apple ID.
#
#   bash ios/renew-install.sh     then press Run in Xcode, with the device plugged in
#
# The 7 days count from when Xcode made its signing files, not from when you press Run,
# and Run keeps using the same files until they expire. This sets CourseLoad's aside, has
# Xcode ask Apple for new ones, and shows the new date. If that fails, the old ones go back.
set -euo pipefail
IOS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
WORK="$(mktemp -d)"
mkdir "$WORK/old"

field() { security cms -D -i "$1" 2>/dev/null | plutil -extract "$2" raw - 2>/dev/null; }
ours() {
  for f in "$PROFILES"/*.mobileprovision; do
    [[ -f "$f" ]] || continue
    case "$(field "$f" Name)" in *.courseload|*.courseload.widgets) echo "$f" ;; esac
  done
}
restore() { for f in "$WORK"/old/*; do [[ -f "$f" ]] && mv "$f" "$PROFILES/"; done; rm -rf "$WORK"; }
trap restore EXIT

BEFORE="$(ours | while IFS= read -r f; do field "$f" ExpirationDate; done | sort | head -1)"
ours | while IFS= read -r f; do mv "$f" "$WORK/old/"; done

echo "Asking Apple for new signing files. This takes a minute or two."
# The build is only a way to ask. It can fail after the files arrive, for example when Xcode is open
# and asks at the same moment, so what counts is whether there are new files.
BUILT=1
xcodebuild -project "$IOS/CourseLoad.xcodeproj" -scheme CourseLoad -configuration Debug \
  -destination "generic/platform=iOS" -derivedDataPath "$WORK/dd" -allowProvisioningUpdates \
  -quiet build >"$WORK/log" 2>&1 || BUILT=0
AFTER="$(ours | while IFS= read -r f; do field "$f" ExpirationDate; done | sort | head -1)"
COUNT="$(ours | wc -l | tr -d ' ')"
if [[ "$COUNT" -lt 2 || ! "$AFTER" > "$BEFORE" ]]; then
  if [[ "$BUILT" == 0 ]]; then
    grep -E "error:" "$WORK/log" | sort -u | head -5 || true
    echo "That didn't work, so the old files are back. Quit Xcode, open it and check Settings > Accounts, then try again."
  else
    echo "Apple gave back the same end date (${BEFORE:-none}). Try again after it passes, then press Run."
  fi
  exit 1
fi
rm -f "$WORK"/old/*
echo "New signing files made. They last until $(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$AFTER" +%s | xargs -I{} date -r {} "+%A, %B %d at %I:%M %p")."
echo "Now plug in your iPhone or iPad and press Run in Xcode."
