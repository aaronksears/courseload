import SwiftUI
import WidgetKit

@main
struct CourseLoadWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        DueSoonWidget()
        RecordingLiveActivity()
        RecordControl()
        OpenAndRecordControl()
        StartRecordingWidget()
    }
}
