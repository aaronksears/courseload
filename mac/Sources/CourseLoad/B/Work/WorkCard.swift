import SwiftUI

/// The circle on every assignment: an empty ring until you start, then ink of the class's color
/// that rises as you get further, and full with a check when it's done. Click it to go from
/// not started to in progress to done.
struct ProgressRing: View {
    var assignment: Assignment, color: Color
    var size: CGFloat = 17
    @Environment(Navigator.self) private var nav
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var slosh = 0.0
    @State private var pop = false

    var body: some View {
        let a = assignment, done = a.isDone, started = !done && (a.workStatus == .inProgress || a.effectiveProgress > 0)
        // Starting pours in a third at once. Without that, 0% and barely begun look the same.
        let level = done ? 1 : started ? 0.36 + 0.64 * Double(a.effectiveProgress) / 100 : 0
        let line = size > 20 ? 2.6 : 1.8, gap = done ? 0 : line + (size > 20 ? 2 : 1.3)
        Button { Changes.step(a, nav.undo) } label: {
            ZStack {
                Circle().fill(color.opacity(started ? 0.2 : 0.04))
                Pour(level: level, slosh: slosh).fill(color).clipShape(Circle()).padding(gap)
                Circle().strokeBorder(color, lineWidth: line)
                if done { Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 1).transition(.scale(scale: 0.3).combined(with: .opacity)) }
            }
            .frame(width: size, height: size).scaleEffect(pop ? 1.22 : 1).contentShape(Rectangle().inset(by: -6))
            .animation(.smooth(duration: 0.45), value: level)
        }
        .buttonStyle(.plain)
        .onChange(of: level) {
            guard !still else { return }
            slosh = 1; pop = true
            withAnimation(.easeOut(duration: 1.1)) { slosh = 0 }
            withAnimation(.spring(duration: 0.45, bounce: 0.5)) { pop = false }
        }
        .help(done ? "Done" : "\(a.workStatus.label), \(a.effectiveProgress)%. Click to change")
        .accessibilityLabel("Progress on \(a.title)").accessibilityValue(done ? "Done" : "\(a.workStatus.label), \(a.effectiveProgress) percent")
    }
}

/// Ink filled to a level. After a change its surface rocks a moment before it settles.
private struct Pour: Shape {
    var level: Double, slosh: Double
    var animatableData: AnimatablePair<Double, Double> { get { .init(level, slosh) } set { level = newValue.first; slosh = newValue.second } }
    func path(in r: CGRect) -> Path {
        guard level > 0 else { return Path() }
        let top = r.maxY - r.height * level, wave = level >= 1 ? 0 : r.height * 0.16 * slosh, shift = slosh * .pi * 3
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            for i in 0...12 { let t = Double(i) / 12; p.addLine(to: CGPoint(x: r.minX + r.width * t, y: top + wave * sin(t * .pi * 2 + shift))) }
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath()
        }
    }
}

/// How full a day is: one drop of ink per item, overlapping.
struct InkDots: View {
    struct Dot: Hashable { var id: String; var color: String?; var done: Bool }
    var dots: [Dot]
    var size: CGFloat = 20
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        // Past seven, the overlaps only turn muddy, so the count says the rest.
        let shown = dots.count > 7 ? Array(dots.prefix(6)) : dots
        HStack(spacing: 5) {
            HStack(spacing: -size * 0.4) {
                ForEach(shown, id: \.id) { d in Circle().fill(Ink.tint(d.color).opacity(d.done ? 0.3 : 0.9)).frame(width: size, height: size).blendMode(scheme == .dark ? .screen : .multiply) }
            }
            .compositingGroup()
            if dots.count > shown.count { Text("+\(dots.count - shown.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.quiet) }
        }
        .frame(height: size)
        .accessibilityElement().accessibilityLabel("\(dots.count) planned")
    }
}

/// One assignment on the week. `tight` is for narrow columns.
struct WorkCard: View {
    var a: Assignment, klass: ClassInfo?
    var tight = false
    var showDue = false

    var body: some View {
        let color = Ink.tint(klass?.color), part = a.effectiveProgress > 0 && !a.isDone
        let time = Day.time(a.due_time) ?? ""
        Group {
            if tight {
                VStack(alignment: .leading, spacing: 6) {
                    title.font(.system(size: 11, weight: .semibold))
                    HStack(spacing: 5) {
                        ProgressRing(assignment: a, color: color)
                        // "11:59 PM", or "11:59p" in a narrow column, rather than a cut-off time.
                        ViewThatFits(in: .horizontal) {
                            Text(part ? "\(a.effectiveProgress)%" : time)
                            Text(time.replacingOccurrences(of: "\\s*AM$", with: "a", options: .regularExpression).replacingOccurrences(of: "\\s*PM$", with: "p", options: .regularExpression)).fixedSize()
                        }
                        .font(.system(size: 11).monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1)
                    }
                }
                .help([klass?.name, time].compactMap { $0 }.joined(separator: ", "))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    ProgressRing(assignment: a, color: color).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4.5 }
                    VStack(alignment: .leading, spacing: 2) {
                        title.font(.body.weight(.semibold))
                        if let klass { Text(klass.name).font(.callout).foregroundStyle(Ink.quiet) }
                        if showDue { Text("Due " + Day.format(a.due_date, "MMMd")).font(.callout).foregroundStyle(a.due_date < Day.today ? Ink.late : Ink.quiet) }
                        else if !time.isEmpty { Text(time).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet) }
                        if part || a.workStatus == .inProgress { Text(part ? "\(a.effectiveProgress)% done" : "Started").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, tight ? 9 : 10).padding(.horizontal, tight ? 9 : 11).background(Ink.row, in: .rect(cornerRadius: 11))
    }
    private var title: some View { Text(tight ? Self.breakable(a.title) : a.title).accessibilityLabel(a.title).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink) }
    /// Long words may break with a hyphen in a narrow column, rather than anywhere.
    static func breakable(_ s: String) -> String {
        s.split(separator: " ", omittingEmptySubsequences: false).map { w -> String in
            guard w.count > 9, w.allSatisfy(\.isLetter) else { return String(w) }
            let word = String(w) as NSString, out = NSMutableString(string: word)
            var at = word.length
            while true {
                at = CFStringGetHyphenationLocationBeforeIndex(word, at, CFRange(location: 0, length: word.length), 0, Locale(identifier: "en_US") as CFLocale, nil)
                guard at > 1 else { break }
                out.insert("\u{00AD}", at: at)
            }
            return out as String
        }.joined(separator: " ")
    }
}
