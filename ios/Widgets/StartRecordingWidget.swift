import SwiftUI
import WidgetKit

/// Home Screen and Lock Screen widget: shows what a tap will record (the class
/// meeting now) and what's coming up next. One tap opens CourseLoad and starts.
struct StartRecordingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.courseload.ios.start-recording", provider: UpNextProvider()) { entry in
            StartRecordingView(entry: entry)
                .widgetURL(URL(string: "courseload://record-now"))
                .containerBackground(for: .widget) { WidgetBack { UpNextBackground(entry: entry) } }
        }
        .configurationDisplayName("Start recording")
        .description("Shows the class meeting now and what's next. Tap to open CourseLoad and start recording.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct UpNextEntry: TimelineEntry {
    let date: Date
    let signedIn: Bool
    /// The class a tap records now (meeting within 15 minutes either side).
    let now: Schedule.Meeting?
    let lecture: String?
    /// The meetings after it.
    let next: [Schedule.Meeting]
}

struct UpNextProvider: TimelineProvider {
    func placeholder(in context: Context) -> UpNextEntry {
        UpNextEntry(date: .now, signedIn: true, now: nil, lecture: nil, next: [])
    }

    func getSnapshot(in context: Context, completion: @escaping (UpNextEntry) -> Void) {
        PaletteStore.reload()
        completion(entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpNextEntry>) -> Void) {
        PaletteStore.reload()
        // A new entry whenever "now" or "next" changes: 15 minutes before each
        // meeting starts and 15 minutes after it ends, over the next day.
        let start = Date()
        let meetings = Schedule.upcoming(SharedStore.classes, terms: SharedStore.terms, from: start, days: 2)
        var times: Set<Date> = [start]
        for m in meetings {
            for t in [m.start.addingTimeInterval(-15 * 60), m.end.addingTimeInterval(15 * 60 + 1)]
            where t > start && t < start.addingTimeInterval(36 * 3600) { times.insert(t) }
        }
        let midnight = Calendar.current.startOfDay(for: start.addingTimeInterval(86_400))
        times.insert(midnight) // so "Tomorrow" becomes "Today"
        let entries = times.sorted().map { entry(at: $0) }
        completion(Timeline(entries: entries, policy: .after(start.addingTimeInterval(6 * 3600))))
    }

    private func entry(at date: Date) -> UpNextEntry {
        let classes = SharedStore.classes
        let terms = SharedStore.terms
        let all = Schedule.upcoming(classes, terms: terms, from: date, days: 8)
        let window: (Schedule.Meeting) -> Bool = {
            date >= $0.start.addingTimeInterval(-15 * 60) && date <= $0.end.addingTimeInterval(15 * 60)
        }
        let now = all.first(where: window)
        let next = all.filter { $0 != now && $0.start > date }
        let lecture = now.map { Schedule.title(for: $0.klass, kind: "lecture", terms: terms, date: date) }
        return UpNextEntry(date: date, signedIn: SharedStore.signedIn, now: now, lecture: lecture, next: Array(next.prefix(3)))
    }
}

struct StartRecordingView: View {
    let entry: UpNextEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "record.circle").font(.title2.weight(.semibold))
            }
            .widgetAccentable()
        case .accessoryRectangular: UpNextCard(entry: entry, size: .lockScreen)
        case .systemMedium: UpNextCard(entry: entry, size: .medium)
        default: UpNextCard(entry: entry, size: .small)
        }
    }
}

/// Tinted with the color of the class a tap records (or the next one).
struct UpNextBackground: View {
    let entry: UpNextEntry

