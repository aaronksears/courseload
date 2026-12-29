#!/bin/sh
# Builds design B's week rules with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/week" "$here/main.swift" "$root/mac/Sources/CourseLoad/B/Work/WeekPlan.swift" "$root/mac/Sources/CourseLoad/B/ColorHex.swift" "$root/ios/Core/SchoolData.swift" "$root/ios/Core/Kinds.swift" "$root/ios/Shared/Models.swift"
"$out/week"
