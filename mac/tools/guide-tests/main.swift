import Foundation

// Stands in for the real type, which comes with the whole data layer.
struct StudyGuide { struct LectureLink { var recording_id: String, title: String } }

// How a study guide is cut into parts, what a test covers, and which files come along with a lecture.
var failed = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failed += 1 } }
let p = GuideText.parts("# Midterm 2\n\nIntro.\n\n## The **big** ideas\nOne.\n\n### Smaller\nStill one.\n```\n## not a heading\n```\n## Empty\n## Rates ##\nTwo.")
check("cut at the main headings", p.map(\.title) == ["Midterm 2", "The big ideas", "Rates"])
check("smaller headings and code stay inside", p[1].body.contains("### Smaller") && p[1].body.contains("## not a heading"))
check("parts are numbered in order", p.map(\.id) == [0, 1, 2])
check("no headings at all is one part", GuideText.parts("Just words.").map(\.title) == [""] && GuideText.parts("").isEmpty)
check("a test covers its first day but not the test's", GuideText.covers("2027-01-10", "2027-01-10", "2027-01-20") && !GuideText.covers("2027-01-20", "2027-01-10", "2027-01-20") && GuideText.covers("2020-01-01", nil, nil))
let all: [(id: String, date: String?, usable: Bool)] = [("s", "2027-01-11", true), ("photo", "2027-01-11", false), ("t", "2027-01-13", true), ("old", nil, true)]
check("picking a lecture brings its readable files", GuideText.files(["old"], lecture: "2027-01-11", on: true, all: all) == ["old", "s"])
check("picking it twice doesn't add them twice", GuideText.files(["s"], lecture: "2027-01-11", on: true, all: all) == ["s"])
check("leaving it out takes only its own", GuideText.files(["old", "s", "t"], lecture: "2027-01-11", on: false, all: all) == ["old", "t"])
let l = ["L1": StudyGuide.LectureLink(recording_id: "r", title: "Lecture 14")]
check("a moment becomes a link", guideLinks("See [L1 12:34].", l, joined: ", ") == "See [Lecture 14, 12:34](https://lecture.courseload.invalid/L1/754).")
check("hours count too, and a time isn't needed", guideLinks("[L1 1:00:01] [L1]", l) == "[Lecture 14 · 1:00:01](https://lecture.courseload.invalid/L1/3601) [Lecture 14](https://lecture.courseload.invalid/L1)")
check("a lecture that's gone is just its name", guideLinks("[L9 0:05]", l) == "`L9 · 0:05`")
if failed > 0 { print("\(failed) failed"); exit(1) }
