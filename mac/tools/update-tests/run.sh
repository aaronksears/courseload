#!/bin/sh
# Builds the server update follower with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -enable-bare-slash-regex -o "$out/t" "$here/main.swift" "$root/mac/Sources/CourseLoad/B/Settings/UpdateWatch.swift"
"$out/t"
