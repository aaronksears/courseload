#!/usr/bin/env bash
# Builds the CourseLoad Mac app and installs it to ~/Applications/CourseLoad.app.
# Needs only Apple's free Command Line Tools (xcode-select --install), not Xcode.
#
#   bash mac/build.sh            build and install
#   bash mac/build.sh --no-install   build only (into mac/build/)
set -euo pipefail

MAC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$MAC_DIR/.." && pwd)"
# Put together in a folder without the .app ending, so macOS never takes the copy
# in the repo for the app. Its icon service can't read Documents, and once it
# fails to find an icon it keeps showing a blank one for CourseLoad from then on.
OUT="$MAC_DIR/build/CourseLoad.staging"
DEST="$HOME/Applications/CourseLoad.app"

# The app is built from mac/ and the data code it shares with the iPhone app.
SOURCES=(mac ios/Core ios/Shared ios/Glass)

if [[ "$(sw_vers -productVersion | cut -d. -f1)" -lt 26 ]]; then
  echo "ERROR This version of CourseLoad needs macOS 26 or later. This Mac has macOS $(sw_vers -productVersion). The app you have now keeps working, and so does the website."
  exit 1
fi

# The app's version is the last commit that changed those folders, so changes to
# the web app never ask for a Mac app update. (Updater.swift checks the same list.)
VERSION="$(git -C "$REPO" log -1 --format=%h -- "${SOURCES[@]}" 2>/dev/null || echo dev)"
[[ -n "$(git -C "$REPO" status --porcelain -- "${SOURCES[@]}" 2>/dev/null)" ]] && VERSION="$VERSION+local"

echo "Building CourseLoad ${VERSION}…"
cd "$MAC_DIR"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/CourseLoad"
[[ -x "$BIN" ]] || { echo "Build failed."; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/CourseLoad"
sed -e "s|__VERSION__|$VERSION|g" -e "s|__REPO__|$REPO|g" "$MAC_DIR/Resources/Info.plist" > "$OUT/Contents/Info.plist"
cp "$MAC_DIR/Resources/lens.metallib" "$MAC_DIR/Resources/film.metallib" "$OUT/Contents/Resources/"
cp -R "$MAC_DIR/Resources/map" "$OUT/Contents/Resources/map"
cp -R "$MAC_DIR/engine" "$OUT/Contents/Resources/engine"
rm -rf "$OUT/Contents/Resources/engine/tests" "$OUT/Contents/Resources/engine/__pycache__"
# App icon: made from Resources/AppIcon.png (1024x1024) with Apple's own tools.
ICONSET="$MAC_DIR/build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for n in 16 32 128 256 512; do
  sips -z $n $n "$MAC_DIR/Resources/AppIcon.png" --out "$ICONSET/icon_${n}x${n}.png" >/dev/null
  sips -z $((n*2)) $((n*2)) "$MAC_DIR/Resources/AppIcon.png" --out "$ICONSET/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$OUT/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"
# The Liquid Glass icon, and the small plug-in that keeps it in the Dock while the app is closed.
cp "$MAC_DIR/Resources/GlassIcon.png" "$MAC_DIR/Resources/GlassIcon-Dark.png" "$OUT/Contents/Resources/"
TILE="$OUT/Contents/PlugIns/CourseLoad.docktileplugin/Contents"
mkdir -p "$TILE/MacOS"
cp "$MAC_DIR/DockTile/Info.plist" "$TILE/Info.plist"
clang -bundle -fobjc-arc -arch arm64 -mmacosx-version-min=26.0 -framework Cocoa -o "$TILE/MacOS/DockTile" "$MAC_DIR/DockTile/DockTile.m"
# Ad-hoc signature: no Apple developer account needed. The first time, open it
# with right-click > Open.
codesign --force --deep --sign - "$OUT"

if [[ "${1:-}" == "--no-install" ]]; then
  rm -rf "$MAC_DIR/build/CourseLoad.app"
  mv "$OUT" "$MAC_DIR/build/CourseLoad.app"
  echo "Built $MAC_DIR/build/CourseLoad.app"
  exit 0
fi
mkdir -p "$HOME/Applications"
# Only ever replace our own app, never something else with the same name
# (like a web app added from Safari).
if [[ -e "$DEST" ]]; then
  EXISTING="$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$DEST/Contents/Info.plist" 2>/dev/null || true)"
  if [[ "$EXISTING" != "app.courseload.mac" ]]; then
    echo "ERROR $DEST is a different app ($EXISTING). Move it out of the way, then run this again."
    exit 1
  fi
fi
# Copy next to the installed app, then swap, so the app is only gone for an
# instant (see the note about blank icons above).
NEW="$HOME/Applications/.CourseLoad.new"
rm -rf "$NEW"
cp -R "$OUT" "$NEW"
rm -rf "$DEST"
mv "$NEW" "$DEST"
rm -rf "$OUT"
# Register the installed app, then restart the notification service so it loads
# the icon again.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
[[ -x "$LSREGISTER" ]] && "$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
touch "$DEST"
killall usernoted NotificationCenter >/dev/null 2>&1 || true
echo "Installed $DEST"
