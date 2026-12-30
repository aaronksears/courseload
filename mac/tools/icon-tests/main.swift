import AppKit
var bad = 0
func ok(_ n: String, _ v: Bool, _ got: Any = "") { if !v { bad += 1; print("FAIL ", n, got) } }
ok("no two share a name", Set(ClassIcon.all.map(\.id)).count == ClassIcon.all.count)
for i in ClassIcon.all {
    ok("\(i.id) has a picture", NSImage(systemSymbolName: i.symbol, accessibilityDescription: nil) != nil)
    ok("\(i.id) is a name the server takes", i.id.wholeMatch(of: /[a-z0-9-]{1,40}/) != nil)
}
for (name, code, want) in [("Organic Chemistry", "CHEM 231", "flask"), ("Creative Writing", "WRTG 2100", "pencil"), ("Intro to Psychology", "PSY 1010", "brain"), ("Linear Algebra", "MATH 2270", "function"), ("Western Civilization", "HIST 1500", "columns"),
    ("Principles of Microeconomics", "ECON 110", "trend"), ("Microbiology", "MMBIO 240", "microbe"), ("Physics for Engineers", "PHSCS 121", "gears"), ("Computer Science 1", "CS 142", "laptop"), ("General Biology", "BIO 130", "leaf"), ("Statistics", "STAT 121", "chart"),
    ("Section 4", "ECON 100", "trend"), ("Español", "SPAN 101", "closed"), ("Spanish 2", "", "letters"), ("Article Seminar", "", "teaching"), ("Zzz", "", "closed")] {
    let g = ClassIcon.guess(name: name, code: code); ok("\(name), \(code)", g.id == want, "\(g.id), not \(want)")
}
print(bad == 0 ? "All passed (\(ClassIcon.all.count) icons)" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
