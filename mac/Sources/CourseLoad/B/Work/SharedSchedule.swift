import SwiftUI

/// Me, someone in the family, or everyone. Hidden until someone shares something.
struct WhoPicker: View {
    @ObservedObject private var schedules = Schedules.shared
    var body: some View {
        let others = schedules.others
        if !others.isEmpty {
            let items = [(id: "me", title: "Me")] + others.map { (id: $0.id, title: ScheduleMath.first($0.name)) } + [(id: "all", title: others.count > 1 ? "Everyone" : "Both")]
            Segments(items: items, choice: schedules.who, name: "Whose schedule") { schedules.chosen = $0 }.frame(width: min(460, CGFloat(items.count) * 86))
        }
    }
}

/// Loads the schedules on screen, and says so if it can't.
private struct SharedLoader<C: View>: View {
    var view: String, from: String, to: String
    @ViewBuilder var content: ([PersonSchedule]) -> C
    @Environment(\.appearsActive) private var active
    @ObservedObject private var schedules = Schedules.shared
    @State private var data: [PersonSchedule]?
    @State private var shown = ""
    @State private var failed = false
    var body: some View {
        let ids = schedules.ids, key = ids.joined(separator: ",") + "|\(view)|\(from)|\(to)"
        Group {
            if let data, shown == key { content(data) }
            else if failed { Text("Couldn't load this schedule. Check your connection, then try again.").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        // Again when you come back to the window: theirs may have changed.
        .task(id: "\(key)|\(active)|\(schedules.version)") {
            do {
                var out: [PersonSchedule] = []
                for id in ids { out.append(try await Schedules.fetch(id, view: view, from: from, to: to)) }
                if !Task.isCancelled { data = out; shown = key; failed = false }
            } catch { if !Task.isCancelled { failed = shown != key } }
        }
    }
}

extension ScheduleMath {
    /// The line under the page's title when it isn't your own.
    @MainActor static func whose(_ s: Schedules, _ what: String) -> String {
        if s.who == "all" { return s.others.count > 1 ? "Everyone's \(what), side by side." : "Your \(what) beside \(first(s.others.first?.name ?? ""))'s." }
        return "\(first(s.others.first { $0.id == s.who }?.name ?? ""))'s \(what). Only they can change it."
    }
}

private enum Shared {
    static func limit(_ s: PersonSchedule, _ what: String) -> String { s.shares.classes ? "\(s.first) shares only class times for this view." : "\(s.first) doesn't share their \(what)." }
    static func name(_ i: Int, _ d: [PersonSchedule]) -> String { d.count > 1 && i == 0 ? "You" : d[i].first }
    static func span(_ a: String, _ b: String) -> String { if let s = BlockTime.minutes(a), let e = BlockTime.minutes(b) { BlockTime.range(s, e - s) } else { "" } }
}

private struct SmallLine: View {
    var title: String, line: String, color: String, place = ""
    /// Work gets the empty ring it has on your own week; classes and events get a dot.
    var work = false
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Group { if work { Circle().strokeBorder(Ink.tint(color), lineWidth: 1.8) } else { Circle().fill(Ink.tint(color)).padding(1) } }.frame(width: 11, height: 11).padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.ink).lineLimit(2)
                if !line.isEmpty { Text(line).font(.system(size: 11).monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(2) }
            }
        }
        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 10))
        .help(place.isEmpty ? title : "\(title), \(place)").accessibilityElement(children: .combine)
    }
    init(_ w: DaySchedule.Work) {
        title = w.title; color = w.color; work = true
        line = w.due ? ((w.due_time ?? "").isEmpty ? "Due any time" : "Due \(Day.time(w.due_time) ?? "")") + ", \(w.klass)" : "\(w.klass), due \(Day.format(w.due_date, "MMMd"))"
    }
    init(_ e: CalEvent) { title = e.title; line = e.time; color = e.color; place = e.place }
    init(_ m: DaySchedule.Meeting) { title = m.title; line = Shared.span(m.start, m.end); color = m.color; place = m.place }
}

