#!/bin/sh
# Builds design B's colors with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
src="$here/../../Sources/CourseLoad"
glass="$here/../../../ios/Glass"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/up" "$here/main.swift" "$glass/Native.swift" "$glass/Ink.swift" "$glass/Look.swift" "$glass/Backdrop.swift" "$glass/Sky.swift" "$glass/Effect.swift" "$src/B/ColorHex.swift"
"$out/up"
