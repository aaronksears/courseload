#!/bin/sh
# Builds App/Native/QuickAddParser.swift with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
swiftc -O -o "$out/qa" "$here/main.swift" "$here/../../App/Native/QuickAddParser.swift"
"$out/qa"
rm -rf "$out"
