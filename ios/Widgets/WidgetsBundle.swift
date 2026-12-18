import SwiftUI
import WidgetKit

@main
struct CourseLoadWidgets: WidgetBundle {
    var body: some Widget {
        DueSoonWidget()
        RecordingLiveActivity()
        RecordControl()
        OpenAndRecordControl()
        StartRecordingWidget()
    }
}
