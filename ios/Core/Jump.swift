import Foundation

/// Command-K's matching. Words can be shortened and come in any order: "org notes" finds
/// "Organic Chemistry notes", and "la" finds "Linear Algebra".
enum Jump {
    static func score(_ query: String, _ title: String, _ detail: String = "") -> Int? {
        let q = words(query), t = words(title), d = words(detail)
        if q.isEmpty { return 0 }
        let whole = fold(title), asked = q.joined(separator: " ")
        if whole == asked { return 1000 }
        if whole.hasPrefix(asked) { return 900 }
        var total = 0
        for w in q {
            if t.contains(w) { total += 100 } else if t.contains(where: { $0.hasPrefix(w) }) { total += 80 }
            else if w.count >= 3, t.contains(where: { $0.contains(w) }) { total += 40 }
            else if d.contains(where: { $0.hasPrefix(w) }) { total += 20 }
            else if q.count == 1, w.count >= 2, String(t.compactMap(\.first)).hasPrefix(w) { total += 60 }
            else { return nil }
        }
        return total / q.count
    }

    /// The best matches first; equal ones stay in the order they came.
    static func rank<T>(_ query: String, _ items: [T], limit: Int = 12, text: (T) -> (String, String)) -> [T] {
        var hits: [(place: Int, score: Int, item: T)] = []
        for (i, x) in items.enumerated() {
            let (title, detail) = text(x)
            if let n = score(query, title, detail) { hits.append((i, n, x)) }
        }
        hits.sort { a, b in a.score != b.score ? a.score > b.score : a.place < b.place }
        return hits.prefix(limit).map(\.item)
    }

    /// The part of a text around what was looked for, with [brackets] on the words found. Nil if it isn't in there.
    static func excerpt(_ query: String, _ text: String) -> String? {
        func line(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        let clean = text.replacingOccurrences(of: "</?[A-Za-z][^>]*>|\\*\\*|==|(?m)^#{1,6} ", with: "", options: .regularExpression)
        let t = line(clean).replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")"), q = line(query)
        func all(_ w: String) -> [Range<String.Index>] {
            var out: [Range<String.Index>] = [], from = t.startIndex
            while !w.isEmpty, let r = t.range(of: w, options: [.caseInsensitive, .diacriticInsensitive], range: from..<t.endIndex) { out.append(r); from = r.upperBound }
            return out
        }
        var hits = all(q)
        if hits.isEmpty { hits = q.split(separator: " ").flatMap { all(String($0)) }.sorted { $0.lowerBound < $1.lowerBound } }
        guard let first = hits.first else { return nil }
        // Starts a few words before the first one, so it's on screen however narrow the row is.
        var at = t.index(first.lowerBound, offsetBy: -24, limitedBy: t.startIndex) ?? t.startIndex
        if at > t.startIndex, let gap = t[at..<first.lowerBound].firstIndex(of: " ") { at = t.index(after: gap) }
        let end = t.index(at, offsetBy: 160, limitedBy: t.endIndex) ?? t.endIndex
        var out = at > t.startIndex ? "…" : ""
        for r in hits where r.lowerBound >= at && r.upperBound <= end { out += t[at..<r.lowerBound] + "[" + t[r] + "]"; at = r.upperBound }
        return out + t[at..<max(at, end)]
    }

    private static func fold(_ s: String) -> String { words(s).joined(separator: " ") }
    private static func words(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
