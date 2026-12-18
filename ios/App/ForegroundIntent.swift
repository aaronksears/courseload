import AppIntents

// Only the app (not the widget extension) may ask iOS to bring it to the front.
extension RecordOrMarkIntent: ForegroundContinuableIntent {}

extension IntentBridge {
    static func installForegroundFallback() {
        continueInApp = { run in
            RecordOrMarkIntent().needsToContinueInForegroundError("Open CourseLoad to start recording?") {
                _ = try await run()
            }
        }
    }
}
