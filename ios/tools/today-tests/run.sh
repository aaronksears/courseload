#!/bin/sh
# Builds Shared/Today.swift with these cases and runs them. No server needed.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
shared="$here/../../Shared"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -swift-version 5 -o "$out/t" "$here/main.swift" "$shared/Today.swift" "$shared/DueSoon.swift" "$shared/Schedule.swift" \
  "$shared/Models.swift" "$shared/APIClient.swift" "$shared/SharedStore.swift"
"$out/t"
