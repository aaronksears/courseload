#!/bin/sh
# Builds design B's colors with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
src="$here/../../Sources/CourseLoad"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/up" "$here/main.swift" "$src/B/Ink.swift" "$src/B/Look.swift" "$src/B/Backdrop.swift" "$src/B/ColorHex.swift"
"$out/up"
