#!/bin/sh
# Builds the concept map's physics with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -enable-bare-slash-regex -O -o "$out/map" "$here/main.swift" "$root/mac/Sources/CourseLoad/B/Class/MapSim.swift" "$root/mac/Sources/CourseLoad/B/ColorHex.swift" "$root/ios/Core/TopicData.swift" "$root/ios/Core/NoteText.swift" "$root/ios/Core/Lectures.swift" "$root/ios/Core/SchoolData.swift" "$root/ios/Core/Kinds.swift" "$root/ios/Core/TermStatus.swift" "$root/ios/Core/ScheduleData.swift" "$root/ios/Core/BlockTime.swift" "$root/ios/Core/NoteStore.swift" "$root/ios/Shared/APIClient.swift" "$root/ios/Shared/SharedStore.swift" "$root/ios/Shared/DueSoon.swift" "$root/ios/Shared/Today.swift" "$root/ios/Shared/Schedule.swift" "$root/ios/Shared/Models.swift"
"$out/map"
