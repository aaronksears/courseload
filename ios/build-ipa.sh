#!/usr/bin/env bash
# Builds an unsigned CourseLoad.ipa for SideStore, which signs it with your own
# Apple ID when it installs. Needs Xcode (not just the Command Line Tools).
#
#   bash ios/build-ipa.sh            -> ios/build/CourseLoad.ipa
#   bash ios/build-ipa.sh --publish  -> also uploads it to your CourseLoad server, so
#                                       the app offers the update and SideStore can
#                                       install it from the server's source.
#
# --publish asks for your server's address and your CourseLoad sign-in (only the
# server's owner can publish). Set COURSELOAD_SERVER to skip the first question,
# and NOTES="what changed" to show a line with the update.
set -euo pipefail
PUBLISH=0
[[ "${1:-}" == "--publish" ]] && PUBLISH=1
IOS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$IOS/build"
rm -rf "$BUILD"
mkdir -p "$BUILD"
VERSION="$(git -C "$IOS/.." rev-list --count HEAD -- ios 2>/dev/null || echo 1)"

echo "Building CourseLoad for iPhone (build $VERSION)…"
xcodebuild -project "$IOS/CourseLoad.xcodeproj" -scheme CourseLoad -configuration Release \
  -sdk iphoneos -destination "generic/platform=iOS" -derivedDataPath "$BUILD/dd" \
  CURRENT_PROJECT_VERSION="$VERSION" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -quiet build

APP="$BUILD/dd/Build/Products/Release-iphoneos/CourseLoad.app"
[[ -d "$APP" ]] || { echo "Build failed: no CourseLoad.app"; exit 1; }
# Sign ad hoc with the entitlements filled in, so SideStore sees the App Group the
# app and its widget share (it re-signs with your Apple ID and renames the group).
GROUP="$(xcodebuild -project "$IOS/CourseLoad.xcodeproj" -target CourseLoad -configuration Release -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/^ *APP_GROUP = /{print $2; exit}')"
[[ -n "$GROUP" ]] || { echo "Couldn't read APP_GROUP from the build settings"; exit 1; }
for kind in Widgets App; do
  sed "s|\$(APP_GROUP)|$GROUP|g" "$IOS/Config/$kind.entitlements" > "$BUILD/$kind.entitlements"
done
codesign --force --sign - --entitlements "$BUILD/Widgets.entitlements" "$APP/PlugIns/CourseLoadWidgets.appex"
codesign --force --sign - --entitlements "$BUILD/App.entitlements" "$APP"
codesign -d --entitlements - "$APP" 2>/dev/null | grep -q "$GROUP" || { echo "The app group didn't make it into the signature"; exit 1; }

mkdir -p "$BUILD/Payload"
cp -R "$APP" "$BUILD/Payload/"
(cd "$BUILD" && zip -qry CourseLoad.ipa Payload)
rm -rf "$BUILD/Payload" "$BUILD/dd" "$BUILD"/*.entitlements
echo "Built $BUILD/CourseLoad.ipa (build $VERSION)"

if [[ $PUBLISH == 0 ]]; then
  echo "AirDrop it to your iPhone (or save it to iCloud Drive) and open it in SideStore,"
  echo "or run this again with --publish to put it on your server."
  exit 0
fi

SERVER="${COURSELOAD_SERVER:-}"
[[ -n "$SERVER" ]] || read -r -p "Your CourseLoad server (like https://courseload.example.com): " SERVER
SERVER="${SERVER%/}"
read -r -p "CourseLoad username: " USERNAME
read -r -s -p "Password: " PASSWORD; echo
TOKEN="$(USERNAME="$USERNAME" PASSWORD="$PASSWORD" python3 -c '
import json, os, sys, urllib.request
req = urllib.request.Request(sys.argv[1] + "/api/auth/token", method="POST",
    data=json.dumps({"username": os.environ["USERNAME"], "password": os.environ["PASSWORD"]}).encode(),
    headers={"Content-Type": "application/json"})
try:
    print(json.load(urllib.request.urlopen(req))["token"])
except Exception as e:
    sys.exit(f"Sign-in failed: {e}")
' "$SERVER")"
unset PASSWORD
echo "Uploading build $VERSION to ${SERVER}…"
curl -fsS -H "Authorization: Bearer $TOKEN" \
  -F "ipa=@$BUILD/CourseLoad.ipa;type=application/octet-stream" \
  --form-string "build=$VERSION" --form-string "notes=${NOTES:-}" \
  "$SERVER/api/ios/build" >/dev/null
echo "Published. CourseLoad on your iPhone will offer build $VERSION in Settings > This app."
echo "SideStore source: $SERVER/ios/source.json"
