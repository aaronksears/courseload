import Foundation

/// Inline code and formulas in a note: `code` and $formula$, written the same way Obsidian does.
enum NoteMarks {
    typealias Kind = NoteText.Kind
    private static func mark(_ k: Kind) -> String { k == .code ? "`" : "$" }
    private static let space = CharacterSet.whitespacesAndNewlines

    /// A formula on a line, with both pairs of marks when it's written $$like this$$.
    static func whole(_ x: NoteText.Span, _ line: NSString) -> (from: Int, to: Int) {
        x.kind == .math && x.from > 0 && x.to < line.length && line.character(at: x.from - 1) == 36 && line.character(at: x.to) == 36 ? (x.from - 1, x.to + 1) : (x.from, x.to)
    }

    /// The code or formula around the cursor. `a` to `b` is what's between the marks; they're equal in an empty pair.
    static func around(_ text: String, _ sel: NSRange, _ k: Kind) -> (from: Int, a: Int, b: Int, to: Int)? {
        let t = text as NSString, lines = t.lineRange(for: NSRange(location: sel.location, length: 0)), line = t.substring(with: lines).trimmingCharacters(in: .newlines) as NSString
        let s = sel.location - lines.location, e = s + sel.length, o = lines.location
        guard e <= line.length else { return nil }
        for x in NoteText.spans(line as String) where x.kind == k {
            let w = whole(x, line)
            if sel.length == 0 ? w.from < s && s < w.to : w.from <= s && e <= w.to { return (o + w.from, o + x.a, o + x.b, o + w.to) }
        }
        let c = unichar(k == .code ? 96 : 36)
        func at(_ i: Int) -> Bool { i >= 0 && i < line.length && line.character(at: i) == c }
        if sel.length == 0, at(s - 1), at(s), !at(s - 2), !at(s + 1) { return (o + s - 1, o + s, o + s, o + s + 1) }
        return nil
    }

    /// Turns code or a formula on for the selection, or off when it already is. Nothing selected starts an empty pair.
    static func toggle(_ text: String, _ sel: NSRange, _ k: Kind) -> (text: String, selection: NSRange) {
        let t = text as NSString, m = mark(k)
        if let x = around(text, sel, k) {
            let inside = t.substring(with: NSRange(location: x.a, length: x.b - x.a)), n = (inside as NSString).length
            let a = min(max(0, sel.location - x.a), n), b = min(max(0, NSMaxRange(sel) - x.a), n)
            return (t.replacingCharacters(in: NSRange(location: x.from, length: x.to - x.from), with: inside), NSRange(location: x.from + a, length: b - a))
        }
        var a = sel.location, b = NSMaxRange(sel)
        func blank(_ i: Int) -> Bool { Unicode.Scalar(t.character(at: i)).map(space.contains) ?? false }
        while a < b, blank(a) { a += 1 }
        while b > a, blank(b - 1) { b -= 1 }
        if a == b { return (t.replacingCharacters(in: NSRange(location: sel.location, length: 0), with: m + m), NSRange(location: sel.location + 1, length: 0)) }
        let picked = t.substring(with: NSRange(location: a, length: b - a))
        if picked.contains("\n") { return several(t, a, b, k) }
        // Take in any it overlaps, so no half pair is left behind.
        let lines = t.lineRange(for: NSRange(location: a, length: 0)), line = t.substring(with: lines).trimmingCharacters(in: .newlines) as NSString
        for x in NoteText.spans(line as String) where x.kind == k {
            let w = whole(x, line)
            if lines.location + w.from < b, lines.location + w.to > a { a = min(a, lines.location + w.from); b = max(b, lines.location + w.to) }
        }
        let new = m + t.substring(with: NSRange(location: a, length: b - a)).replacingOccurrences(of: m, with: "") + m
        return new.count == 2 ? (text, sel) : (t.replacingCharacters(in: NSRange(location: a, length: b - a), with: new), NSRange(location: a, length: (new as NSString).length))
    }
    /// Several lines: a block of code, or a formula on each line.
    private static func several(_ t: NSString, _ a: Int, _ b: Int, _ k: Kind) -> (text: String, selection: NSRange) {
        var r = t.lineRange(for: NSRange(location: a, length: b - a)); if r.length > 0, t.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
        var lines = t.substring(with: r).components(separatedBy: "\n")
        if k == .code {
            if lines.count > 2, lines[0].hasPrefix("```"), lines[lines.count - 1] == "```" { lines = Array(lines[1..<lines.count - 1]) } else { lines = ["```"] + lines + ["```"] }
        } else {
            let on = lines.allSatisfy { l in let x = l.trimmingCharacters(in: space); return x.isEmpty || x.count > 2 && x.hasPrefix("$") && x.hasSuffix("$") }
            lines = lines.map { l in
                let x = l.trimmingCharacters(in: space); guard !x.isEmpty else { return l }
                return on ? String(x.dropFirst().dropLast()) : "$" + x.replacingOccurrences(of: "$", with: "") + "$"
            }
        }
        let new = lines.joined(separator: "\n")
        return (t.replacingCharacters(in: r, with: new), NSRange(location: r.location, length: (new as NSString).length))
    }

    /// Typing the closing mark when it's already there steps past it.
    static func stepsPast(_ text: String, _ at: Int, _ typed: String) -> Bool {
        guard typed == "`" || typed == "$", let x = around(text, NSRange(location: at, length: 0), typed == "`" ? .code : .math) else { return false }
        return x.b == at && x.a < x.b && x.to == at + 1
    }
    /// Deleting the first mark of an empty pair takes both.
    static func emptyPair(_ text: String, _ at: Int) -> NSRange? {
        for k in [Kind.code, .math] { if let x = around(text, NSRange(location: at, length: 0), k), x.a == x.b { return NSRange(location: x.from, length: 2) } }
        return nil
    }
}
