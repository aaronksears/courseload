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
print(bad == 0 ? "All passed" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
