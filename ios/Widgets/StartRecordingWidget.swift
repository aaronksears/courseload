import SwiftUI
import WidgetKit

/// Home Screen and Lock Screen widget: shows what a tap will record (the class
/// meeting now) and what's coming up next. One tap opens CourseLoad and starts.
struct StartRecordingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.courseload.ios.start-recording", provider: UpNextProvider()) { entry in
            StartRecordingView(entry: entry)
                .widgetURL(URL(string: "courseload://record-now"))
                .containerBackground(for: .widget) { Theme.surface }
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
        completion(entry(at: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UpNextEntry>) -> Void) {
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
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        default: small
        }
    }

    // MARK: Lock Screen

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: "record.circle").font(.title2.weight(.semibold))
        }
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(entry.now == nil ? "Record" : "Record now", systemImage: "record.circle")
                .font(.headline).widgetAccentable()
            if let now = entry.now {
                Text(now.klass.name).font(.caption).lineLimit(1)
                if let l = entry.lecture { Text(l).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            } else if let n = entry.next.first {
                Text("Next: \(n.klass.name)").font(.caption).lineLimit(1)
                Text(when(n)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("No class coming up").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Home Screen

    private var recordButton: some View {
        ZStack {
            Circle().fill(Theme.record).frame(width: 40, height: 40)
            Image(systemName: "mic.fill").font(.headline).foregroundStyle(.white)
        }
    }

    /// What a tap records.
    private var nowBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(entry.now == nil ? "TAP TO RECORD" : "RECORDS NOW")
                .font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
            if let now = entry.now {
                HStack(spacing: 5) {
                    Circle().fill(Color(hex: now.klass.color)).frame(width: 7, height: 7)
                    Text(now.klass.name).font(.system(.subheadline, design: .serif).weight(.semibold))
                        .foregroundStyle(Theme.ink).lineLimit(2)
                }
                Text([entry.lecture, Schedule.timeRange(now.klass)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
            } else {
                Text(entry.signedIn ? "No class right now" : "Open CourseLoad to sign in")
                    .font(.system(.subheadline, design: .serif)).foregroundStyle(Theme.ink).lineLimit(2)
            }
        }
    }

    private func nextRow(_ m: Schedule.Meeting) -> some View {
        HStack(spacing: 5) {
            Circle().fill(Color(hex: m.klass.color)).frame(width: 6, height: 6)
            Text(m.klass.name).font(.caption).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: 4)
            Text(when(m)).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                recordButton
                Spacer()
            }
            nowBlock
            Spacer(minLength: 0)
            if entry.now == nil, let n = entry.next.first {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Next: \(n.klass.name)").font(.caption2).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(when(n)).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                recordButton
                nowBlock
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                Text("UP NEXT").font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
                if entry.next.isEmpty {
                    Text("Nothing this week").font(.caption).foregroundStyle(Theme.muted)
                }
                ForEach(entry.next, id: \.self) { nextRow($0) }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "2:00 PM", "Tomorrow 9:00 AM" or "Tue 9:00 AM".
    private func when(_ m: Schedule.Meeting) -> String {
        let cal = Calendar.current
        let time = m.start.formatted(date: .omitted, time: .shortened)
        if cal.isDate(m.start, inSameDayAs: entry.date) { return time }
        if let t = cal.date(byAdding: .day, value: 1, to: entry.date), cal.isDate(m.start, inSameDayAs: t) { return "Tomorrow \(time)" }
        return "\(m.start.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    }
}
