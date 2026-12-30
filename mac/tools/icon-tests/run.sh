#!/bin/sh
# Builds the class icons with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -enable-bare-slash-regex -o "$out/t" "$here/main.swift" "$root/ios/Core/ClassIcon.swift" "$root/ios/Shared/Models.swift"
"$out/t"
