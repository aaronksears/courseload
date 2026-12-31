import AppIntents
import SwiftUI
import WidgetKit

// The Home Screen widgets in Liquid Glass: one surface with the same margin all round, a heading, then rows an even distance
// apart, the last one resting on the bottom margin. Text too big for that leaves rows out instead of squeezing them.

/// The app's red for late work (Ink.late), readable on the widget's background.
private let glassLate = Color(uiColor: UIColor { RGB($0.userInterfaceStyle == .dark ? 0xFF9C92 : 0xA62F2B).ui })

/// Heading, then something quiet, then the number of things in the list.
private struct GlassTitle: View {
    var text: String, note: String? = nil, count = 0, offline: Date? = nil, stale = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(text).font(.headline.weight(.bold)).foregroundStyle(Theme.ink).layoutPriority(1)
            if let note { Text(note).font(.footnote.weight(.medium)).foregroundStyle(Theme.muted) }
            Spacer(minLength: 0)
            if stale { Image(systemName: "wifi.slash").font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityLabel(offline.map { "Offline, from \($0.formatted(date: .omitted, time: .shortened))" } ?? "Offline") }
            if count > 0 { Text("\(count)").font(.footnote.weight(.bold).monospacedDigit()).foregroundStyle(Theme.accent).widgetAccentable() }
        }.lineLimit(1)
    }
}

/// An icon with a name and one quiet line. Every row in a widget is this tall, so they all line up.
private struct GlassLine<Lead: View>: View {
    var title: String, detail: String
    var end: String? = nil
    var late = false, done = false
    var tile: CGFloat
    @ViewBuilder var lead: Lead
    var body: some View {
        // Short on room, everything is a size smaller, so a name isn't cut off as soon.
        let narrow = tile < 28
        HStack(spacing: 0) {
            lead.frame(width: tile, height: tile).padding(.trailing, narrow ? 7 : 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font((narrow ? Font.caption : .footnote).weight(.semibold)).strikethrough(done).foregroundStyle(Theme.ink.opacity(done ? 0.55 : 1))
                if !detail.isEmpty { Text(detail).font(.caption2.weight(.medium)).foregroundStyle(late && end == nil ? glassLate : Theme.muted) }
            }
            Spacer(minLength: 0)
            if let end { Text(end).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(late ? glassLate : Theme.muted).layoutPriority(1).padding(.leading, 10) }
        }.lineLimit(1)
    }
}

/// Room for a number of rows, evenly apart, starting with a gap. Missing rows keep their place.
private struct GlassRows: View {
    var slots: Int, tile: CGFloat, rows: [AnyView]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<slots, id: \.self) { i in
                Spacer(minLength: 5)
                if i < rows.count { rows[i] } else { GlassLine(title: " ", detail: " ", tile: tile) { Color.clear }.hidden() }
            }
        }.frame(maxWidth: .infinity)
    }
}

private struct GlassSay: View {
    var text: String
    var body: some View { Spacer(minLength: 0); Text(text).font(.footnote.weight(.medium)).foregroundStyle(Theme.muted); Spacer(minLength: 0) }
}

// MARK: Today

