import Foundation
import SwiftUI
import WebKit
import WidgetKit

/// Sign-in state and the server data the screens show, cached for offline use.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var signedIn = SharedStore.signedIn
    @Published var userName = SharedStore.userName
    @Published var classes: [ClassInfo] = SharedStore.classes
    @Published var terms: [TermInfo] = SharedStore.terms
    @Published var recordings: [RecordingSummary] = []
    @Published var due: DueSnapshot? = SharedStore.dueSoon
    @Published var loadError: String?
    @Published var tab: Tab = .home
    /// A class to choose on the Record screen, set by a lecture's Record button.
    @Published var recordClass: String?
    @Published var darkRoom = false
    /// The design-system gallery (courseload://gallery), for checking the look.
    @Published var galleryOpen = false

    enum Tab: Hashable { case home, week, day, record, lectures, notes }

    static var startInDarkRoom: Bool {
        get { AppGroup.defaults.bool(forKey: "startInDarkRoom") }
        set { AppGroup.defaults.set(newValue, forKey: "startInDarkRoom") }
    }

    var activeClasses: [ClassInfo] { classes.filter { $0.archived != true } }

    func signIn(server: String, username: String, password: String) async throws {
        var text = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text), url.host != nil else { throw APIError.http(400, "That address doesn't look right.") }
        let (token, name) = try await APIClient.signIn(server: url, username: username.trimmingCharacters(in: .whitespaces), password: password)
        SharedStore.serverURL = url
        SharedStore.token = token
        SharedStore.userName = name
        userName = name
        signedIn = true
        await refresh()
        Uploader.shared.kick()
    }

    func signOut() {
        // Earlier versions showed the website in a web view; drop its sign-in too.
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        SharedStore.signOut()
        FileCache.clear()
        signedIn = false
        classes = []
        recordings = []
        due = nil
        Store.shared.signedOut()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refresh() async {
        guard let api = APIClient.shared, SharedStore.signedIn else { return }
        Task { await Store.shared.probe() }
        do {
            async let c = api.get("/classes", as: [ClassInfo].self)
            async let t = api.get("/terms", as: [TermInfo].self)
            async let r = api.get("/recordings", query: [
                "date_from": ServerDate.dayString(Calendar.current.date(byAdding: .day, value: -60, to: Date())!),
            ], as: [RecordingSummary].self)
            let (classes, terms, recs) = try await (c, t, r)
            self.classes = classes
            self.terms = terms
            self.recordings = recs
            SharedStore.classes = classes
            SharedStore.terms = terms
            loadError = nil
        } catch APIError.http(401, _) {
            loadError = APIError.http(401, "").localizedDescription
        } catch {
            loadError = error.localizedDescription
        }
        await refreshDue()
        await Store.shared.load()
    }

    func refreshDue() async {
        if let snap = try? await DueSoon.refresh() {
            due = snap
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func classInfo(_ id: String?) -> ClassInfo? { id.flatMap { id in classes.first { $0.id == id } } }

    /// What the Action button records: the class meeting now (adding to today's
    /// recording of it if there is one), or a one-off recording.
    func quickTarget() -> RecordTarget {
        let now = Date()
        let c = Schedule.classMeeting(at: now, in: activeClasses)
        let today = ServerDate.dayString(now)
        if let c, let existing = recordings.first(where: { $0.class_id == c.id && $0.date == today && $0.kind == "lecture" }) {
            return RecordTarget(recordingId: existing.id, newRecording: nil, title: existing.title, className: c.name,
                                colorHex: c.color ?? "")
        }
        let title = Schedule.title(for: c, kind: c == nil ? "other" : "lecture", terms: terms)
        return RecordTarget(recordingId: nil,
                            newRecording: NewRecording(classId: c?.id, title: title, kind: c == nil ? "other" : "lecture", date: today),
                            title: title, className: c?.name ?? "No class", colorHex: c?.color ?? "")
    }

    // MARK: intents (Action button, Siri, Live Activity buttons)

    func installIntentHandlers() {
        IntentBridge.installForegroundFallback()
        IntentBridge.recordOrMark = {
            let rec = Recorder.shared
            if rec.isActive {
                guard let t = rec.mark() else { return "Couldn't mark that moment." }
                return "Marked \(Clock.format(t)) as important."
            }
            let target = AppModel.shared.quickTarget()
            try await rec.start(target)
            if AppModel.startInDarkRoom { AppModel.shared.darkRoom = true }
            return "Recording \(target.className == "No class" ? target.title : target.className)."
        }
        IntentBridge.mark = {
            guard let t = Recorder.shared.mark() else { return "CourseLoad isn't recording." }
            return "Marked \(Clock.format(t)) as important."
        }
        IntentBridge.togglePause = {
            let rec = Recorder.shared
            switch rec.state {
            case .recording: rec.pause(); return "Paused."
            case .paused, .interrupted: rec.resume(); return rec.state == .recording ? "Recording again." : (rec.notice ?? "Couldn't resume yet.")
            case .idle: return "CourseLoad isn't recording."
            }
        }
        IntentBridge.stop = {
            guard let j = Recorder.shared.stop() else { return "CourseLoad isn't recording." }
            return "Saved \(Clock.format(j.durationSec)) of \(j.target.className == "No class" ? j.target.title : j.target.className). It uploads when you have a connection."
        }
    }
}
