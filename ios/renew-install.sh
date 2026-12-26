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
if ! xcodebuild -project "$IOS/CourseLoad.xcodeproj" -scheme CourseLoad -configuration Debug \
  -destination "generic/platform=iOS" -derivedDataPath "$WORK/dd" -allowProvisioningUpdates \
  -quiet build >"$WORK/log" 2>&1; then
  grep -E "error:" "$WORK/log" | sort -u | head -5 || true
  echo "That didn't work, so nothing was changed. Check Xcode > Settings > Accounts, then try again."
  exit 1
fi
AFTER="$(ours | while IFS= read -r f; do field "$f" ExpirationDate; done | sort | head -1)"
if [[ -z "$AFTER" || ! "$AFTER" > "$BEFORE" ]]; then
  echo "Apple gave back the same end date (${BEFORE:-none}). Try again after it passes, then press Run."
  exit 1
fi
rm -f "$WORK"/old/*
echo "New signing files made. They last until $(date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$AFTER" +%s | xargs -I{} date -r {} "+%A, %B %d at %I:%M %p")."
echo "Now plug in your iPhone or iPad and press Run in Xcode."