struct GlassTodayWidget: View {
    let entry: TodayEntry
    @Environment(\.widgetFamily) private var family
    private var plan: TodayPlan { entry.plan }
    private var small: Bool { family == .systemSmall }
    private var tile: CGFloat { small || family == .systemMedium ? 24 : 28 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GlassTitle(text: "Today", note: small ? nil : entry.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), count: family == .systemLarge || family == .systemExtraLarge ? 0 : plan.count, offline: entry.savedAt, stale: entry.savedAt != nil)
            if !entry.signedIn { GlassSay(text: "Open CourseLoad to sign in") }
            else if entry.empty { GlassSay(text: "Can't reach your server yet") }
            else if plan.count == 0 { GlassSay(text: "Nothing left today") }
            else {
                switch family {
                case .systemLarge: ViewThatFits(in: .vertical) { ForEach((1...8).reversed(), id: \.self) { sections($0) } }
                case .systemExtraLarge: ViewThatFits(in: .vertical) { ForEach((1...8).reversed(), id: \.self) { wide($0) } }
                default: ViewThatFits(in: .vertical) { ForEach((1...3).reversed(), id: \.self) { small ? AnyView(GlassRows(slots: $0, tile: tile, rows: mixed($0))) : AnyView(columns($0)) } }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var events: [AnyView] { plan.events.map { AnyView(event($0)) } }
    private var work: [AnyView] { plan.work.map { AnyView(assignment($0)) } }
    private var todos: [AnyView] { plan.todos.map { AnyView(todo($0)) } }
    /// Some of each kind.
    private func mixed(_ n: Int) -> [AnyView] {
        let s = Today.share(n, between: [events.count, work.count, todos.count])
        return Array(events.prefix(s[0]) + work.prefix(s[1]) + todos.prefix(s[2]))
    }

    /// The calendar beside things to do, or assignments beside to-dos. One kind alone runs over both.
    private func columns(_ n: Int) -> some View {
        var left = events, right = work + todos
        if !events.isEmpty, !work.isEmpty, !todos.isEmpty { let s = Today.share(n, between: [work.count, todos.count]); right = Array(work.prefix(s[0]) + todos.prefix(s[1])) }
        else if events.isEmpty, !work.isEmpty, !todos.isEmpty { left = work + Array(todos.dropFirst(n)); right = Array(todos.prefix(n)) + Array(work.dropFirst(n)) } // a short side takes from the other
        else if left.isEmpty || right.isEmpty { let all = left + right; left = Array(all.prefix(n)); right = Array(all.dropFirst(n)) }
        return HStack(spacing: 16) { GlassRows(slots: n, tile: tile, rows: left); GlassRows(slots: n, tile: tile, rows: right) }
    }

    private func sections(_ n: Int) -> some View {
        let s = Today.share(n, between: [events.count, work.count, todos.count]), full = n < plan.count
        let parts = [("Calendar", events, s[0]), ("Assignments", work, s[1]), ("To-dos", todos, s[2])].filter { $0.2 > 0 }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(parts, id: \.0) { p in
                gap(13, full); head(p.0, p.1.count)
                ForEach(0..<p.2, id: \.self) { gap(8, full); p.1[$0] }
            }
        }
    }
    /// A list that fills the widget stretches its gaps to end on the bottom margin. A shorter one keeps them.
    private func gap(_ h: CGFloat, _ full: Bool) -> some View { Spacer(minLength: h).frame(maxHeight: full ? .infinity : h) }
    private func head(_ t: String, _ n: Int) -> some View {
        HStack { Text(t); Spacer(minLength: 0); if n > 0 { Text("\(n)").monospacedDigit() } }.font(.caption.weight(.semibold)).foregroundStyle(Theme.muted).lineLimit(1)
    }
    private func wide(_ n: Int) -> some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach([("Calendar", events), ("Assignments", work), ("To-dos", todos)].filter { !$0.1.isEmpty }, id: \.0) { p in
                VStack(alignment: .leading, spacing: 0) { head(p.0, p.1.count).padding(.top, 14); GlassRows(slots: n, tile: tile, rows: p.1) }
            }
        }
    }

    // MARK: rows

    private func event(_ e: TodayEvent) -> some View {
        let full = family == .systemLarge && !e.place.isEmpty
        return GlassLine(title: e.title, detail: full ? "\(e.range), \(e.place)" : e.label(at: plan.minute), tile: tile) { WidgetTile(name: "", hex: e.color, symbol: "calendar", size: tile) }
            .accessibilityElement(children: .ignore).accessibilityLabel("\(e.title), \(e.label(at: plan.minute)), calendar event")
    }
    /// Opens the assignment. The small widget takes one link, so there it opens the day.
    @ViewBuilder private func assignment(_ w: TodayWork) -> some View {
        let sample = plan.day.isEmpty, late = !sample && w.isLate(on: plan.day, minute: plan.minute)
        let time = Schedule.minutes(w.time).map(Today.clock)
        let due = sample || w.due == plan.day ? "Due \(time ?? "today")" : "Due \(Today.weekday(w.due))"
        let row = GlassLine(title: w.title, detail: family == .systemLarge ? w.className : due, end: family == .systemLarge ? String(due.dropFirst(4)).capitalizedFirst : nil, late: late, tile: tile) { WidgetTile(name: w.className, hex: w.color, size: tile) }
        if !small, let url = URL(string: "courseload://assignments/\(w.id)") { Link(destination: url) { row } } else { row }
    }
    private func todo(_ t: TodayTodo) -> some View {
        let date = t.date ?? "", late = !plan.day.isEmpty && !date.isEmpty && date < plan.day
        let when = t.isDone ? "Done" : late ? Today.weekday(date) : "Today", big = family == .systemLarge
        return GlassLine(title: t.title, detail: big ? "" : late && !t.isDone ? "Due " + when : when, end: big ? when : nil, late: late && !t.isDone, done: t.isDone, tile: tile) {
            // A finger needs more room than the box takes, so the button spreads past it.
            Button(intent: TapTodoIntent(id: t.id)) {
                Image(systemName: t.isDone ? "checkmark.square.fill" : t.status == "in_progress" ? "square.lefthalf.filled" : "square")
                    .font(.system(size: tile * 0.68, weight: .medium)).foregroundStyle(Theme.accent).widgetAccentable()
                    .frame(width: tile + 16, height: tile + 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(.horizontal, -8).padding(.vertical, -5).accessibilityLabel(t.isDone ? "Undo \(t.title)" : "Check off \(t.title)")
        }
    }
}

private extension String { var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() } }

