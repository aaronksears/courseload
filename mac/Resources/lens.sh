#!/bin/bash
# Compiles lens.metal, and film.metal from ios/Glass (the iPhone app compiles its own copy). Only needed after changing them, and needs Xcode with its Metal toolchain.
set -euo pipefail
cd "$(dirname "$0")"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
for f in lens film; do
  from=$f.metal; [[ $f == film ]] && from=../../ios/Glass/film.metal
  xcrun metal -c -mmacosx-version-min=26.0 -fno-fast-math -o "$T/$f.air" $from
  xcrun metal -o $f.metallib "$T/$f.air" -mmacosx-version-min=26.0
done
ls -l lens.metallib film.metallib
