import Foundation

/// A study guide cut at its main headings, for the list beside it.
enum GuideText {
    struct Part: Identifiable, Equatable { var id: Int, title: String, body: String }

    static func parts(_ md: String) -> [Part] {
        var out: [(String, [String])] = [("", [])], code = false
        for line in md.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.toggle() }
            if !code, let m = line.firstMatch(of: /^#{1,2}\s+(.+?)\s*#*\s*$/) { out.append((plain(String(m.1)), [])) } else { out[out.count - 1].1.append(line) }
        }
        // The guide's own name at the top isn't a part of it.
        return out.map { ($0.0, $0.1.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)) }.filter { !$0.1.isEmpty }.enumerated().map { Part(id: $0.offset, title: $0.element.0, body: $0.element.1) }
    }
    /// A heading's words without its marks.
    static func plain(_ s: String) -> String { NoteText.runs(s).map(\.0).joined() }

    /// Which lectures or notes a test covers: from its start up to, but not on, its day.
    static func covers(_ date: String, _ start: String?, _ end: String?) -> Bool { (start == nil || date >= start!) && (end == nil || date < end!) }

    /// Picking a lecture brings its files along, and leaving it out takes them away again.
    static func files(_ picked: [String], lecture date: String, on: Bool, all: [(id: String, date: String?, usable: Bool)]) -> [String] {
        let mine = all.filter { $0.date == date && $0.usable }.map(\.id)
        return on ? picked + mine.filter { !picked.contains($0) } : picked.filter { !mine.contains($0) }
    }
}
