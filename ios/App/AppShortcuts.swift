import AppIntents

/// "What's due in CourseLoad?" for Siri and Shortcuts.
struct WhatsDueIntent: AppIntent {
    static let title: LocalizedStringResource = "What's Due Soon"
    static let description = IntentDescription("Lists what's due in the next few days.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let snap = (try? await DueSoon.refresh()) ?? SharedStore.dueSoon
        let items = (snap?.items ?? []).filter { $0.due < Date().addingTimeInterval(3 * 86_400) }
        guard !items.isEmpty else { return .result(dialog: "Nothing is due in the next three days.") }
        let lines = items.prefix(5).map { "\($0.title) for \($0.className), \(DueSoon.label($0))" }
        let more = items.count > 5 ? " And \(items.count - 5) more." : ""
        return .result(dialog: IntentDialog(stringLiteral: "\(items.count) due soon: " + lines.joined(separator: ". ") + "." + more))
    }
}

struct CourseLoadShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RecordOrMarkIntent(), phrases: [
            "Record lecture in \(.applicationName)",
            "Start \(.applicationName) recording",
            "Mark important in \(.applicationName)",
        ], shortTitle: "Record or Mark", systemImageName: "record.circle")
        AppShortcut(intent: StopRecordingIntent(), phrases: [
            "Stop \(.applicationName) recording",
        ], shortTitle: "Stop Recording", systemImageName: "stop.circle")
        AppShortcut(intent: WhatsDueIntent(), phrases: [
            "What's due in \(.applicationName)",
            "What's due soon in \(.applicationName)",
        ], shortTitle: "What's Due", systemImageName: "checklist")
    }
}
