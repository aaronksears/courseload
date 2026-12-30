import SwiftUI
import WidgetKit

struct DueEntry: TimelineEntry {
    let date: Date
    let items: [DueItem]
    let signedIn: Bool
    let stale: Bool
}

struct DueProvider: TimelineProvider {
    func placeholder(in context: Context) -> DueEntry {
        DueEntry(date: Date(), items: DueProvider.sample, signedIn: true, stale: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (DueEntry) -> Void) {
        PaletteStore.reload()
        if context.isPreview && SharedStore.dueSoon == nil {
            completion(placeholder(in: context))
        } else {
            completion(entry(SharedStore.dueSoon, stale: false))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DueEntry>) -> Void) {
        // The widget process can outlive a palette change in the app; read it fresh.
        PaletteStore.reload()
        Task {
            var stale = false
            var snap: DueSnapshot?
            do {
                snap = try await DueSoon.refresh()
            } catch {
                snap = SharedStore.dueSoon
                stale = true
            }
            let now = Date()
            // Redraw at the next half hour and just after midnight, so "Today" stays right.
            let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400)).addingTimeInterval(60)
            let next = min(now.addingTimeInterval(30 * 60), midnight)
            completion(Timeline(entries: [entry(snap, stale: stale, at: now)], policy: .after(next)))
        }
    }

    private func entry(_ snap: DueSnapshot?, stale: Bool, at date: Date = Date()) -> DueEntry {
        DueEntry(date: date, items: snap?.items ?? [], signedIn: SharedStore.signedIn, stale: stale)
    }

    static let sample: [DueItem] = [
        DueItem(id: "1", title: "Lab report 4", className: "Biology 210", colorHex: "#7C9A6B",
                due: Date().addingTimeInterval(3600 * 5), hasTime: true, type: "homework", progress: 40),
        DueItem(id: "2", title: "Chapter 7 reading", className: "Psychology", colorHex: "#C98E82",
                due: Date().addingTimeInterval(86_400), hasTime: false, type: "reading", progress: 0),
        DueItem(id: "3", title: "Midterm", className: "Chemistry", colorHex: "#6B7FA8",
                due: Date().addingTimeInterval(86_400 * 3), hasTime: true, type: "exam", progress: 0),
    ]
}

struct DueSoonWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.courseload.ios.due", provider: DueProvider()) { entry in
            DueSoonView(entry: entry)
                .containerBackground(for: .widget) { WidgetBack { Theme.surface } }
                .widgetURL(URL(string: "courseload://due"))
        }
        .configurationDisplayName("Due Soon")
        .description("What's due in the next week, soonest first.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

private struct DueSoonView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DueEntry

    private var dueToday: Int {
        entry.items.filter { Calendar.current.isDateInToday($0.due) || $0.overdue }.count
    }

    var body: some View {
        switch family {
        case .accessoryInline:
            if let first = entry.items.first {
                Text("\(first.title) · \(DueSoon.shortLabel(first))")
            } else {
                Text("Nothing due this week")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(dueToday)").font(.title2.bold())
                    Text("today").font(.caption2)
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                if entry.items.isEmpty {
                    Text("Due soon").font(.headline)
                    Text(entry.signedIn ? "Nothing this week" : "Open CourseLoad to sign in").font(.caption)
                } else {
                    ForEach(entry.items.prefix(3)) { item in
                        HStack(spacing: 4) {
                            Text(DueSoon.shortLabel(item)).font(.caption2.bold()).frame(width: 34, alignment: .leading)
                            Text(item.title).font(.caption2).lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            HomeDueList(entry: entry, limit: family == .systemLarge ? 8 : family == .systemMedium ? 3 : 3,
                        compact: family == .systemSmall)
        }
    }
}

private struct HomeDueList: View {
    let entry: DueEntry
    let limit: Int
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: PaletteStore.isGlass ? 4 : compact ? 6 : 7) {
            HStack(alignment: .firstTextBaseline) {
                Text("Due soon").font(PaletteStore.isGlass ? .widgetHead(limit <= 3 ? .headline : .title3) : .system(.headline, design: .serif)).foregroundStyle(Theme.ink)
                Spacer()
                if !entry.items.isEmpty {
                    Text("\(entry.items.count)").font(.caption.bold()).foregroundStyle(Theme.accent)
                }
            }
            if !entry.signedIn {
                Text("Open CourseLoad to sign in.").font(.caption).foregroundStyle(Theme.muted).modifier(WidgetSheet())
            } else if entry.items.isEmpty {
                Spacer()
                Text("Nothing due this week.").font(.caption).foregroundStyle(Theme.muted).modifier(WidgetSheet())
                Spacer()
            } else {
                // The glass rows are taller, so as many as fit.
                ViewThatFits(in: .vertical) { ForEach(PaletteStore.isGlass ? Array((1...limit).reversed()) : [limit], id: \.self) { rows($0, small: limit <= 3) } }
                    .frame(maxWidth: .infinity, alignment: .leading).modifier(WidgetSheet())
                if !PaletteStore.isGlass { Spacer(minLength: 0) }
            }
            if entry.stale {
                Text("Offline · last update \(SharedStore.dueSoon?.fetchedAt.formatted(date: .omitted, time: .shortened) ?? "")")
                    .font(.system(size: 9)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxHeight: PaletteStore.isGlass ? .infinity : nil, alignment: .top)
    }

    private func rows(_ limit: Int, small: Bool) -> some View {
        VStack(alignment: .leading, spacing: PaletteStore.isGlass ? (small ? 3 : 6) : compact ? 6 : 7) {
                ForEach(entry.items.prefix(limit)) { item in
                    // Medium and large widgets open each assignment's page in the app;
                    // the small one opens the Home tab (widgets that small take one link).
                    Link(destination: URL(string: "courseload://assignments/\(item.id)")!) {
                    HStack(spacing: 7) {
                        if PaletteStore.isGlass { WidgetTile(name: item.className, hex: item.colorHex, size: compact ? 22 : small ? 24 : 28) } else { RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: item.colorHex)).frame(width: 3) }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(PaletteStore.isGlass ? (small ? .caption.weight(.semibold) : .subheadline.weight(.semibold)) : compact ? .caption.weight(.medium) : .subheadline.weight(.medium))
                                .foregroundStyle(Theme.ink).lineLimit(1)
                            Text(compact ? DueSoon.shortLabel(item) : "\(item.className) · \(DueSoon.label(item))")
                                .font(.caption2).foregroundStyle(item.overdue ? Theme.danger : Theme.muted).lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    }
                    .disabled(compact)
                }
        }
    }
}
