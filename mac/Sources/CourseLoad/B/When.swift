import SwiftUI

/// A date in a form: a glass pill that opens a small calendar.
struct DatePill: View {
    /// "2026-12-29", or empty when there's none yet.
    var date: String, name = "Date", none = "Pick a date", pick: (String) -> Void
    @State private var open = false
    var body: some View {
        PillButton(text: date.isEmpty ? none : Self.words(date), short: Self.words(date).components(separatedBy: ", ").last ?? "", quiet: date.isEmpty, symbol: "calendar") { open = true }
            .popover(isPresented: $open, arrowEdge: .bottom) { MonthGrid(chosen: date) { open = false; pick($0) } }
            .accessibilityLabel(name).accessibilityValue(date.isEmpty ? "None" : Self.words(date))
    }
    static func words(_ s: String) -> String {
        guard let d = Day.date(s) else { return s }
        let c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: d)).day ?? 99
        let near = [-1: "Yesterday", 0: "Today", 1: "Tomorrow"][days] ?? d.formatted(.dateTime.weekday(.abbreviated))
        let year = c.component(.year, from: d) == c.component(.year, from: Date()) || abs(days) < 120
        return near + ", " + (year ? d.formatted(.dateTime.month(.abbreviated).day()) : d.formatted(.dateTime.month(.abbreviated).day().year()))
    }
}

/// A time in a form: type one, or pick from the list.
struct TimePill: View {
    /// "23:59", or empty for none.
    var time: String, name = "Time", none: String?, pick: (String) -> Void
    @State private var open = false
    var body: some View {
        PillButton(text: Day.time(time) ?? none ?? "Pick a time", quiet: time.isEmpty, symbol: "clock") { open = true }
            .popover(isPresented: $open, arrowEdge: .bottom) { TimeList(time: time, none: none) { open = false; pick($0) } }
            .accessibilityLabel(name).accessibilityValue(Day.time(time) ?? none ?? "None")
    }
    /// "3:30 pm", "11:59" or "15:30" as "15:30", read the same way as in a new assignment's line.
    static func read(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased(); guard !t.isEmpty else { return nil }
        for x in ["x at \(t)", "x \(t)"] { let r = QuickAddParser.parse(x, classes: []); if r.found.contains(.time), r.title.lowercased() == "x" { return r.dueTime } }
        return nil
    }
}

private struct PillButton: View {
    var text: String, short = "", quiet: Bool, symbol: String, act: () -> Void
    var body: some View {
        Button(action: act) {
            HStack(spacing: 7) {
                // The day's name goes first when there isn't room for both.
                ViewThatFits(in: .horizontal) { Text(text); Text(quiet || short.isEmpty ? text : short) }.font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(quiet ? Ink.quiet : Ink.ink).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.quiet)
            }
            .padding(.horizontal, 14).frame(height: 32).contentShape(.capsule)
        }
        .buttonStyle(.plain).modifier(Lift(.capsule))
    }
}

/// One month. Arrow keys move, Return picks.
struct MonthGrid: View {
    var chosen: String, pick: (String) -> Void
    @State private var at: Date
    @State private var over: Date?
    @FocusState private var focused: Bool
    private let c = Calendar.current
    init(chosen: String, pick: @escaping (String) -> Void) { self.chosen = chosen; self.pick = pick; _at = State(initialValue: Calendar.current.startOfDay(for: Day.date(chosen) ?? Date())) }

