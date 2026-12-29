import Foundation

// Inline code and formulas: on, off, empty pairs and several lines. [ ] is the selection and | the cursor.
var failed = 0
func parts(_ s: String) -> (String, NSRange) {
    let t = s as NSString, a = t.range(of: s.contains("|") ? "|" : "⟦"), b = t.range(of: "⟧")
    return b.location == NSNotFound ? (t.replacingCharacters(in: a, with: ""), NSRange(location: a.location, length: 0)) : (s.replacingOccurrences(of: "⟦", with: "").replacingOccurrences(of: "⟧", with: ""), NSRange(location: a.location, length: b.location - a.location - 1))
}
func check(_ name: String, _ ok: Bool, _ got: Any = "") { print(ok ? "ok   " : "FAIL ", name, ok ? "" : "\(got)"); if !ok { failed += 1 } }
func test(_ name: String, _ k: NoteText.Kind, _ from: String, _ to: String) {
    let (t, s) = parts(from), want = parts(to), got = NoteMarks.toggle(t, s, k)
    check(name, got.text == want.0 && got.selection == want.1, got)
}
test("code on", .code, "use ⟦git push⟧ now", "use ⟦`git push`⟧ now")
test("code off again", .code, "use ⟦`git push`⟧ now", "use ⟦git push⟧ now")
test("code off from the cursor", .code, "use `git| push` now", "use git| push now")
test("spaces stay outside", .code, "use⟦ x ⟧now", "use ⟦`x`⟧ now")
test("nothing selected starts a pair", .code, "use | now", "use `|` now")
test("an empty pair goes away", .code, "use `|` now", "use | now")
test("overlapping code becomes one", .code, "a `b ⟦c` d⟧ e", "a ⟦`b c d`⟧ e")
test("several lines become a block", .code, "x\n⟦a = 1\nb = 2⟧\ny", "x\n⟦```\na = 1\nb = 2\n```⟧\ny")
test("a block comes undone", .code, "x\n⟦```\na = 1\nb = 2\n```⟧\ny", "x\n⟦a = 1\nb = 2⟧\ny")
test("formula on", .math, "so ⟦x^2⟧ is", "so ⟦$x^2$⟧ is")
test("formula off", .math, "so ⟦$x^2$⟧ is", "so ⟦x^2⟧ is")
test("formula off from the cursor", .math, "so $x|^2$ is", "so x|^2 is")
test("double marks come off together", .math, "so $$x|$$", "so x|")
test("an empty formula", .math, "|", "$|$")
test("a formula on each line", .math, "⟦a^2\n\nb^2⟧", "⟦$a^2$\n\n$b^2$⟧")
test("and off", .math, "⟦$a^2$\n\n$b^2$⟧", "⟦a^2\n\nb^2⟧")
test("on a later line", .math, "one\ntwo ⟦é^2⟧", "one\ntwo ⟦$é^2$⟧")
test("prices aren't formulas", .math, "costs $5 and ⟦x⟧", "costs $5 and ⟦$x$⟧")
func past(_ s: String, _ c: String) -> Bool { let (t, r) = parts(s); return NoteMarks.stepsPast(t, r.location, c) }
check("typing the closing mark steps past it", past("$x|$", "$") && past("`x|`", "`"))
check("but not in the middle, or an empty pair", !past("$x|y$", "$") && !past("`|`", "`") && !past("x|", "$"))
check("deleting an empty pair takes both", NoteMarks.emptyPair("a $$ b", 3) == NSRange(location: 2, length: 2) && NoteMarks.emptyPair("a $x$ b", 3) == nil && NoteMarks.emptyPair("```", 1) == nil)

// Blocks of code.
func line(_ s: String) -> String? { let (t, r) = parts(s); guard let x = NoteMarks.newLine(t, r.location) else { return nil }; return (x.text as NSString).replacingCharacters(in: NSRange(location: x.at, length: 0), with: "|") }
func close(_ s: String) -> String? { let (t, r) = parts(s); guard let x = NoteMarks.closes(t, r.location, "`") else { return nil }; return (x.text as NSString).replacingCharacters(in: NSRange(location: x.at, length: 0), with: "|") }
check("Return after ``` closes the block", line("a\n```|\nb") == "a\n```\n|\n```\nb", line("a\n```|\nb") as Any)
check("with a language too", line("```swift|") == "```swift\n|\n```")
check("Return inside keeps the indent", line("```\n  x = 1|\n```") == "```\n  x = 1\n  |\n```")
check("a dash in code isn't a list", line("```\n- x|\n```") == "```\n- x\n|\n```")
check("Return after the end leaves the block", line("```\nx\n```|") == "```\nx\n```\n|")
check("outside a block it does nothing", line("- x|") == nil && line("```\nx\n```\ny|") == nil)
check("typing the closing ``` uses the one that's there", close("```\nx\n``|\n```\ny") == "```\nx\n```|\ny", close("```\nx\n``|\n```\ny") as Any)
check("but not in the middle of code", close("```\n``|\nx\n```") == nil && close("``|") == nil)
test("code off inside a block", .code, "a\n```\nx| = 1\n```\nb", "a\nx| = 1\nb")
test("no formulas inside a block", .math, "```\nx|\n```", "```\nx|\n```")
check("nothing inside a block is a formula", NoteMarks.around("```\necho $$\n```", NSRange(location: 10, length: 0), .math) == nil)
check("``` on one line is only that line", NoteText.fenced(["```x```", "y"]).isEmpty && NoteText.fenced(["```js", "y", "```", "z"]) == [0, 1, 2] && NoteText.fenced(["```", "y"]) == [0, 1])
if failed > 0 { print("\(failed) failed"); exit(1) }