    var body: some View {
        let color = (entry.now ?? entry.next.first).map { Color(hex: $0.klass.color) }
        ZStack {
            Theme.surface
            if let color {
                LinearGradient(colors: [color.opacity(entry.now != nil ? 0.38 : 0.22), color.opacity(0.08)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
    }
}

/// The widget's face. Plain SwiftUI (no WidgetKit) so it can be rendered on its own.
struct UpNextCard: View {
    enum Size { case small, medium, lockScreen }
    let entry: UpNextEntry
    let size: Size

    var body: some View {
        switch size {
        case .lockScreen: lockScreen
        case .medium:
            HStack(alignment: .top, spacing: 0) {
                main.frame(maxWidth: .infinity, alignment: .leading)
                Rectangle().fill(PaletteStore.isGlass ? .clear : Theme.line).frame(width: 1).padding(.horizontal, 12)
                upNext.frame(maxWidth: .infinity, alignment: .leading)
            }
        case .small: main
        }
    }

    // MARK: pieces

    /// The class a tap records now, or (between classes) the next one.
    private var focus: Schedule.Meeting? { entry.now ?? entry.next.first }

    private var main: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(entry.now != nil ? "NOW" : (focus != nil ? "NEXT" : "RECORD"))
                    .font(.caption2.weight(.bold)).tracking(0.6)
                    .foregroundStyle(entry.now != nil ? Theme.danger : Theme.muted)
                Spacer()
                if PaletteStore.isGlass { WidgetMic() } else {
                    ZStack {
                        Circle().fill(Theme.record)
                        Image(systemName: "mic.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                    }
                    .frame(width: 34, height: 34)
                }
            }
            Spacer(minLength: 6)
            if let m = focus {
                HStack(alignment: .top, spacing: 7) {
                    if PaletteStore.isGlass { WidgetTile(name: m.klass.name, hex: m.klass.color ?? "", size: 30) } else { Capsule().fill(Color(hex: m.klass.color)).frame(width: 4) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.klass.name)
                            .font(.system(size: PaletteStore.isGlass ? 17 : 19, weight: PaletteStore.isGlass ? .bold : .semibold, design: PaletteStore.isGlass ? .default : .serif))
                            .foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.75)
                        Text(entry.now != nil ? (entry.lecture ?? "Lecture") : when(m))
                            .font(.caption.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.85)).lineLimit(1)
                        Text(entry.now != nil ? "Until \(clock(m.end))" : "Tap to record anyway")
                            .font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: PaletteStore.isGlass ? .infinity : nil, alignment: .leading).modifier(WidgetSheet(out: size == .small ? 7 : 5))
            } else {
                VStack(alignment: .leading, spacing: 0) {
                Text(entry.signedIn ? "No classes this week" : "Open CourseLoad to sign in")
                    .font(.system(size: 17, weight: .semibold, design: PaletteStore.isGlass ? .default : .serif))
                    .foregroundStyle(Theme.ink).lineLimit(2)
                Text("Tap to record").font(.caption2).foregroundStyle(Theme.muted).padding(.top, 3)
                }.modifier(WidgetSheet())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var upNext: some View {
        let rows = Array(entry.next.filter { $0 != focus }.prefix(3))
        return VStack(alignment: .leading, spacing: PaletteStore.isGlass ? 6 : 8) {
            Text("LATER").font(.caption2.weight(.bold)).tracking(0.6).foregroundStyle(Theme.muted)
                .frame(height: PaletteStore.isGlass ? 14 : 34, alignment: .center)
            if rows.isEmpty {
                Text("Nothing else this week").font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(rows, id: \.self) { m in
                HStack(alignment: .top, spacing: 7) {
                    if PaletteStore.isGlass { WidgetTile(name: m.klass.name, hex: m.klass.color ?? "", size: 24) } else { Capsule().fill(Color(hex: m.klass.color)).frame(width: 3) }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.klass.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(when(m)).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: PaletteStore.isGlass ? .infinity : nil, alignment: .leading).modifier(WidgetSheet(out: 5)).padding(.top, PaletteStore.isGlass ? -7 : 0)
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(entry.now != nil ? "Record now" : "Record", systemImage: "record.circle")
                .font(.headline)
            if let now = entry.now {
                Text(now.klass.name).font(.caption).lineLimit(1)
                Text("\(entry.lecture ?? "Lecture") · until \(clock(now.end))").font(.caption2).opacity(0.7).lineLimit(1)
            } else if let n = entry.next.first {
                Text("Next: \(n.klass.name)").font(.caption).lineLimit(1)
                Text(when(n)).font(.caption2).opacity(0.7).lineLimit(1)
            } else {
                Text("No class coming up").font(.caption).opacity(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    /// "Today 2:00 PM", "Tomorrow 9:00 AM" or "Tue 9:00 AM".
    private func when(_ m: Schedule.Meeting) -> String {
        let cal = Calendar.current
        let time = clock(m.start)
        if cal.isDate(m.start, inSameDayAs: entry.date) { return "Today \(time)" }
        if let t = cal.date(byAdding: .day, value: 1, to: entry.date), cal.isDate(m.start, inSameDayAs: t) { return "Tomorrow \(time)" }
        return "\(m.start.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }
}
