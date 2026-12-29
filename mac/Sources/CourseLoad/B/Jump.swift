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

    private static func fold(_ s: String) -> String { words(s).joined(separator: " ") }
    private static func words(_ s: String) -> [String] {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
