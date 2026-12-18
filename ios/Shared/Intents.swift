import AppIntents
import Foundation

/// The app fills these in when it launches. Intents run in the app's process
/// (Live Activity buttons, the Action button and Siri), so they reach the recorder
/// through here. In the widget extension they stay nil.
@MainActor
enum IntentBridge {
    static var recordOrMark: (() async throws -> String)?
    static var mark: (() async -> String)?
    static var togglePause: (() async -> String)?
    static var stop: (() async -> String)?
    /// Why starting from the button failed, shown in the open-the-app prompt.
    static var lastStartError: Error?
    /// Builds the error that asks iOS to open CourseLoad and run `run` there (app only).
    static var continueInApp: ((@escaping @MainActor () async throws -> String) -> Error)?
}

struct IntentFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// Starts recording the class meeting now, or marks an important moment if
/// already recording. Put it on the Action button, Control Center or the Lock Screen.
/// LiveActivityIntent too: that is what lets it show the Live Activity while CourseLoad
/// is in the background, and iOS only hands over the microphone once that is showing.
struct RecordOrMarkIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record or Mark Important"
    static let description = IntentDescription(
        "Starts recording the class that meets now. If CourseLoad is already recording, marks this moment as important.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let run = IntentBridge.recordOrMark else { throw IntentFailure(message: "Open CourseLoad once, then try again.") }
        do {
            let said = try await run()
            return .result(dialog: IntentDialog(stringLiteral: said))
        } catch let e as IntentFailure {
            throw e
        } catch {
            // iOS refused the microphone in the background: open CourseLoad and start there.
            IntentBridge.lastStartError = error
            throw IntentBridge.continueInApp?(run) ?? error
        }
    }
}

struct MarkImportantIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Mark Important"
    static let description = IntentDescription("Marks this moment of the lecture you're recording as important.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await IntentBridge.mark?() ?? "CourseLoad isn't recording."
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}

struct TogglePauseIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause or Resume Recording"
    static let description = IntentDescription("Pauses the recording, or resumes it.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await IntentBridge.togglePause?() ?? "CourseLoad isn't recording."
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}

struct StopRecordingIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Recording"
    static let description = IntentDescription("Stops the lecture recording. It uploads to CourseLoad when you have a connection.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let said = await IntentBridge.stop?() ?? "CourseLoad isn't recording."
        return .result(dialog: IntentDialog(stringLiteral: said))
    }
}
