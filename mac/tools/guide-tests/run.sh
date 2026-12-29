#!/bin/sh
# Builds design B's study guide rules with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
sed -n '/^func guideLinks/,/^}/p' "$root/ios/Core/StudyPlan.swift" > "$out/links.swift"
grep -q guideLinks "$out/links.swift"
swiftc -enable-bare-slash-regex -o "$out/guide" "$here/main.swift" "$out/links.swift" "$root/mac/Sources/CourseLoad/B/Class/GuideText.swift" "$root/ios/Core/NoteText.swift"
"$out/guide"
