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
