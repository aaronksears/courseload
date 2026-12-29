import Foundation

// Topics and the concept map's layout. The screens are in App/Native/Topics.swift.

struct TopicMoment: Decodable, Hashable {
    var t: Double
    var note: String?
}

struct ClassTopicsData: Decodable {
    struct Lecture: Decodable, Identifiable {
        var recording_id: String
        var title: String?
        var date: String
        var emphasis: Int?
        var exam: Bool?
        var why: String?
        var moments: [TopicMoment]
        var id: String { recording_id }
    }
    struct Topic: Decodable, Identifiable {
        let id: String
        var name: String
        var description: String?
        var score: Double
        var lectures: [Lecture]
        var minutes: Double
        var exam: Bool
        var level: Int
        var first: String
    }
    struct Link: Decodable {
        var a: String
        var b: String
        var count: Int
        var how: String?
    }
    struct LectureNode: Decodable, Identifiable {
        let id: String
        var title: String?
        var date: String
        var topic_ids: [String]
    }
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
        var count: Int?
    }
    var topics: [Topic]
    var links: [Link]
    var lectures: [LectureNode]
    var transcribed: Int
    var untagged: Int
    var queued: Int
    var estimate_new: Estimate?
    var estimate_all: Estimate?
    var error: String?
}

enum TopicWords {
    static let emphasis = [1: "Mentioned in passing", 2: "Covered briefly", 3: "Taught properly", 4: "Stressed", 5: "Stressed hard"]
    static func emphasisLabel(_ level: Int?) -> String { emphasis[max(1, min(5, level ?? 1))] ?? "" }

    /// The meter's words for a topic's level (0–100, the most stressed is 100).
    static func levelLabel(_ level: Int) -> String {
        level >= 75 ? "Study first" : level >= 45 ? "Important" : level >= 20 ? "Good to know" : "Minor"
    }

    /// "2026-12-04" → "Dec 4" (formatShortDate).
    static func shortDate(_ iso: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(iso.prefix(10))) else { return iso }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }

    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

/// The concept map's nodes and edges, and a force-directed layout like
/// Obsidian's graph view (buildGraph and layoutGraph in lib/topics.js).
struct TopicGraph {
    enum Kind { case topic, lecture }
    struct Node {
        var id: String
        var kind: Kind
        var label: String
        var level: Int = 0
        var exam = false
        var r: CGFloat
        var recordingId: String?
        var x: CGFloat = 0
        var y: CGFloat = 0
    }
    struct Edge {
        var source: String
        var target: String
        var lecture: Bool
        var weight: Int
    }
    var nodes: [Node]
    var edges: [Edge]

    static func build(_ o: ClassTopicsData, withLectures: Bool) -> TopicGraph {
        var nodes = o.topics.map { t in
            Node(id: t.id, kind: .topic, label: t.name, level: t.level, exam: t.exam, r: 5 + sqrt(CGFloat(max(t.level, 4))) * 1.35)
        }
        let ids = Set(nodes.map(\.id))
        var edges = o.links.filter { ids.contains($0.a) && ids.contains($0.b) }
            .map { Edge(source: $0.a, target: $0.b, lecture: false, weight: $0.count) }
        if withLectures {
            for lec in o.lectures {
                let tids = lec.topic_ids.filter { ids.contains($0) }
                guard !tids.isEmpty else { continue }
                nodes.append(Node(id: "lec:\(lec.id)", kind: .lecture, label: lec.title ?? "Lecture", r: 3.5, recordingId: lec.id))
                for t in tids { edges.append(Edge(source: "lec:\(lec.id)", target: t, lecture: true, weight: 1)) }
            }
        }
        return TopicGraph(nodes: nodes, edges: edges)
    }

    /// Linked nodes pull together, every pair pushes apart, and a weak pull keeps
    /// loose topics near the middle. Seeded, so a class's map is the same each time.
    static func layout(_ g: TopicGraph, seed: String, steps: Int = 320) -> TopicGraph {
        var h: UInt32 = 2166136261
        for b in seed.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        func rand() -> CGFloat {
            h = h &+ 0x6d2b79f5
            var t = h
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return CGFloat(t ^ (t >> 14)) / 4294967296
        }
        var nodes = g.nodes
        let n = nodes.count
        var vx = [CGFloat](repeating: 0, count: n), vy = vx
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(max(1, n)) * .pi * 2
            let d = 60 + rand() * 160
            nodes[i].x = cos(a) * d
            nodes[i].y = sin(a) * d
        }
        let index = Dictionary(nodes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let edges = g.edges.compactMap { e -> (Int, Int, Edge)? in
            guard let a = index[e.source], let b = index[e.target] else { return nil }
            return (a, b, e)
        }
        let aspect: CGFloat = 800.0 / 560.0
        for step in 0..<steps {
            let cool = 1 - CGFloat(step) / CGFloat(steps)
            for i in 0..<n {
                for j in (i + 1)..<max(i + 1, n) {
                    var dx = nodes[i].x - nodes[j].x, dy = nodes[i].y - nodes[j].y
                    var d2 = dx * dx + dy * dy
                    if d2 < 0.01 { dx = rand() - 0.5; dy = rand() - 0.5; d2 = dx * dx + dy * dy }
                    let strength = (nodes[i].kind == .lecture || nodes[j].kind == .lecture ? 900 : 2600) / d2
                    let d = sqrt(d2)
                    vx[i] += dx / d * strength; vy[i] += dy / d * strength
                    vx[j] -= dx / d * strength; vy[j] -= dy / d * strength
                }
            }
            for (a, b, e) in edges {
                let dx = nodes[b].x - nodes[a].x, dy = nodes[b].y - nodes[a].y
                let d = max(sqrt(dx * dx + dy * dy), 1)
                let f = (d - (e.lecture ? 55 : 85)) * 0.04 * CGFloat(min(3, e.weight))
                vx[a] += dx / d * f; vy[a] += dy / d * f
                vx[b] -= dx / d * f; vy[b] -= dy / d * f
            }
            for i in 0..<n {
                vx[i] -= nodes[i].x * 0.012
                vy[i] -= nodes[i].y * 0.012 * aspect
                let mx = 30 * cool + 1
                nodes[i].x += max(-mx, min(mx, vx[i] * 0.5))
                nodes[i].y += max(-mx, min(mx, vy[i] * 0.5))
                vx[i] *= 0.55; vy[i] *= 0.55
            }
        }
        return TopicGraph(nodes: nodes, edges: g.edges)
    }

