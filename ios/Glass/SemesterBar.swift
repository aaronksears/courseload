import SwiftUI

/// How far through the semester you are: the week, a bar from the first day to the last with days off and finals marked, and what's next.
struct SemesterBar: View {
    var term: TermInfo?
    /// Opens the semester's dates, when they're missing.
    var edit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let s = term?.status() ?? TermStatus(phase: .nodates)
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(term?.name ?? "Semester").font(.headline).foregroundStyle(Ink.ink).lineLimit(1).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if s.phase == .nodates { Button("Add Dates", action: edit) } else { Text(now(s)).foregroundStyle(Ink.ink).fontWeight(.medium).monospacedDigit().lineLimit(1) }
            }
            if let t = term, let start = t.start_date, let last = t.lastDay, s.phase != .nodates {
                bar(s).animation(still ? nil : .smooth(duration: 0.5), value: s.progress)
                    .accessibilityElement().accessibilityLabel("\(Int((s.progress * 100).rounded()))% of the way through \(t.name)")
                let n = next(t, s)
                UnderMark(at: n?.at ?? 0.5) { Text(Day.format(start, "MMMd")); Text(n?.words ?? "").lineLimit(1); Text(Day.format(last, "MMMd")) }.font(.subheadline).foregroundStyle(Ink.quiet)
            }
        }
    }

    private func bar(_ s: TermStatus) -> some View {
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Rectangle().fill(Ink.ink.opacity(0.1))
                ForEach(s.segments.indices, id: \.self) { i in mark(s.segments[i], w).foregroundStyle(Ink.ink.opacity(s.segments[i].kind == "finals" ? 0.2 : 0.32)) }
                Rectangle().fill(Ink.accent).frame(width: w * s.progress)
                // Days off that have passed show through what's filled.
                ForEach(s.segments.indices, id: \.self) { i in if s.segments[i].kind == "off", s.segments[i].to <= s.progress { mark(s.segments[i], w).foregroundStyle(Ink.onAccent.opacity(0.55)) } }
            }.clipShape(.capsule)
        }.frame(height: 10)
    }
    private func mark(_ g: (kind: String, label: String, from: Double, to: Double), _ w: CGFloat) -> some View {
        Rectangle().frame(width: max(3, w * (g.to - g.from))).offset(x: w * g.from)
    }

    private func now(_ s: TermStatus) -> String {
        switch s.phase {
        case .nodates: ""
        case .before: "Starts \(inDays(s.startsIn))"
        case .classes, .dayoff: "Week \(s.week) of \(s.weeks)"
        case .between: "Finals \(inDays(s.finalsIn ?? 0))"
        case .finals: s.endsIn == 0 ? "Last day of finals" : "Finals end \(inDays(s.endsIn))"
        case .after: "Finished"
        }
    }
    /// The next day off, or finals when there isn't one before them, and where its mark is on the bar.
    private func next(_ t: TermInfo, _ s: TermStatus) -> (words: String, at: Double)? {
        func named(_ d: DayOff) -> String { (d.label ?? "").isEmpty ? "Day off" : d.label! }
        func at(_ day: String) -> Double { let all = Double(max(1, Day.between(t.start_date!, t.lastDay!) + 1)); return (Double(Day.between(t.start_date!, day)) + 0.5) / all }
        switch s.phase {
        case .dayoff: return s.todayOff.map { ("\(named($0)) today", at(Day.today)) }
        case .before, .classes:
            if let n = s.nextOff?.day { return ("\(named(n)), \(Day.format(n.start, "MMMd"))", at(n.start)) }
            return t.finals_start.map { ("Finals, \(Day.format($0, "MMMd"))", at($0)) }
        default: return nil
        }
    }
}

/// The first and last day at the ends, and one label under its mark, as near as the ends allow.
private struct UnderMark: Layout {
    var at: Double, gap: CGFloat = 14
    func sizeThatFits(proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: p.replacingUnspecifiedDimensions().width, height: s.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews s: Subviews, cache: inout ()) {
        let a = s[0].sizeThatFits(.unspecified).width, z = s[2].sizeThatFits(.unspecified).width, room = max(0, b.width - a - z - gap * 2), w = min(room, s[1].sizeThatFits(.unspecified).width)
        let x = min(max(b.width * at - w / 2, a + gap), b.width - z - gap - w)
        s[0].place(at: b.origin, proposal: .unspecified)
        s[1].place(at: CGPoint(x: b.minX + x, y: b.minY), proposal: .init(width: w, height: nil))
        s[2].place(at: CGPoint(x: b.maxX - z, y: b.minY), proposal: .unspecified)
    }
}
