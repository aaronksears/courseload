import Foundation

// Times on the day planner's timeline.

/// Time helpers for the planner (lib/blocks.js). Times are "HH:mm" strings, like the API.
enum BlockTime {
    static func minutes(_ hhmm: String?) -> Int? {
        guard let p = hhmm?.split(separator: ":").compactMap({ Int($0) }), let h = p.first else { return nil }
        return h * 60 + (p.count > 1 ? p[1] : 0)
    }
    static func hhmm(_ mins: Int) -> String {
        let m = max(0, min(24 * 60 - 1, mins))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
    static func snap(_ mins: Int, step: Int = 15) -> Int { Int((Double(mins) / Double(step)).rounded()) * step }

    /// "9 AM", "9:30", "12 PM".
    static func clock(_ mins: Int, period: Bool = true) -> String {
        let h = (mins / 60) % 24, m = mins % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        let time = m == 0 ? "\(h12)" : "\(h12):\(String(format: "%02d", m))"
        return period ? "\(time) \(h < 12 ? "AM" : "PM")" : time
    }
    /// "9 to 10:30 AM", "11 AM to 1 PM".
    static func range(_ start: Int, _ minutes: Int) -> String {
        let end = start + minutes
        let same = start / 720 == end / 720
        return "\(clock(start, period: !same)) to \(clock(end))"
    }
    /// "1h 30m", "45m", "2h".
    static func duration(_ mins: Int) -> String {
        let h = mins / 60, m = mins % 60
        return h > 0 && m > 0 ? "\(h)h \(m)m" : h > 0 ? "\(h)h" : "\(m)m"
    }

    /// Side-by-side columns for overlapping items: (lane, lanes) for each, in order.
    static func lanes(_ items: [(start: Int, end: Int)]) -> [(lane: Int, lanes: Int)] {
        var out = Array(repeating: (lane: 0, lanes: 1), count: items.count)
        let order = items.indices.sorted { items[$0].start != items[$1].start ? items[$0].start < items[$1].start : items[$0].end > items[$1].end }
        var cluster: [Int] = [], clusterEnd = -1
        func flush() {
            var ends: [Int] = []
            for i in cluster {
                var lane = ends.firstIndex { $0 <= items[i].start } ?? -1
                if lane == -1 { lane = ends.count; ends.append(0) }
                ends[lane] = items[i].end
                out[i].lane = lane
            }
            for i in cluster { out[i].lanes = ends.count }
            cluster = []
        }
        for i in order {
            if items[i].start >= clusterEnd && !cluster.isEmpty { flush() }
            cluster.append(i)
            clusterEnd = max(clusterEnd, items[i].end)
        }
        if !cluster.isEmpty { flush() }
        return out
    }

    /// Class codes used by meeting_days ("M,W,F"), Sunday first.
    static let dayCodes = ["Su", "M", "Tu", "W", "Th", "F", "Sa"]
}
