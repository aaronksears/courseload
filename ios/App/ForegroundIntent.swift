import AppIntents

// Only the app (not the widget extension) may ask iOS to bring it to the front.
extension RecordOrMarkIntent: ForegroundContinuableIntent {}

extension IntentBridge {
    static func installForegroundFallback() {
        continueInApp = { run in
            return RecordOrMarkIntent().needsToContinueInForegroundError(IntentDialog(stringLiteral: "Open CourseLoad to start recording?")) {
                _ = try await run()
            }
        }
    }
}
