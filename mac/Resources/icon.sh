#!/usr/bin/env bash
# Draws the Mac's Liquid Glass icon from the iPhone's, ios/App/GlassIcon.icon (edit it in Icon Composer).
# Needs Xcode, so the pictures are kept in the repo and build.sh only copies them.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
TOOL="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/main.swift" <<'S'
import AppKit
// The Mac's icons are 824 wide in a picture of 1024, with a soft shadow.
let a = CommandLine.arguments, art = NSImage(contentsOfFile: a[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: CGColor(gray: 0, alpha: 0.28))
c.draw(art, in: CGRect(x: 100, y: 100, width: 824, height: 824))
try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
S
swiftc -o "$TMP/frame" "$TMP/main.swift"
for look in Default Dark; do
  "$TOOL" ../../ios/App/GlassIcon.icon --export-image --output-file "$TMP/$look.png" --platform macOS --rendition "$look" --width 824 --height 824 --scale 1 >/dev/null
  [[ "$look" == Dark ]] && name=GlassIcon-Dark || name=GlassIcon
  "$TMP/frame" "$TMP/$look.png" "$name.png"
done
