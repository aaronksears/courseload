#!/bin/sh
# Builds Core/QuickAddParser.swift with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
swiftc -O -o "$out/qa" "$here/main.swift" "$here/../../Core/QuickAddParser.swift"
"$out/qa"
rm -rf "$out"