// MARK: Due soon

struct GlassDueWidget: View {
    let entry: DueEntry
    @Environment(\.widgetFamily) private var family
    private var small: Bool { family == .systemSmall }
    var body: some View {
        let tile: CGFloat = small ? 24 : 28
        VStack(alignment: .leading, spacing: 0) {
            GlassTitle(text: "Due soon", count: entry.items.count, offline: SharedStore.dueSoon?.fetchedAt, stale: entry.stale)
            if !entry.signedIn { GlassSay(text: "Open CourseLoad to sign in") }
            else if entry.items.isEmpty { GlassSay(text: "Nothing due this week") }
            else {
                ViewThatFits(in: .vertical) { ForEach((1...(family == .systemLarge ? 8 : 3)).reversed(), id: \.self) { n in
                    GlassRows(slots: n, tile: tile, rows: entry.items.prefix(n).map { i in AnyView(row(i, tile)) })
                } }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    @ViewBuilder private func row(_ i: DueItem, _ tile: CGFloat) -> some View {
        let day = Self.day(i, entry.date), line = GlassLine(title: i.title, detail: small ? "Due \(["Today", "Tomorrow"].contains(day) ? day.lowercased() : day)" : i.className, end: small ? nil : day, late: i.overdue, tile: tile) { WidgetTile(name: i.className, hex: i.colorHex, size: tile) }
        if !small, let url = URL(string: "courseload://assignments/\(i.id)") { Link(destination: url) { line } } else { line }
    }
    /// The time if it's today, else the day. A weekday alone is only clear for the days around today.
    private static func day(_ i: DueItem, _ now: Date) -> String {
        let cal = Calendar.current, away = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: i.due)).day ?? 0
        if away == 0 { return i.hasTime ? i.due.formatted(date: .omitted, time: .shortened) : "Today" }
        return away == 1 ? "Tomorrow" : abs(away) < 7 ? i.due.formatted(.dateTime.weekday(.abbreviated)) : i.due.formatted(.dateTime.month(.abbreviated).day())
    }
}

// MARK: recording

/// The class a tap records, or the next one, with the ones after it beside it.
struct GlassRecordWidget: View {
    let entry: UpNextEntry
    @Environment(\.widgetFamily) private var family
    private var focus: Schedule.Meeting? { entry.now ?? entry.next.first }
    var body: some View {
        if family == .systemMedium {
            let later = entry.next.filter { $0 != focus }
            HStack(spacing: 16) {
                main
                RoundedRectangle(cornerRadius: 1).fill(Theme.ink.opacity(0.12)).frame(width: 1)
                ViewThatFits(in: .vertical) { ForEach((1...3).reversed(), id: \.self) { rows(later, $0) } }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        } else { main }
    }
    private func rows(_ all: [Schedule.Meeting], _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if all.isEmpty { Text("Nothing else this week").font(.footnote.weight(.medium)).foregroundStyle(Theme.muted) }
            ForEach(0..<n, id: \.self) { i in
                if i > 0 { Spacer(minLength: 6) }
                if i < all.count { let m = all[i]; GlassLine(title: m.klass.name, detail: when(m), tile: 24) { WidgetTile(name: m.klass.name, hex: m.klass.color ?? "", size: 24) } }
                else { GlassLine(title: " ", detail: " ", tile: 24) { Color.clear }.hidden() }
            }
        }
    }
    private var main: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                if let m = focus { WidgetTile(name: m.klass.name, hex: m.klass.color ?? "", size: 36) }
                Spacer(minLength: 0); WidgetMic()
            }
            Spacer(minLength: 8)
            if let m = focus {
                Text(entry.now != nil ? "Now" : "Next").font(.caption.weight(.semibold)).foregroundStyle(entry.now != nil ? glassLate : Theme.muted)
                Text(m.klass.name).font(.headline.weight(.bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.8).padding(.top, 1)
                Text(entry.now != nil ? "Until \(clock(m.end))" : when(m)).font(.footnote.weight(.medium)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.85).padding(.top, 2)
            } else {
                Text(entry.signedIn ? "No classes this week" : "Open CourseLoad to sign in").font(.headline.weight(.bold)).foregroundStyle(Theme.ink).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
    private func when(_ m: Schedule.Meeting) -> String {
        let cal = Calendar.current, time = clock(m.start)
        if cal.isDate(m.start, inSameDayAs: entry.date) { return "Today \(time)" }
        if let t = cal.date(byAdding: .day, value: 1, to: entry.date), cal.isDate(m.start, inSameDayAs: t) { return "Tomorrow \(time)" }
        return "\(m.start.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }
}