    /// A node and everything one link away.
    func neighborhood(_ id: String) -> Set<String> {
        var out: Set<String> = [id]
        for e in edges {
            if e.source == id { out.insert(e.target) }
            if e.target == id { out.insert(e.source) }
        }
        return out
    }
}

/// The lecture moments that go with an assignment.
struct LectureLinksData: Decodable {
    struct Lecture: Decodable, Identifiable {
        var recording_id: String
        var title: String?
        var date: String
        var emphasis: Int?
        var exam: Bool?
        var moments: [TopicMoment]
        var id: String { recording_id }
    }
    struct Topic: Decodable, Identifiable {
        let id: String
        var name: String
        var description: String?
        var source: String
        var lectures: [Lecture]
    }
    struct Recent: Decodable, Identifiable {
        var recording_id: String
        var title: String?
        var date: String
        var topics: [String]
        var id: String { recording_id }
    }
    struct Named: Decodable, Identifiable {
        let id: String
        var name: String
    }
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
    }
    var topics: [Topic]
    var recent: [Recent]
    var all_topics: [Named]
    var estimate: Estimate?
    var matched: Int?
}

// MARK: what Claude makes of a lecture

struct ClaudeSettings: Decodable {
    struct Model: Decodable, Identifiable {
        let id: String
        var name: String
        var blurb: String?
        var input: Double
        var output: Double
        var long_input: Double?
        var long_output: Double?
    }
    struct Mode: Decodable, Identifiable {
        let id: String
        var name: String
        var blurb: String?
    }
    var has_key: Bool
    var default_instructions: String?
    var model: String
    var mode: String
    var auto_topics: Bool?
    var models: [Model]
    var modes: [Mode]
    var guide_estimate: GuideEstimate?  // servers from Dec 2026 on

    struct GuideEstimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
        var chars_per_token: Double
    }

    /// Dollars for this many tokens (summaryCost in lib/usage.js). Batch is half price.
    /// The tokens are totals; count is how many requests they are split over.
    static func cost(_ m: Model?, mode: String, tokensIn: Int, tokensOut: Int, count: Int = 1) -> Double? {
        guard let m else { return nil }
        let long = tokensIn / max(1, count) > 100_000 && m.long_input != nil
        let rin = long ? m.long_input! : m.input
        let rout = long ? (m.long_output ?? m.output) : m.output
        return (Double(tokensIn) / 1e6 * rin + Double(tokensOut) / 1e6 * rout) * (mode == "standard" ? 1 : 0.5)
    }

    /// "$1.20", "35¢", "0.42¢" (formatEstimate).
    static func money(_ usd: Double?) -> String {
        guard let v = usd else { return "" }
        if v == 0 { return "$0" }
        if v < 0.01 { return String(format: "%.2f¢", v * 100).replacingOccurrences(of: "0¢", with: "¢") }
        if v < 1 { return "\(Int((v * 100).rounded()))¢" }
        return String(format: "$%.2f", v)
    }
}

struct SummaryEstimate: Decodable {
    struct Topics: Decodable {
        var input_tokens: Int
        var output_tokens: Int
        var status: String
        var auto: Bool?
    }
    struct Source: Decodable {
        var from: String?
        var class_name: String?
    }
    var input_tokens: Int
    var output_tokens: Int
    var words: Int?
    var model: String
    var mode: String
    var topics: Topics?
    var instructions: String?
    var instructions_source: Source?
}

struct SummaryJob: Decodable {
    var status: String?
    var mode: String?
    var error: String?
}

/// Turns "[12:34]" and "[1:02:03]" into links the summary can play from.
func seekLinks(_ md: String) -> String {
    md.replacing(/\[(\d{1,2}(?::\d{2}){1,2})\](?!\()/) { m in
        let parts = m.1.split(separator: ":").compactMap { Int($0) }
        let sec = parts.reduce(0) { $0 * 60 + $1 }
        return "[\(m.1)](https://seek.courseload.invalid/\(sec))"
    }
}

/// The topics tagged in one lecture.
struct LectureTopics: Decodable {
    struct Moment: Decodable, Hashable {
        var t: Double
        var note: String?
    }
    struct Tag: Decodable, Identifiable {
        var topic_id: String
        var name: String
        var description: String?
        var emphasis: Int?
        var minutes: Double?
        var exam: Bool?
        var why: String?
        var moments: [Moment]
        var id: String { topic_id }
    }
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
    }
    var status: String
    var tags: [Tag]
    var estimate: Estimate?
    var error: String?
}
