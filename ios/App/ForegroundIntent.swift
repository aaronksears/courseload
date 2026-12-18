import UIKit
import AppIntents

// Only the app (not the widget extension) may ask iOS to bring it to the front.
extension RecordOrMarkIntent: ForegroundContinuableIntent {}

extension IntentBridge {
    static func installForegroundFallback() {
        continueInApp = { run in
            var parts: [String] = []
            if let e = LiveActivityController.lastError { parts.append("banner: \(e)") }
            if !Recorder.startLog.isEmpty { parts.append(Recorder.startLog) }
            else if let e = IntentBridge.lastStartError as NSError? { parts.append("mic: \(e.domain) \(e.code)") }
            parts.append(UIApplication.shared.applicationState == .background ? "in background" : "app open")
            let why = " (\(parts.joined(separator: "; ")))"
            return RecordOrMarkIntent().needsToContinueInForegroundError(IntentDialog(stringLiteral: "Open CourseLoad to start recording?\(why)")) {
                _ = try await run()
            }
        }
    }
}
