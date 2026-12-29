import Foundation

/// What a note's Markdown means: which words are bold, italic or highlighted, and what each line is
/// (the website's lib/noteText.js, with the same rules and results). The reading view, the editor and
/// the formatting buttons all use this. Only Foundation here, so ios/tools/note-tests can check it.
/// Positions are UTF-16, like NSString and UITextView.
enum NoteText {
    /// Yellow is Obsidian's own ==highlight==. The others are saved as <mark style="background: ...">,
    /// which Obsidian shows in color too.
    enum Highlight: String, CaseIterable {
        case yellow, green, blue, pink, orange, purple
        var hex: String {
            switch self {
            case .yellow: return "#FFF3A3A6"
            case .green: return "#BBFABBA6"
            case .blue: return "#ADCCFFA6"
            case .pink: return "#FFB8EBA6"
            case .orange: return "#FFB86CA6"
            case .purple: return "#D2B3FFA6"
            }
        }

        /// The closest of our colors to a <mark> tag's own, whoever wrote it.
        static func from(_ attributes: String) -> Highlight {
            let s = attributes.lowercased()
            if let named = allCases.first(where: { s.contains($0.rawValue) }) { return named }
            if s.contains("cyan") { return .blue }
            if s.contains("red") { return .pink }
            guard let r = s.range(of: "#([0-9a-f]{6}|[0-9a-f]{3})", options: .regularExpression) else { return .yellow }
            var h = String(s[r].dropFirst())
            if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
            func rgb(_ x: String) -> [Int] { let v = Int(x, radix: 16) ?? 0; return [v >> 16, (v >> 8) & 255, v & 255] }
            let c = rgb(h)
            func far(_ k: Highlight) -> Int { zip(rgb(String(k.hex.dropFirst().prefix(6))), c).reduce(0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) } }
            return allCases.reduce(.yellow) { far($1) < far($0) ? $1 : $0 }
        }
    }

    enum Style: Equatable { case bold, italic, highlight(Highlight) }
    enum Kind { case bold, italic, strike, highlight, code, math, wiki, embed, image, link, url, esc, comment }

    /// `from` to `to` is all of it with its marks; `a` to `b` is only the words.
    struct Span {
        var kind: Kind
        var from: Int, to: Int, a: Int, b: Int
        var color: Highlight?
        var href: String?
        var tag = false
        /// Nothing inside is formatted.
        var whole: Bool { [.code, .math, .wiki, .embed, .image, .url, .esc, .comment].contains(kind) }
        func holds(_ s: Int, _ e: Int) -> Bool { a <= s && e <= b }
    }

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static let esc = re(#"\\([!-/:-@\[-`{-~])"#), code = re(#"(`+)([^`\n]+)\1(?!`)"#), math = re(#"\$(?=\S)([^$\n]*[^\s$])\$(?!\d)"#)
    private static let comment = re(#"%%[^\n]*?%%"#), mark = re(#"<mark((?:\s[^>\n]*)?)>([^\n]*?)</mark>"#, .caseInsensitive)
    private static let equals = re(#"==(?=[^\s=])([^\n]*?[^\s=])=="#), strike = re(#"~~(?=[^\s~])([^\n]*?[^\s~])~~"#)
    private static let url = re(#"https?://[^\s<>)\]]*[^\s<>)\].,;:!?'"*=~_]"#), bold = re(#"\*\*(?=[^\s*]|\*[^\s*])([^\n]*?\S)\*\*(?!\*)"#)
    private static let bold2 = re(#"__(?=[^\s_])([^\n]*?\S)__(?!\w)"#), italic2 = re(#"_(?=[^\s_])([^_\n]*[^\s_])_(?!\w)"#)
    private static let wiki = re(#"(!?)\[\[([^\]|\n]+)(\|[^\]\n]*)?\]\]"#), link = re(#"(!?)\[([^\]\n]*)\]\(([^)\s]+)\)"#)
    private static let space = CharacterSet.whitespacesAndNewlines

    private static func isSpace(_ c: unichar) -> Bool { Unicode.Scalar(c).map(space.contains) ?? false }
    private static func isWord(_ c: unichar) -> Bool { (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || c == 95 }
    /// A letter, digit or apostrophe; half of a character outside the basic plane counts.
    private static func isLetter(_ c: unichar) -> Bool {
        c == 39 || c == 0x2019 || (Unicode.Scalar(c).map(CharacterSet.alphanumerics.contains) ?? false)
    }

    private static func italicEnd(_ s: NSString, _ i: Int, _ end: Int) -> Int? {
        let star: unichar = 42
        guard i + 1 < end, s.character(at: i + 1) != star, !isSpace(s.character(at: i + 1)) else { return nil }
        var j = i + 1
        while j < end {
            let c = s.character(at: j)
            if c == 10 { return nil }
            if c == 92 { j += 2; continue }
            if c == star, j + 1 < end, s.character(at: j + 1) == star {
                let rest = NSRange(location: j + 2, length: max(0, end - j - 2))
                let k = rest.length > 0 ? s.range(of: "**", range: rest).location : NSNotFound
                j = (k == NSNotFound ? j : k) + 2
                continue
            }
            if c == star, !isSpace(s.character(at: j - 1)) { return j }
            j += 1
        }
        return nil
    }

    private static func spanAt(_ s: NSString, _ i: Int, _ end: Int) -> Span? {
        func at(_ r: NSRegularExpression) -> NSTextCheckingResult? {
            r.firstMatch(in: s as String, options: .anchored, range: NSRange(location: i, length: end - i))
        }
        func span(_ kind: Kind, _ m: NSTextCheckingResult, _ open: Int, _ close: Int) -> Span {
            Span(kind: kind, from: i, to: i + m.range.length, a: i + open, b: i + m.range.length - close)
        }
        let afterWord = i > 0 && isWord(s.character(at: i - 1))
        switch s.character(at: i) {
        case 42: // *
            if let m = at(bold) { return span(.bold, m, 2, 2) }
            if i + 1 < end, s.character(at: i + 1) == 42 { return nil }
            return italicEnd(s, i, end).map { Span(kind: .italic, from: i, to: $0 + 1, a: i + 1, b: $0) }
        case 95: // _
            if afterWord { return nil }
            if let m = at(bold2) { return span(.bold, m, 2, 2) }
            return at(italic2).map { span(.italic, $0, 1, 1) }
        case 91, 33: // [ !
            if let w = at(wiki) {
                let bang = w.range(at: 1).length, target = w.range(at: 2).length
                let label = w.range(at: 3).location == NSNotFound ? 0 : w.range(at: 3).length
                let named = bang == 0 && label > 1
                return span(bang > 0 ? .embed : .wiki, w, bang + 2 + (named ? target + 1 : 0), 2 + (named ? 0 : label))
            }
            guard let m = at(link), m.range(at: 1).length > 0 || m.range(at: 2).length > 0 else { return nil }
            let to = s.substring(with: m.range(at: 3))
            var x = span(m.range(at: 1).length > 0 ? .image : .link, m, m.range(at: 1).length + 1, m.range(at: 3).length + 3)
            x.href = to.range(of: #"^(https?://|mailto:)"#, options: [.regularExpression, .caseInsensitive]) != nil ? to : nil
            return x
        case 104: // h
            guard !afterWord, let m = at(url) else { return nil }
            var x = span(.url, m, 0, 0)
            x.href = s.substring(with: m.range)
            return x
        case 60: // <
            guard let m = at(mark) else { return nil }
            var x = span(.highlight, m, m.range(at: 1).length + 6, 7)
            x.color = .from(s.substring(with: m.range(at: 1)))
            x.tag = true
            return x
        case 61: // =
            guard let m = at(equals) else { return nil }
            var x = span(.highlight, m, 2, 2)
            x.color = .yellow
            return x
        case 92: return at(esc).map { span(.esc, $0, 1, 0) }
        case 96: return at(code).map { span(.code, $0, $0.range(at: 1).length, $0.range(at: 1).length) }
        case 36: return at(math).map { span(.math, $0, 1, 1) }
        case 37: return at(comment).map { span(.comment, $0, 0, 0) }
        case 126: return at(strike).map { span(.strike, $0, 2, 2) }
        default: return nil
        }
    }

    /// The formatting in one line, outermost first.
    static func spans(_ line: String) -> [Span] {
        let s = line as NSString
        var out: [Span] = []
        func scan(_ from: Int, _ end: Int) {
            var i = from
            while i < end {
                guard let x = spanAt(s, i, end) else { i += 1; continue }
                out.append(x)
                if !x.whole { scan(x.a, x.b) }
                i = x.to
            }
        }
        scan(0, s.length)
        return out
    }

    /// The words of a line with the formatting around each, without the marks.
    static func runs(_ line: String) -> [(text: String, inside: [Span])] {
        let s = line as NSString, all = spans(line)
        var out: [(String, [Span])] = [], n = 0
        func add(_ a: Int, _ b: Int, _ inside: [Span]) {
            if b > a { out.append((s.substring(with: NSRange(location: a, length: b - a)), inside)) }
        }
        func walk(_ from: Int, _ to: Int, _ inside: [Span]) {
            var at = from
            while n < all.count, all[n].from < to {
                let x = all[n]
                n += 1
                add(at, x.from, inside)
                if x.kind == .esc { add(x.a, x.b, inside) }
                else if x.kind == .image, x.a == x.b { out.append(("Image", inside + [x])) }
                else if x.kind != .comment {
                    if x.whole { add(x.a, x.b, inside + [x]) } else { walk(x.a, x.b, inside + [x]) }
                    if x.kind == .embed { out.append((" (in Obsidian)", inside + [x])) }
                }
                at = x.to
            }
            add(at, to, inside)
        }
        walk(0, s.length, [])
        return out
    }

    // MARK: the formatting buttons

    private static let prefix = re(#"^\s*(?:>\s?)*(?:#{1,6} |[-*+] \[[ xX]\] |[-*+] |\d+[.)] )?"#)

    private struct Piece { var from: Int, line: NSString, s: Int, e: Int, spans: [Span] }

    private static func prefixLength(_ line: NSString) -> Int {
        prefix.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length))?.range.length ?? 0
    }

    /// The parts of a selection to format: one per line, without list marks or the spaces at each end.
    private static func pieces(_ t: NSString, _ start: Int, _ end: Int) -> [Piece] {
        var out: [Piece] = []
        let before = t.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: start)).location
        var from = before == NSNotFound ? 0 : before + 1
        while from <= end {
            let nl = t.range(of: "\n", range: NSRange(location: from, length: t.length - from)).location
            let to = nl == NSNotFound ? t.length : nl
            let line = t.substring(with: NSRange(location: from, length: to - from)) as NSString
            var s = max(start - from, prefixLength(line)), e = min(end - from, line.length)
            while s < e, isSpace(line.character(at: s)) { s += 1 }
            while e > s, isSpace(line.character(at: e - 1)) { e -= 1 }
            let all = spans(line as String)
            // Selecting **word** with its marks is selecting the word.
            for x in all where s < e && !x.whole && x.from <= s && e <= x.to { s = max(s, x.a); e = min(e, x.b) }
            out.append(Piece(from: from, line: line, s: s, e: e, spans: all))
            from = to + 1
        }
        return out
    }

    private static func matches(_ x: Span, _ style: Style) -> Bool {
        switch style {
        case .bold: return x.kind == .bold
        case .italic: return x.kind == .italic
        case .highlight: return x.kind == .highlight
        }
    }
    private static func marks(_ style: Style) -> (String, String) {
        switch style {
        case .bold: return ("**", "**")
        case .italic: return ("*", "*")
        case .highlight(.yellow): return ("==", "==")
        case .highlight(let c): return ("<mark style=\"background: \(c.hex);\">", "</mark>")
        }
    }

    /// Which formatting the cursor or selection is in, to show the buttons pressed.
    static func active(_ text: String, _ sel: NSRange) -> (bold: Bool, italic: Bool, highlight: Highlight?) {
        let t = text as NSString, start = sel.location, end = NSMaxRange(sel)
        var list = pieces(t, start, end)
        if start == end {
            list = list.prefix(1).map { Piece(from: $0.from, line: $0.line, s: start - $0.from, e: start - $0.from, spans: $0.spans) }
        } else { list = list.filter { $0.s < $0.e } }
        func on(_ k: Kind) -> Bool { !list.isEmpty && list.allSatisfy { p in p.spans.contains { $0.kind == k && $0.holds(p.s, p.e) } } }
        let color = list.first.flatMap { p in p.spans.last { $0.kind == .highlight && $0.holds(p.s, p.e) }?.color }
        return (on(.bold), on(.italic), on(.highlight) ? color : nil)
    }

    /// Bold, italic or a highlight color on or off for a selection, or for the word the cursor is in.
    static func toggle(_ text: String, _ sel: NSRange, _ style: Style) -> (text: String, selection: NSRange) {
        let t = text as NSString, start = sel.location, end = NSMaxRange(sel), caret = sel.length == 0
        let (open, close) = marks(style)
        let oLen = (open as NSString).length, cLen = (close as NSString).length
        let color: Highlight? = { if case .highlight(let c) = style { return c } else { return nil } }()
        func put(_ at: Int) -> NSRange { NSRange(location: at, length: 0) }
        var edits: [(a: Int, b: Int, s: String)] = []
        var list = pieces(t, start, end)
        if caret {
            var p = list[0]
            let at = start - p.from, first = prefixLength(p.line)
            p.s = at; p.e = at
            // Pressed twice with nothing typed between: take the empty marks away.
            var stars = 0
            while start - stars > 0, t.character(at: start - stars - 1) == 42 { stars += 1 }
            if start >= oLen, start + cLen <= t.length, t.substring(with: NSRange(location: start - oLen, length: oLen)) == open,
               t.substring(with: NSRange(location: start, length: cLen)) == close,
               color != nil || (style == .bold ? stars != 1 : stars % 2 == 1) {
                return (t.replacingCharacters(in: NSRange(location: start - oLen, length: oLen + cLen), with: ""), put(start - oLen))
            }
            // At the end of bold words, Bold means "stop here": step past the marks. Again steps back in.
            for x in p.spans where matches(x, style) && x.a != x.b && (color == nil || x.color == color) {
                if at == x.b { return (text, put(p.from + x.to)) }
                if at == x.to, at >= p.line.length || !isLetter(p.line.character(at: at)) { return (text, put(p.from + x.b)) }
            }
            if !p.spans.contains(where: { matches($0, style) && $0.holds(at, at) }) {
                while p.s > first, isLetter(p.line.character(at: p.s - 1)) { p.s -= 1 }
                while p.e < p.line.length, isLetter(p.line.character(at: p.e)) { p.e += 1 }
                if p.s == p.e {
                    if color != nil { return (text, sel) }
                    return (t.replacingCharacters(in: sel, with: open + close), put(start + oLen))
                }
            }
            list = [p]
        } else {
            list = list.filter { $0.s < $0.e }
        }
        guard !list.isEmpty else { return (text, sel) }

        func holder(_ p: Piece) -> Span? { p.spans.first { matches($0, style) && $0.holds(p.s, p.e) } }
        let off = list.allSatisfy { p in holder(p).map { color == nil || $0.color == color } ?? false }
        for i in list.indices {
            let from = list[i].from
            func edit(_ a: Int, _ b: Int, _ s: String) { edits.append((from + a, from + b, s)) }
            if let h = holder(list[i]) {
                if off || (color != nil && h.color != color) {
                    edit(h.from, h.a, off ? "" : open)
                    edit(h.b, h.to, off ? "" : close)
                }
                continue
            }
            // Half of something else can't be formatted: take all of it.
            var moved = true
            while moved {
                moved = false
                for x in list[i].spans {
                    let p = list[i]
                    if x.to <= p.s || p.e <= x.from || (p.s <= x.from && x.to <= p.e) || (x.holds(p.s, p.e) && !x.whole) { continue }
                    list[i].s = min(p.s, x.from)
                    list[i].e = max(p.e, x.to)
                    moved = true
                }
            }
            let p = list[i]
            edit(p.s, p.s, open)
            for x in p.spans where matches(x, style) && x.from >= p.s && x.to <= p.e {
                edit(x.from, x.a, "")
                edit(x.b, x.to, "")
            }
            edit(p.e, p.e, close)
        }
        let order = edits.enumerated().sorted { ($0.element.a, $0.offset) < ($1.element.a, $1.offset) }.map(\.element)
        var out = "", at = 0
        for (a, b, s) in order {
            out += t.substring(with: NSRange(location: at, length: max(0, a - at))) + s
            at = max(at, b)
        }
        out += t.substring(from: at)
        /// `after`: a mark added right here ends up before the cursor.
        func move(_ pos: Int, _ after: Bool) -> Int {
            var shift = 0
            for (a, b, s) in order where !(a > pos || (a == pos && !after)) { shift += (s as NSString).length - (min(b, pos) - a) }
            return pos + shift
        }
        if caret { return (out, put(move(start, start == list[0].from + list[0].s))) }
        let last = list[list.count - 1], a = move(list[0].from + list[0].s, true)
        return (out, NSRange(location: a, length: move(last.from + last.e, false) - a))
    }

    /// A colored highlight's tags are hidden while you type, so deleting has to step over them, and has
    /// to take them along with the last letter. The range to delete, or nil when plain deleting is right.
    static func deleteNearTags(_ text: String, _ at: Int) -> NSRange? {
        let t = text as NSString
        let range = t.lineRange(for: NSRange(location: at, length: 0)), from = range.location
        let line = t.substring(with: range).trimmingCharacters(in: .newlines) as NSString
        let tags = spans(line as String).filter(\.tag)
        var p = at - from, moved = true
        while moved {
            moved = false
            for x in tags {
                let to = p > x.from && p <= x.a ? x.from : p > x.b && p <= x.to ? x.b : p
                if to != p { p = to; moved = true }
                if x.a == x.b, p == x.b { return NSRange(location: from + x.from, length: x.to - x.from) }
            }
        }
        var a = p - 1, b = p, emptied = false
        if p > 0, p <= line.length { a = line.rangeOfComposedCharacterSequence(at: p - 1).location }
        for x in tags.reversed() where x.a == a && x.b == b { a = x.from; b = x.to; emptied = true }
        if p == at - from && !emptied { return nil }
        let lo = max(0, from + a)
        return NSRange(location: lo, length: from + b - lo)
    }

    // MARK: lines

    struct Item { var depth: Int, number: Int?, checked: Bool?, text: String, line: Int }
    indirect enum Block {
        case heading(Int, String), para(String), list([Item]), code(String), rule
        case quote(title: String?, [Block])
        case table([String], [[String]])
    }

    private static let item = re(#"^(\s*)(?:[-*+]|(\d+)[.)])\s+(?:\[([ xX])\]\s+)?(.*)$"#), heading = re(#"^\s{0,3}(#{1,6})\s+(.*?)\s*#*$"#)
    private static let rule = re(#"^\s*([-*_])(?:\s*\1){2,}\s*$"#), fence = re(#"^\s*(`{3,}(?!.*`)|~{3,})"#)
    private static let divider = re(#"^\s*\|?\s*:?-+:?\s*(?:\|\s*:?-+:?\s*)*\|?\s*$"#), callout = re(#"^\[!([\w-]+)\][-+]?\s*(.*)$"#)

    /// The groups of a match, nil where one didn't take part.
    private static func groups(_ r: NSRegularExpression, _ s: String) -> [String?]? {
        let n = s as NSString
        return r.firstMatch(in: s, range: NSRange(location: 0, length: n.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : n.substring(with: m.range(at: $0)) }
        }
    }

    /// Which lines are inside ``` fences.
    static func fenced(_ lines: [String]) -> Set<Int> { Set(fences(lines).flatMap { $0.from...$0.to }) }
    /// Each block of code, from its opening line to its closing one. One that's never closed runs to the end.
    static func fences(_ lines: [String]) -> [(from: Int, to: Int, closed: Bool)] {
        var out: [(from: Int, to: Int, closed: Bool)] = [], open: (mark: String, line: Int)?
        for (i, l) in lines.enumerated() {
            let m = groups(fence, l)?[1]
            if let o = open {
                if m != nil, l.trimmingCharacters(in: .whitespaces).hasPrefix(o.mark) { out.append((o.line, i, true)); open = nil }
            } else if let m { open = (m, i) }
        }
        if let o = open { out.append((o.line, lines.count - 1, false)) }
        return out
    }

    /// A note as blocks to show. List items know their line in the note, so a checkbox can be ticked while reading.
    static func blocks(_ md: String) -> [Block] {
        var t = md.replacingOccurrences(of: "\r\n", with: "\n")
        func blank(_ r: NSRegularExpression) {
            for m in r.matches(in: t, range: NSRange(location: 0, length: (t as NSString).length)).reversed() {
                let s = (t as NSString).substring(with: m.range)
                if s.contains("\n") { t = (t as NSString).replacingCharacters(in: m.range, with: String(s.filter { $0 == "\n" })) }
            }
        }
        blank(re(#"\A\uFEFF?---[ \t]*\n[\s\S]*?\n---[ \t]*(?=\n|\z)"#))
        blank(re(#"%%[\s\S]*?%%"#))
        return blocks(t.components(separatedBy: "\n").enumerated().map { ($0.element, $0.offset) })
    }

    private static func blocks(_ rows: [(t: String, line: Int)]) -> [Block] {
        var out: [Block] = [], para: String?, list: [Item] = [], indents: [Int] = [], gap = false
        func endPara() { if let p = para { out.append(.para(p)); para = nil } }
        func endList() { if !list.isEmpty { out.append(.list(list)); list = []; indents = [] } }
        func close() { endPara(); endList() }
        func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
        func cells(_ l: String) -> [String] {
            var s = trim(l).replacingOccurrences(of: #"\|"#, with: "\u{1}")
            if s.hasPrefix("|") { s.removeFirst() }
            if s.hasSuffix("|") { s.removeLast() }
            return s.components(separatedBy: "|").map { trim($0).replacingOccurrences(of: "\u{1}", with: "|") }
        }
        var i = 0
        while i < rows.count {
            let (t, line) = rows[i]
            if let f = groups(fence, t)?[1] {
                close()
                var body: [String] = []
                i += 1
                while i < rows.count, !trim(rows[i].t).hasPrefix(f) { body.append(rows[i].t); i += 1 }
                out.append(.code(body.joined(separator: "\n")))
            } else if trim(t).isEmpty {
                endPara()
                gap = true
            } else if let h = groups(heading, t) {
                close()
                out.append(.heading(h[1]!.count, h[2] ?? ""))
            } else if groups(rule, t) != nil {
                close()
                out.append(.rule)
            } else if trim(t).hasPrefix(">") {
                close()
                var inner: [(t: String, line: Int)] = []
                while i < rows.count, trim(rows[i].t).hasPrefix(">") {
                    inner.append((rows[i].t.replacingOccurrences(of: #"^\s*> ?"#, with: "", options: .regularExpression), rows[i].line))
                    i += 1
                }
                i -= 1
                if let c = groups(callout, inner[0].t) {
                    let kind = c[1]!.lowercased(), title = c[2] ?? ""
                    out.append(.quote(title: title.isEmpty ? kind.prefix(1).uppercased() + kind.dropFirst() : title, blocks(Array(inner.dropFirst()))))
                } else { out.append(.quote(title: nil, blocks(inner))) }
            } else if let m = groups(item, t) {
                endPara()
                let w = m[1]!.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                while let last = indents.last, w < last { indents.removeLast() }
                if indents.isEmpty || w > indents.last! { indents.append(w) }
                gap = false
                list.append(Item(depth: indents.count - 1, number: m[2].flatMap { Int($0) }, checked: m[3].map { $0 != " " }, text: m[4] ?? "", line: line))
            } else if t.contains("|"), i + 1 < rows.count, rows[i + 1].t.contains("|"), groups(divider, rows[i + 1].t) != nil {
                close()
                let head = cells(t)
                var body: [[String]] = []
                i += 2
                while i < rows.count, rows[i].t.contains("|") {
                    let c = cells(rows[i].t)
                    body.append(head.indices.map { $0 < c.count ? c[$0] : "" })
                    i += 1
                }
                i -= 1
                out.append(.table(head, body))
            } else if !list.isEmpty, !gap || t.hasPrefix("  ") || t.hasPrefix("\t") {
                list[list.count - 1].text += "\n" + trim(t)
            } else {
                endList()
                para = para.map { $0 + "\n" + trim(t) } ?? trim(t)
            }
            i += 1
        }
        close()
        return out
    }

    /// Ticks or unticks the checklist item on a line of the note.
    static func toggleTask(_ text: String, line: Int) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(line) else { return text }
        let l = lines[line] as NSString
        guard let m = re(#"^([\s>]*(?:[-*+]|\d+[.)])\s+\[)([ xX])\]"#).firstMatch(in: l as String, range: NSRange(location: 0, length: l.length)) else { return text }
        let box = m.range(at: 2)
        lines[line] = l.replacingCharacters(in: box, with: l.substring(with: box) == " " ? "x" : " ")
        return lines.joined(separator: "\n")
    }
}
