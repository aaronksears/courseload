#!/usr/bin/env bash
# Builds an unsigned CourseLoad.ipa for SideStore, which signs it with your own
# Apple ID when it installs. Needs Xcode (not just the Command Line Tools).
#
#   bash ios/build-ipa.sh        -> ios/build/CourseLoad.ipa
set -euo pipefail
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
mkdir -p "$BUILD/Payload"
cp -R "$APP" "$BUILD/Payload/"
(cd "$BUILD" && zip -qry CourseLoad.ipa Payload)
rm -rf "$BUILD/Payload" "$BUILD/dd"
echo "Built $BUILD/CourseLoad.ipa"
echo "AirDrop it to your iPhone (or save it to iCloud Drive) and open it in SideStore."
