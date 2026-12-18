import AppIntents
import SwiftUI
import WidgetKit

/// The Action button, Control Center and Lock Screen control: records the class
/// meeting now, or marks an important moment while recording.
struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.courseload.ios.record") {
            ControlWidgetButton(action: RecordOrMarkIntent()) {
                Label("Record lecture", systemImage: "record.circle")
            }
        }
        .displayName("Record lecture")
        .description("Starts recording the class meeting now. Press again while recording to mark an important moment.")
    }
}

/// Same as Record lecture, but opens CourseLoad straight away instead of asking.
struct OpenAndRecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.courseload.ios.open-record") {
            ControlWidgetButton(action: OpenAndRecordIntent()) {
                Label("Open & record", systemImage: "record.circle.fill")
            }
        }
        .displayName("Open & record")
        .description("Opens CourseLoad and starts recording the class meeting now, without asking first.")
    }
}

/// Home Screen and Lock Screen widget: one tap opens CourseLoad and starts recording.
struct StartRecordingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.courseload.ios.start-recording", provider: StartRecordingProvider()) { _ in
            StartRecordingView()
                .widgetURL(URL(string: "courseload://record-now"))
                .containerBackground(for: .widget) { Theme.surface }
        }
        .configurationDisplayName("Start recording")
        .description("Tap to open CourseLoad and start recording the class meeting now.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct StartRecordingProvider: TimelineProvider {
    func placeholder(in context: Context) -> SimpleEntry { SimpleEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> Void) { completion(SimpleEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> Void) {
        completion(Timeline(entries: [SimpleEntry(date: .now)], policy: .never))
    }
}

struct SimpleEntry: TimelineEntry { let date: Date }

struct StartRecordingView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "record.circle").font(.title2.weight(.semibold))
            }
            .widgetAccentable()
        } else {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(Theme.record).frame(width: 64, height: 64)
                    Image(systemName: "mic.fill").font(.title2.weight(.semibold)).foregroundStyle(.white)
                }
                Text("Record").font(.system(.headline, design: .serif)).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
