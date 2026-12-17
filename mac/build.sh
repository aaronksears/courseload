#!/usr/bin/env bash
# Builds the CourseLoad Mac app and installs it to ~/Applications/CourseLoad.app.
# Needs only Apple's free Command Line Tools (xcode-select --install), not Xcode.
#
#   bash mac/build.sh            build and install
#   bash mac/build.sh --no-install   build only (into mac/build/)
set -euo pipefail

MAC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$MAC_DIR/.." && pwd)"
OUT="$MAC_DIR/build/CourseLoad.app"
DEST="$HOME/Applications/CourseLoad.app"

# The app's version is the last commit that changed mac/, so changes to the
# web app never ask for a Mac app update.
VERSION="$(git -C "$REPO" log -1 --format=%h -- mac 2>/dev/null || echo dev)"
[[ -n "$(git -C "$REPO" status --porcelain -- mac 2>/dev/null)" ]] && VERSION="$VERSION+local"

echo "Building CourseLoad $VERSION…"
cd "$MAC_DIR"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/CourseLoad"
[[ -x "$BIN" ]] || { echo "Build failed."; exit 1; }

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/CourseLoad"
sed -e "s|__VERSION__|$VERSION|g" -e "s|__REPO__|$REPO|g" "$MAC_DIR/Resources/Info.plist" > "$OUT/Contents/Info.plist"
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
# Ad-hoc signature: no Apple developer account needed. The first time, open it
# with right-click > Open.
codesign --force --deep --sign - "$OUT"

if [[ "${1:-}" == "--no-install" ]]; then
  echo "Built $OUT"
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
rm -rf "$DEST"
cp -R "$OUT" "$DEST"
# Don't leave a second copy in the repo for Launchpad and Spotlight to find.
rm -rf "$OUT"
# Notifications showed a blank icon: macOS still pointed CourseLoad at the build
# copy above (deleted, so no icon). Forget that copy, register the installed app,
# and restart the notification service so it loads the icon again.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -u "$OUT" >/dev/null 2>&1 || true
  "$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
fi
touch "$DEST"
killall usernoted NotificationCenter >/dev/null 2>&1 || true
echo "Installed $DEST"
