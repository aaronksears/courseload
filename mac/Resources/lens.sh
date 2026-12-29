#!/bin/bash
# Compiles lens.metal. Only needed after changing it, and needs Xcode with its Metal toolchain.
set -euo pipefail
cd "$(dirname "$0")"
T="$(mktemp -d)"
xcrun metal -c -mmacosx-version-min=26.0 -fno-fast-math -o "$T/lens.air" lens.metal
xcrun metal -o lens.metallib "$T/lens.air" -mmacosx-version-min=26.0
rm -rf "$T"
ls -l lens.metallib
