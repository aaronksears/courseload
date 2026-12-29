import SwiftUI

/// The circle on every assignment: it fills with the class's ink as you make progress, and is
/// full with a check when it's done. Click it to go from not started to in progress to done.
struct ProgressRing: View {
    var assignment: Assignment, color: Color
    var size: CGFloat = 17
    @Environment(Navigator.self) private var nav

    var body: some View {
        let a = assignment, done = a.isDone
        // Started but still at 0% shows a little ink, so it doesn't look untouched.
        let level = done ? 1 : a.workStatus == .inProgress ? max(0.18, Double(a.effectiveProgress) / 100) : Double(a.effectiveProgress) / 100
        Button { Changes.step(a, nav.undo) } label: {
            ZStack {
                Circle().fill(color.opacity(0.14))
                Rectangle().fill(color).scaleEffect(y: level, anchor: .bottom).clipShape(Circle())
                Circle().strokeBorder(color, lineWidth: size > 20 ? 3 : 2.3)
                if done { Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 1) }
            }
            .frame(width: size, height: size).contentShape(Rectangle().inset(by: -6))
            .animation(.snappy(duration: 0.3), value: level)
        }
        .buttonStyle(.plain)
        .help(done ? "Done" : "\(a.workStatus.label), \(a.effectiveProgress)%. Click to change")
        .accessibilityLabel("Progress on \(a.title)").accessibilityValue(done ? "Done" : "\(a.workStatus.label), \(a.effectiveProgress) percent")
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
                        if part { Text("\(a.effectiveProgress)% done").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8).padding(.horizontal, tight ? 5 : 8).background(Ink.row, in: .rect(cornerRadius: 11))
    }
    private var title: some View { Text(a.title).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink) }
}
