#!/bin/sh
# Builds ios/Core/NoteMarks.swift with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 5 -o "$out/t" "$here/main.swift" "$here/../../../ios/Core/NoteMarks.swift" "$here/../../../ios/Core/NoteText.swift"
"$out/t"