/// Somebody's week, or several people's in the same columns. Nothing here can be changed.
struct SharedWeek: View {
    var days: [String]
    var body: some View {
        SharedLoader(view: "week", from: days.first!, to: days.last!) { data in
            VStack(alignment: .leading, spacing: 10) {
                ForEach(data.filter { !$0.shares.week }, id: \.person.id) { Text(Shared.limit($0, "week")).foregroundStyle(Ink.quiet) }
                HStack(alignment: .top, spacing: 8) { ForEach(Array(days.enumerated()), id: \.element) { i, d in column(d, i, data) } }
            }
        }
    }
    private func column(_ iso: String, _ d: Int, _ data: [PersonSchedule]) -> some View {
        let today = iso == Day.today, many = data.count > 1, all = data.compactMap { $0.days.indices.contains(d) ? $0.days[d] : nil }
        let (both, each) = ScheduleMath.splitEvents(all)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(today ? "Today" : Day.format(iso, "EEE")).font(.callout.weight(.semibold)).foregroundStyle(today ? Ink.accent : Ink.quiet)
                Text(Day.format(iso, "d")).font(.system(size: 26, weight: .bold)).foregroundStyle(Ink.ink)
                InkDots(dots: all.enumerated().flatMap { i, x in x.work.enumerated().map { .init(id: "\(i) \($0.offset)", color: $0.element.color, done: false) } }).padding(.top, 3)
            }.padding(.horizontal, 8).padding(.bottom, 10).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !both.isEmpty { head(data.count > 2 ? "Everyone" : "Both"); ForEach(both) { SmallLine($0) } }
                    ForEach(Array(each.enumerated()), id: \.offset) { i, day in
                        if many { head(Shared.name(i, data)).padding(.top, i > 0 || !both.isEmpty ? 8 : 0) }
                        if day.meetings.isEmpty, day.events.isEmpty, day.work.isEmpty { Text("Nothing on").font(.callout).foregroundStyle(Ink.quiet).padding(.leading, 8) }
                        ForEach(Array(day.meetings.enumerated()), id: \.offset) { SmallLine($0.element) }
                        ForEach(day.events) { SmallLine($0) }
                        ForEach(Array(day.work.enumerated()), id: \.offset) { SmallLine($0.element) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.never).modifier(EdgeFade())
        }
        .padding(8).padding(.top, 6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(today ? Ink.accent : Ink.line, lineWidth: today ? 2 : 1) }
    }
    private func head(_ t: String) -> some View { Text(t).font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 8).accessibilityAddTraits(.isHeader) }
}

