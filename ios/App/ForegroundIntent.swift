import AppIntents

// Only the app (not the widget extension) may ask iOS to bring it to the front.
extension RecordOrMarkIntent: ForegroundContinuableIntent {}

extension IntentBridge {
    static func installForegroundFallback() {
        continueInApp = { run in
            let why = LiveActivityController.lastError.map { " (iOS: \($0))" } ?? ""
            return RecordOrMarkIntent().needsToContinueInForegroundError(IntentDialog(stringLiteral: "Open CourseLoad to start recording?\(why)")) {
                _ = try await run()
            }
        }
    }
}