    var body: some View {
        let month = c.dateInterval(of: .month, for: at)!.start, lead = (c.component(.weekday, from: month) - c.firstWeekday + 7) % 7
        let first = c.date(byAdding: .day, value: -lead, to: month)!, names = c.veryShortWeekdaySymbols
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.ink).padding(.leading, 9)
                Spacer()
                Button("Earlier month", systemImage: "chevron.left") { move(.month, -1) }
                Button("Later month", systemImage: "chevron.right") { move(.month, 1) }
            }
            .labelStyle(.iconOnly).buttonStyle(InPill()).focusable(false)
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow { ForEach(0..<7, id: \.self) { Text(names[($0 + c.firstWeekday - 1) % 7]).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet).frame(width: 32, height: 20) } }.accessibilityHidden(true)
                // Always six weeks, so the calendar never changes height.
                ForEach(0..<6, id: \.self) { w in GridRow { ForEach(0..<7, id: \.self) { d in day(c.date(byAdding: .day, value: w * 7 + d, to: first)!, month) } } }
            }
            HStack { Button("Today") { pick(Day.today) }; Button("Tomorrow") { pick(Day.string(c.date(byAdding: .day, value: 1, to: Date())!)) } }.buttonStyle(ClearGlass()).focusable(false).padding(.top, 2)
        }
        .padding(14).fixedSize().background { Ink.under.padding(-40) }
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
        .onKeyPress(.leftArrow) { move(.day, -1) }.onKeyPress(.rightArrow) { move(.day, 1) }.onKeyPress(.upArrow) { move(.day, -7) }.onKeyPress(.downArrow) { move(.day, 7) }
        .onKeyPress(.return) { pick(Day.string(at)); return .handled }
    }
    @discardableResult private func move(_ u: Calendar.Component, _ n: Int) -> KeyPress.Result { at = c.date(byAdding: u, value: n, to: at) ?? at; return .handled }
    private func day(_ d: Date, _ month: Date) -> some View {
        let s = Day.string(d), on = s == chosen, inside = c.isDate(d, equalTo: month, toGranularity: .month), key = c.isDate(d, inSameDayAs: at)
        return Button { pick(s) } label: {
            Text("\(c.component(.day, from: d))").font(.system(size: 13, weight: on || s == Day.today ? .bold : .regular)).monospacedDigit()
                .foregroundStyle(on ? Ink.onAccent : s == Day.today ? Ink.accent : inside ? Ink.ink : Ink.quiet.opacity(0.75)).frame(width: 32, height: 30)
                .background(on ? Ink.accent : over == d ? Ink.ink.opacity(0.12) : .clear, in: .capsule)
                .overlay { if key, !on { Capsule().strokeBorder(Ink.accent.opacity(0.6), lineWidth: 1.5) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false).pointer { if $0 != nil { if over != d { over = d } } else if over == d { over = nil } }
        .accessibilityLabel(d.formatted(date: .complete, time: .omitted)).accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct TimeList: View {
    var time: String, none: String?, pick: (String) -> Void
    @State private var typed = ""
    @State private var wrong = false
    @State private var over: String?
    private static let all = (0..<48).map { String(format: "%02d:%02d", $0 / 2, $0 % 2 * 30) } + ["23:59"]
    var body: some View {
        VStack(spacing: 8) {
            FormField(hint: "Type a time", text: $typed, submit: { if let t = TimePill.read(typed) { pick(t) } else { wrong = true } }, starts: true).onChange(of: typed) { wrong = false }
            if wrong { Text("Try 3:30 pm").font(.callout).foregroundStyle(Ink.late) }
            if let none { row("", none) }
            ScrollViewReader { r in
                ScrollView {
                    LazyVStack(spacing: 2) { ForEach(Self.all, id: \.self) { row($0, Day.time($0) ?? $0).id($0) } }
                }
                .frame(height: 214).modifier(EdgeFade(depth: 20))
                .onAppear { r.scrollTo(Self.all.last { $0 <= (time.isEmpty ? "12:00" : time) }, anchor: .center) }
            }
        }
        .padding(10).frame(width: 164).background { Ink.under.padding(-40) }
    }
    private func row(_ t: String, _ name: String) -> some View {
        Button { pick(t) } label: {
            HStack { Text(name).monospacedDigit().foregroundStyle(Ink.ink); Spacer(); if t == time { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) } }
                .font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 30)
                .background(over == t ? Ink.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 10)).contentShape(.rect)
        }
        .buttonStyle(.plain).focusable(false).onHover { if $0 { over = t } else if over == t { over = nil } }
    }
}

/// A length of time with a button either side.
struct LengthPill: View {
    var text: String, less: () -> Void, more: () -> Void, unit = "15 minutes"
    var body: some View {
        HStack(spacing: 0) {
            Button("Shorter", systemImage: "minus", action: less).help("\(unit) less")
            Text(text).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Ink.ink).frame(maxWidth: .infinity)
            Button("Longer", systemImage: "plus", action: more).help("\(unit) more")
        }
        .labelStyle(.iconOnly).buttonStyle(InPill()).frame(height: 32).padding(.horizontal, 3).glassEffect(.regular, in: .capsule)
    }
}
