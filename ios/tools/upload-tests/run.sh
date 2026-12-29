#!/bin/sh
# Builds App/PartUpload.swift with these cases and runs them on the Mac.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
ios="$here/../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -o "$out/up" "$here/main.swift" "$ios/App/PartUpload.swift" \
  "$ios/Shared/APIClient.swift" "$ios/Shared/SharedStore.swift" "$ios/Shared/Models.swift" "$ios/Shared/DueSoon.swift" \
  "$ios/Shared/Today.swift" "$ios/Shared/Schedule.swift"
"$out/up"
