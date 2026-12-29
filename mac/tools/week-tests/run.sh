#!/bin/sh
# Builds design B's week and day rules with these cases and runs them.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
root="$here/../../.."
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
swiftc -enable-bare-slash-regex -o "$out/week" "$here/main.swift" "$root/mac/Sources/CourseLoad/B/Work/WeekPlan.swift" "$root/mac/Sources/CourseLoad/B/ColorHex.swift" "$root/mac/Sources/CourseLoad/B/Work/WorkSort.swift" "$root/mac/Sources/CourseLoad/B/Work/DayPlan.swift" "$root/ios/Core/SchoolData.swift" "$root/ios/Core/BlockTime.swift" "$root/ios/Core/Todo.swift" "$root/ios/Core/ScheduleData.swift" "$root/ios/Core/TermStatus.swift" "$root/ios/Core/Lectures.swift" "$root/ios/Core/NoteStore.swift" "$root/ios/Core/NoteText.swift" "$root/ios/Shared/APIClient.swift" "$root/ios/Shared/SharedStore.swift" "$root/ios/Shared/DueSoon.swift" "$root/ios/Shared/Today.swift" "$root/ios/Shared/Schedule.swift" "$root/ios/Core/Kinds.swift" "$root/ios/Shared/Models.swift"
"$out/week"
