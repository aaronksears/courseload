#!/bin/sh
# Builds the formula drawing with these cases and runs them. With a file name, also saves a picture of them all.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/math" "$here/main.swift" "$here/../../../ios/Core/MathText.swift" "$here/../../../ios/Glass/Native.swift"
"$out/math" "$@"
