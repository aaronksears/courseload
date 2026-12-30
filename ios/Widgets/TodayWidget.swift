import AppIntents
import SwiftUI
import WidgetKit

/// Today at a glance: calendar events still to come, assignments and to-dos.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.courseload.ios.today", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBack { Theme.surface } }
                .widgetURL(URL(string: "courseload://day"))
        }
        .configurationDisplayName("Today")
        .description("Your calendar events, assignments and to-dos for today.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
                            .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

/// A tap on a to-do's circle. iOS redraws the widget when this finishes.
struct TapTodoIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Off To-do"
    static let isDiscoverable = false

    @Parameter(title: "To-do") var id: String
    init() {}
    init(id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        try await Today.tap(todo: id)
        return .result()
    }
}

struct TodayEntry: TimelineEntry {
    let date: Date
    let plan: TodayPlan
    let signedIn: Bool
    /// When the saved copy is from, if the server couldn't be reached.
    var savedAt: Date?
    /// Signed in, but nothing has ever loaded.
    var empty = false
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, plan: Self.sample, signedIn: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        PaletteStore.reload()
        if context.isPreview && SharedStore.today == nil {
            completion(placeholder(in: context))
        } else {
            completion(entry(SharedStore.today, stale: false, at: .now))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        PaletteStore.reload()
        Task {
            let fresh = try? await Today.refresh()
            let snap = fresh ?? SharedStore.today
            let now = Date()
            let entries = Today.changes(snap, from: now).map { entry(snap, stale: fresh == nil, at: $0) }
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
        }
    }

    private func entry(_ snap: TodaySnapshot?, stale: Bool, at date: Date) -> TodayEntry {
        TodayEntry(date: date, plan: Today.plan(snap, at: date), signedIn: SharedStore.signedIn,
                   savedAt: stale ? snap?.fetchedAt : nil, empty: snap == nil)
    }

    static let sample = TodayPlan(day: "", minute: 0, events: [
        TodayEvent(key: "1", title: "Devotional", place: "Marriott Center", color: "#B7791F", all_day: false, start: "11:05", end: "11:50"),
    ], work: [
        TodayWork(id: "1", title: "Lab report 4", className: "Biology 210", color: "#7C9A6B", due: "", time: "17:00", planned: ""),
        TodayWork(id: "2", title: "Chapter 7 reading", className: "Psychology", color: "#C98E82", due: "", time: "23:59", planned: ""),
    ], todos: [TodayTodo(id: "1", title: "Call the dentist", date: "", status: "not_started")])
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        switch family {
        case .accessoryInline: TodayCard(entry: entry, size: .inline)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                TodayCard(entry: entry, size: .circle)
            }
        case .accessoryRectangular: TodayCard(entry: entry, size: .lockScreen)
        case .systemMedium: TodayCard(entry: entry, size: .medium)
        case .systemLarge: TodayCard(entry: entry, size: .large)
        case .systemExtraLarge: TodayCard(entry: entry, size: .wide)
        default: TodayCard(entry: entry, size: .small)
        }
    }
}

/// The widget's face. Plain SwiftUI (no WidgetKit) so it can be rendered on its own.
struct TodayCard: View {
    enum Size { case small, medium, large, wide, lockScreen, inline, circle }
    let entry: TodayEntry
    let size: Size

    private var plan: TodayPlan { entry.plan }

    /// What to say when there's nothing to list.
    private var message: String? {
        if !entry.signedIn { return "Open CourseLoad to sign in." }
        if entry.empty { return "Can't reach your server yet." }
        let home = size != .lockScreen && size != .inline && size != .circle
        return (home ? plan.count : plan.events.count + plan.left) == 0 ? "Nothing left today." : nil
    }

    var body: some View {
        switch size {
        case .inline: inline
        case .circle:
            VStack(spacing: 0) {
                Text("\(plan.left)").font(.title2.bold())
                Text("to do").font(.caption2)
            }
            .accessibilityElement(children: .combine)
        case .lockScreen: lockScreen
        default: home
        }
    }

    // MARK: Lock Screen

    private var inline: some View {
        if let message { return Text(message) }
        if let e = plan.events.first(where: { !$0.all_day }) { return Text("\(e.label(at: plan.minute)) · \(e.title)") }
        if plan.left > 0 { return Text("\(plan.left) to do today") }
        return Text(plan.events.first?.title ?? "")
    }

