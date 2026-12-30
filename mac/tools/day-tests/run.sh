#!/bin/sh
# Checks the date helpers against Apple's own formatter and calendar, in several time zones.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
sh="$root/ios/Shared" core="$root/ios/Core"
swiftc -enable-bare-slash-regex -O -o "$out/day" "$here/main.swift" "$root/mac/Sources/CourseLoad/B/ColorHex.swift" "$core/TopicData.swift" "$core/NoteText.swift" "$core/Lectures.swift" "$core/SchoolData.swift" "$core/Kinds.swift" "$core/TermStatus.swift" "$core/ScheduleData.swift" "$core/BlockTime.swift" "$core/NoteStore.swift" "$sh/APIClient.swift" "$sh/SharedStore.swift" "$sh/DueSoon.swift" "$sh/Today.swift" "$sh/Schedule.swift" "$sh/Models.swift"
for zone in America/Denver America/New_York Asia/Kolkata Pacific/Auckland America/Sao_Paulo UTC; do TZ=$zone "$out/day" "$zone"; done
