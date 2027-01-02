#!/bin/sh
# Plays with the home page's effects at random, much faster than anyone could, and checks nothing breaks.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -O -o "$out/up" "$here/main.swift" "$here/../../../ios/Glass/Effect.swift"
"$out/up"