    private var lockScreen: some View {
        let n = Today.share(3, between: [plan.events.count, plan.work.count, plan.left - plan.work.count])
        return VStack(alignment: .leading, spacing: 1) {
            if let message {
                Text("Today").font(.headline)
                Text(message).font(.caption)
            }
            ForEach(plan.events.prefix(n[0])) { line("calendar", $0.title, $0.all_day ? nil : $0.label(at: plan.minute)) }
            ForEach(plan.work.prefix(n[1])) { line("book.closed", $0.title, nil) }
            ForEach(plan.todos.filter { !$0.isDone }.prefix(n[2])) { line("circle", $0.title, nil) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ symbol: String, _ title: String, _ time: String?) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.caption2).frame(width: 14)
            Text(title).font(.caption.weight(.medium)).lineLimit(1)
            if let time { Text(time).font(.caption2).opacity(0.7).lineLimit(1).layoutPriority(1) }
        }
    }

    // MARK: Home Screen

    /// Rows of things to do, counting one that was just checked off.
    private var tasks: Int { plan.work.count + plan.todos.count }

    private var home: some View {
        VStack(alignment: .leading, spacing: size == .small ? 5 : 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today").font(.widgetHead(size == .small ? .headline : .title3)).foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                Text(entry.date.formatted(size == .small ? .dateTime.weekday(.abbreviated).day() : .dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(1)
            }
            if let message {
                Spacer(minLength: 0)
                Text(message).font(.subheadline).foregroundStyle(Theme.muted).modifier(WidgetSheet())
                Spacer(minLength: 0)
            } else {
                // As many rows as fit, whatever the phone and text size.
                ViewThatFits(in: .vertical) {
                    ForEach(rowChoices, id: \.self) { rows($0) }
                }
            }
            if let saved = entry.savedAt {
                Spacer(minLength: 0)
                Text("Offline · from \(saved.formatted(Calendar.current.isDate(saved, inSameDayAs: entry.date) ? .dateTime.hour().minute() : .dateTime.weekday(.abbreviated).hour().minute()))")
                    .font(.system(size: 9)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var rowChoices: [Int] {
        switch size {
        case .small: return Array((1...4).reversed())
        case .medium: return Array((1...4).reversed())
        case .wide: return Array((1...9).reversed())
        default: return Array((3...11).reversed())
        }
    }

    @ViewBuilder private func rows(_ limit: Int) -> some View {
        switch size {
        case .small:
            let glass = PaletteStore.isGlass
            let n = Today.share(limit, between: [plan.events.count, plan.work.count, plan.todos.count])
            let more = plan.count - n.reduce(0, +)
            VStack(alignment: .leading, spacing: glass ? 6 : 4) {
                ForEach(plan.events.prefix(n[0])) { event($0) }
                ForEach(plan.work.prefix(n[1])) { work($0) }
                ForEach(plan.todos.prefix(n[2])) { todo($0) }
                if more > 0 { moreText(more) }
            }
            .frame(maxWidth: glass ? .infinity : nil, alignment: .leading)
            .modifier(WidgetSheet())
        case .medium:
            // Two columns: the calendar beside things to do, or assignments beside to-dos on a
            // day with no events. A list on its own runs over both.
            HStack(alignment: .top, spacing: PaletteStore.isGlass ? 17 : 12) {
                if !plan.events.isEmpty && tasks > 0 {
                    let n = Today.share(limit, between: [plan.work.count, plan.todos.count])
                    eventColumn(limit)
                    divider
                    column("To do", more: tasks - n[0] - n[1]) {
                        ForEach(plan.work.prefix(n[0])) { work($0) }
                        ForEach(plan.todos.prefix(n[1])) { todo($0) }
                    }
                } else if !plan.work.isEmpty && !plan.todos.isEmpty {
                    column("Assignments", more: plan.work.count - limit) { ForEach(plan.work.prefix(limit)) { work($0) } }
                    divider
                    column("To-dos", more: plan.todos.count - limit) { ForEach(plan.todos.prefix(limit)) { todo($0) } }
                } else {
                    let title = !plan.events.isEmpty ? "Calendar" : !plan.work.isEmpty ? "Assignments" : "To-dos"
                    ForEach([0, limit], id: \.self) { skip in
                        column(skip == 0 ? title : " ", more: skip == 0 ? 0 : plan.count - 2 * limit) {
                            ForEach(plan.events.dropFirst(skip).prefix(limit)) { event($0) }
                            ForEach(plan.work.dropFirst(skip).prefix(limit)) { work($0) }
                            ForEach(plan.todos.dropFirst(skip).prefix(limit)) { todo($0) }
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .wide:
            HStack(alignment: .top, spacing: 18) {
                eventColumn(limit)
                column("Assignments", more: plan.work.count - limit) {
                    if plan.work.isEmpty { none("None for today") }
                    ForEach(plan.work.prefix(limit)) { work($0) }
                }
                column("To-dos", more: plan.todos.count - limit) {
                    if plan.todos.isEmpty { none("None for today") }
                    ForEach(plan.todos.prefix(limit)) { todo($0) }
                }
            }
        default:
            let n = Today.share(limit, between: [plan.events.count, plan.work.count, plan.todos.count])
            VStack(alignment: .leading, spacing: 11) {
                if !plan.events.isEmpty { column("Calendar", more: plan.events.count - n[0]) { ForEach(plan.events.prefix(n[0])) { event($0) } } }
                if !plan.work.isEmpty { column("Assignments", more: plan.work.count - n[1]) { ForEach(plan.work.prefix(n[1])) { work($0) } } }
                if !plan.todos.isEmpty { column("To-dos", more: plan.todos.count - n[2]) { ForEach(plan.todos.prefix(n[2])) { todo($0) } } }
            }
        }
    }

    @ViewBuilder private var divider: some View { if !PaletteStore.isGlass { Rectangle().fill(Theme.line).frame(width: 1) } }

    private func eventColumn(_ limit: Int) -> some View {
        column("Calendar", more: plan.events.count - limit) {
            if plan.events.isEmpty { none("Nothing left today") }
            ForEach(plan.events.prefix(limit)) { event($0) }
        }
    }

    private func column<C: View>(_ title: String, more: Int, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(PaletteStore.isGlass ? title : title.uppercased()).font(.caption2.weight(.bold)).tracking(PaletteStore.isGlass ? 0 : 0.6).foregroundStyle(Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if more > 0 { moreText(more) }
            }
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: PaletteStore.isGlass && size != .large ? .infinity : nil, alignment: .topLeading)
        .modifier(WidgetSheet(out: size == .large ? 7 : 5, down: size == .large ? 0 : 7))
    }

    private func moreText(_ n: Int) -> some View {
        Text("+\(n) more").font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted).lineLimit(1)
    }
    private func none(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(Theme.muted) }

    // MARK: rows

    private var narrow: Bool { size == .small || size == .medium }

    private func event(_ e: TodayEvent) -> some View {
        let time = narrow ? e.label(at: plan.minute) : e.range
        return barRow(e.color, "", e.title, time + (e.place.isEmpty || narrow ? "" : " · \(e.place)"))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(e.title), \(e.label(at: plan.minute)), calendar event")
    }

    /// Opens the assignment. The small widget takes one link, so there it opens Day.
    @ViewBuilder private func work(_ w: TodayWork) -> some View {
        let late = plan.day.isEmpty ? false : w.isLate(on: plan.day, minute: plan.minute)
        // The gallery's sample has no real dates.
        let when = plan.day.isEmpty ? "Due \(Schedule.minutes(w.time).map(Today.clock) ?? "today")" : w.label(on: plan.day, minute: plan.minute)
        let row = barRow(w.color, w.className, w.title, narrow ? when : "\(w.className) · \(when)", late: late)
        if size != .small, let url = URL(string: "courseload://assignments/\(w.id)") {
            Link(destination: url) { row }
        } else {
            row
        }
    }

    private func todo(_ t: TodayTodo) -> some View {
        let late = !plan.day.isEmpty && (t.date ?? "9999") < plan.day
        let glass = PaletteStore.isGlass, tile: CGFloat = narrow ? 22 : 28
        return HStack(spacing: glass ? 7 : 6) {
            // A finger needs more room than the circle takes, so the button spreads past the row.
            Button(intent: TapTodoIntent(id: t.id)) {
                Image(systemName: PaletteStore.isGlass ? (t.isDone ? "checkmark.square.fill" : t.status == "in_progress" ? "square.lefthalf.filled" : "square") : t.isDone ? "checkmark.circle.fill" : t.status == "in_progress" ? "circle.lefthalf.filled" : "circle")
                    .font(.system(size: glass ? (narrow ? 13 : 16) : narrow ? 13 : 16, weight: .medium)).foregroundStyle(late && !t.isDone ? Theme.danger : Theme.accent)
                    .frame(width: glass ? tile + 14 : narrow ? 30 : 36, height: narrow ? 24 : 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // In Liquid Glass it takes the same width as a class icon, so both line up.
            .padding(.horizontal, glass ? -7 : narrow ? -8 : -10).padding(.vertical, glass ? -2 : -6)
            .accessibilityLabel(t.isDone ? "Undo \(t.title)" : "Check off \(t.title)")
            Text(t.title).font(titleFont).strikethrough(t.isDone).foregroundStyle(Theme.ink.opacity(t.isDone ? 0.5 : 1)).lineLimit(1)
                .accessibilityLabel("\(t.title), to-do\(t.isDone ? ", done" : late ? ", late" : "")")
            if late && !narrow && !t.isDone {
                Text("From \(Today.weekday(t.date ?? ""))").font(.caption2).foregroundStyle(Theme.danger).lineLimit(1).layoutPriority(1)
            }
        }
    }

    private var titleFont: Font { narrow ? .caption.weight(.semibold) : .subheadline.weight(.semibold) }

    private func barRow(_ color: String, _ klass: String, _ title: String, _ detail: String, late: Bool = false) -> some View {
        HStack(spacing: 7) {
            if PaletteStore.isGlass { WidgetTile(name: klass, hex: color, symbol: klass.isEmpty ? "calendar" : nil, size: narrow ? 22 : 28) } else { Capsule().fill(Color(hex: color)).frame(width: 3) }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(titleFont).foregroundStyle(Theme.ink).lineLimit(1)
                Text(detail).font(.caption2).foregroundStyle(late ? Theme.danger : Theme.muted).lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
