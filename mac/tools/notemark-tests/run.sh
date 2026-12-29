#!/bin/sh
# Builds B/Study/NoteMarks.swift with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 5 -o "$out/t" "$here/main.swift" "$here/../../Sources/CourseLoad/B/Study/NoteMarks.swift" "$here/../../../ios/Core/NoteText.swift"
"$out/t"
