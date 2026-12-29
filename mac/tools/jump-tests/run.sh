#!/bin/sh
# Builds Sources/CourseLoad/B/Jump.swift with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
src="$here/../../Sources/CourseLoad"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/up" "$here/main.swift" "$src/B/Jump.swift"
"$out/up"