/// Somebody's day, or several people's side by side, with the times everyone is free.
struct SharedDay: View {
    var day: String, now: Int?
    var body: some View {
        SharedLoader(view: "day", from: day, to: day) { data in
            let days = data.compactMap(\.days.first), many = data.count > 1, limited = data.filter { !$0.shares.day }
            // Only when everyone shares their whole day: plans they don't share would look like free time.
            let free = many && limited.isEmpty ? ScheduleMath.free(days).filter { now == nil || $0.end > now! } : []
            HStack(alignment: .top, spacing: 14) {
                timeline(data, days, free)
                ScrollView {
                    VStack(spacing: 14) {
                        if !limited.isEmpty { Panel(title: "Not shared") { ForEach(limited, id: \.person.id) { Text(Shared.limit($0, "day")).foregroundStyle(Ink.quiet).padding(.leading, 4) }; if many { Text("So times you're both free can't be shown.").foregroundStyle(Ink.quiet).padding(.leading, 4) } } }
                        if many, limited.isEmpty {
                            Panel(title: data.count > 2 ? "Everyone's free" : "Both free") {
                                if free.isEmpty { Text("No shared time of 30 minutes or more\(now == nil ? "" : " left") between 8 AM and 10 PM.").foregroundStyle(Ink.quiet).padding(.leading, 4) }
                                ForEach(free, id: \.self) { f in
                                    HStack { Text(BlockTime.range(f.start, f.end - f.start)).fontWeight(.medium).monospacedDigit().foregroundStyle(Ink.ink); Spacer(); Text(BlockTime.duration(f.end - f.start)).font(.callout).foregroundStyle(Ink.quiet) }
                                        .padding(.horizontal, 12).frame(height: 36).background(Ink.row, in: .rect(cornerRadius: 11))
                                }
                            }
                        }
                        ForEach(Array(zip(data, days).enumerated()), id: \.offset) { i, x in
                            if x.0.shares.day { Panel(title: many && i == 0 ? "Your work" : "\(x.0.first)'s work") { if x.1.work.isEmpty { Text("Nothing left to do for this day.").foregroundStyle(Ink.quiet).padding(.leading, 4) }; ForEach(Array(x.1.work.enumerated()), id: \.offset) { SmallLine($0.element) } } }
                        }
                    }
                }.scrollIndicators(.never).modifier(EdgeFade()).frame(width: 310)
            }
        }
    }
    private func timeline(_ data: [PersonSchedule], _ days: [DaySchedule], _ free: [ScheduleMath.Gap]) -> some View {
        let (both, columns) = ScheduleMath.split(days), items = both + columns.flatMap { $0 }, k = DayPage.perMinute, many = data.count > 1
        let from = min(7 * 60, (items.map(\.start).min() ?? 9999) / 60 * 60), to = min(24 * 60, max(23 * 60, ((items.map(\.end).max() ?? 0) + 59) / 60 * 60))
        let allDay = ScheduleMath.splitEvents(days.map { var d = $0; d.events.removeAll { !$0.all_day }; return d })
        return VStack(alignment: .leading, spacing: 8) {
            if many || !allDay.together.isEmpty || allDay.days.contains(where: { !$0.events.isEmpty }) {
                VStack(spacing: 6) {
                    ForEach(allDay.together) { SmallLine($0) }
                    HStack(alignment: .top, spacing: 6) {
                        ForEach(Array(allDay.days.enumerated()), id: \.offset) { i, d in
                            VStack(spacing: 6) { if many { Text(Shared.name(i, data)).font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.ink).accessibilityAddTraits(.isHeader) }; ForEach(d.events) { SmallLine($0) } }.frame(maxWidth: .infinity)
                        }
                    }
                }.padding(.leading, 70).padding([.top, .horizontal], 14)
            }
            ScrollView {
                ZStack(alignment: .topLeading) {
                    ForEach(Array(stride(from: from, through: to, by: 60)), id: \.self) { m in
                        HStack(spacing: 10) { Text(BlockTime.clock(m)).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).frame(width: 56, alignment: .trailing); Rectangle().fill(Ink.line).frame(height: 1) }.frame(height: 18).offset(y: CGFloat(m - from) * k)
                    }.accessibilityHidden(true)
                    GeometryReader { g in
                        let w = g.size.width / CGFloat(max(1, columns.count))
                        ForEach(free, id: \.self) { f in RoundedRectangle(cornerRadius: 10).fill(Ink.accent.opacity(0.08)).strokeBorder(Ink.accent.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .overlay(alignment: .topTrailing) { Text(data.count > 2 ? "Everyone's free" : "Both free").font(.callout.weight(.semibold)).foregroundStyle(Ink.accent).padding(.horizontal, 10).padding(.vertical, 6) }
                            .frame(height: CGFloat(f.end - f.start) * k - 2).offset(y: CGFloat(f.start - from) * k).accessibilityHidden(true) }
                        ForEach(Array(columns.enumerated()), id: \.offset) { c, list in
                            let lanes = BlockTime.lanes(list.map { ($0.start, $0.end) })
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, x in
                                let one = (w - 6) / CGFloat(lanes[i].lanes)
                                block(x).frame(width: max(0, one - 3)).offset(x: w * CGFloat(c) + 3 + one * CGFloat(lanes[i].lane), y: CGFloat(x.start - from) * k)
                            }
                        }
                        ForEach(both) { x in block(x).frame(width: max(0, g.size.width - 6)).offset(x: 3, y: CGFloat(x.start - from) * k) }
                    }.frame(height: CGFloat(to - from) * k).padding(.leading, 70).offset(y: 9)
                    if let now, now >= from, now <= to {
                        HStack(spacing: 0) { Circle().fill(Ink.accent).frame(width: 9, height: 9); Rectangle().fill(Ink.accent).frame(height: 2) }.padding(.leading, 62).offset(y: CGFloat(now - from) * k + 4.5).allowsHitTesting(false).accessibilityLabel("Now")
                    }
                }.frame(height: CGFloat(to - from) * k + 20, alignment: .top).padding(14)
            }
            .scrollIndicators(.never).defaultScrollAnchor(UnitPoint(x: 0, y: min(1, max(0, Double((now ?? 9 * 60) - 90 - from) / Double(max(1, to - from - 600)))))).modifier(EdgeFade())
        }
        .background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }
    private func block(_ x: ScheduleMath.Item) -> some View {
        let h = max(18, CGFloat(x.end - x.start) * DayPage.perMinute - 2), own = x.kind == .block, color = Ink.tint(x.color)
        return HStack(alignment: .top, spacing: 8) {
            if own { Capsule().fill(color).frame(width: 4) }
            VStack(alignment: .leading, spacing: 1) {
                Text(x.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                if h > 42 { Text(([x.sub, BlockTime.range(x.start, x.end - x.start)]).filter { !$0.isEmpty }.joined(separator: ", ")).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, h > 30 ? 6 : 0).frame(height: h, alignment: .top).clipped()
        .background(own ? AnyShapeStyle(Ink.row) : AnyShapeStyle(color.opacity(0.2)), in: .rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(own ? Ink.line : .clear) }
        .help(x.sub.isEmpty ? x.title : "\(x.title), \(x.sub)").accessibilityElement(children: .ignore).accessibilityLabel("\(x.title), \(BlockTime.range(x.start, x.end - x.start))")
    }
}
