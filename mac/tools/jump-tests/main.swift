import Foundation
var bad = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { bad += 1 } }
let all = ["Today", "Week", "Organic Chemistry", "Linear Algebra", "Café reading", "Problem set 6", "Reorganize notes", "Lab report", "Todos to add"]
func top(_ q: String) -> [String] { Jump.rank(q, all) { ($0, $0 == "Problem set 6" ? "Organic Chemistry, due Thu" : "") } }
check("an exact title is first", top("today").first == "Today")
check("the start of a word", top("org").first == "Organic Chemistry")
check("words in any order", top("chem org").first == "Organic Chemistry")
check("initials", top("la").contains("Linear Algebra"))
check("accents don't matter", top("cafe").first == "Café reading")
check("punctuation doesn't matter", top("problem-set").first == "Problem set 6")
check("the class finds its work, after the class", top("organic") .firstIndex(of: "Organic Chemistry")! < top("organic").firstIndex(of: "Problem set 6")!)
check("nothing matches nonsense", top("zzz").isEmpty)
check("an empty search keeps the order", top("") == all)
check("spaces only is empty too", top("   ") == all)
check("the limit holds", Jump.rank("", Array(0..<50), limit: 12) { ("\($0)", "") }.count == 12)
func cut(_ q: String, _ t: String) -> String { Jump.excerpt(q, t) ?? "nil" }
check("the words found are marked", cut("this is a test", "hey! This is a test\nsecond line") == "hey! [This is a test] second line")
check("a phrase broken over two lines", cut("a test", "hey! this is a\ntest") == "hey! this is [a test]")
check("words apart are each marked", cut("attack rate", "rate = k\nbackside attack") == "[rate] = k backside [attack]")
check("a whole phrase beats its words", cut("is it", "is an item, is it") == "is an item, [is it]")
let long = String(repeating: "filler ", count: 40) + "the nucleophile attacks" + String(repeating: " more", count: 60)
check("a match deep in a page starts near it", cut("nucleophile", long).hasPrefix("…filler") && cut("nucleophile", long).contains("the [nucleophile] attacks") && cut("nucleophile", long).distance(from: cut("nucleophile", long).startIndex, to: cut("nucleophile", long).firstIndex(of: "[")!) < 30)
check("and stops", cut("nucleophile", long).count < 180)
check("accents don't matter in text", cut("cafe", "the Café reading") == "the [Café] reading")
check("brackets in the text aren't marks", cut("rate", "rate [Nu]") == "[rate] (Nu)")
check("formatting isn't shown", cut("rate", "## The **rate** is <mark class=\"y\">fast</mark>") == "The [rate] is fast")
check("less than is kept", cut("pka", "pKa < 5 and > 2") == "[pKa] < 5 and > 2")
check("not there", Jump.excerpt("zzz", "hey") == nil && Jump.excerpt("", "hey") == nil)
print(bad == 0 ? "All passed" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
