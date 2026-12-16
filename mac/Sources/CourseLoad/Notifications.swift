import AppKit
import Foundation
import UserNotifications

/// macOS notifications. Clicking one opens its CourseLoad page in the app window.
final class Notifier: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = Notifier()
    static let classCategory = "CLASS_START"
    static let recordAction = "RECORD"

    func setUp() {
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        let record = UNNotificationAction(identifier: Notifier.recordAction, title: "Record", options: [.foreground])
        c.setNotificationCategories([
            UNNotificationCategory(identifier: Notifier.classCategory, actions: [record], intentIdentifiers: []),
        ])
        c.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String, path: String, category: String? = nil, sound: Bool = false) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = ["path": path]
        if let category { content.categoryIdentifier = category }
        if sound { content.sound = .default }
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler done: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        var path = info["path"] as? String ?? "/"
        if response.actionIdentifier == Notifier.recordAction, let rec = info["recordPath"] as? String {
            path = rec
        }
        Task { @MainActor in AppModel.shared.open(path: path) }
        done()
    }
}

/// "Bio 101 starts now" with a Record button, at each class's start time.
@MainActor
final class ClassReminders {
    static let shared = ClassReminders()
    private var api: API?
    private var classes: [[String: Any]] = []
    private var fetchedAt = Date.distantPast
    private var fired = Set<String>()
    private var timer: Timer?

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "classReminders") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "classReminders") }
    }

    /// Minutes before class to remind (0 = at the start time).
    static var minutesBefore: Int {
        get { UserDefaults.standard.object(forKey: "classReminderMinutes") as? Int ?? 1 }
        set { UserDefaults.standard.set(max(0, min(30, newValue)), forKey: "classReminderMinutes") }
    }

    private static let dayCodes = ["Su", "M", "Tu", "W", "Th", "F", "Sa"]

    func start(api: API) {
        self.api = api
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            Task { @MainActor in await ClassReminders.shared.check() }
        }
    }

    private func check() async {
        guard ClassReminders.enabled, let api else { return }
        if Date().timeIntervalSince(fetchedAt) > 3600 {
            if let list = try? await api.ok("GET", "/classes").list {
                classes = list
                fetchedAt = Date()
            }
        }
        let now = Date()
        let cal = Calendar.current
        let code = ClassReminders.dayCodes[cal.component(.weekday, from: now) - 1]
        let minuteNow = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let day = ISO8601DateFormatter.string(from: now, timeZone: .current, formatOptions: [.withFullDate])
        for c in classes {
            guard (c["archived"] as? Bool) != true,
                  let id = c["id"] as? String,
                  let start = ClassReminders.minutes(c["start_time"] as? String) else { continue }
            let days = (c["meeting_days"] as? String ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard days.contains(code) else { continue }
            let at = start - ClassReminders.minutesBefore
            guard minuteNow >= at, minuteNow <= at + 2 else { continue }
            let key = "\(id)-\(day)"
            guard !fired.contains(key) else { continue }
            fired.insert(key)
            if AppModel.shared.recorder.state != .idle { continue }
            let name = c["name"] as? String ?? "Class"
            let content = UNMutableNotificationContent()
            content.title = ClassReminders.minutesBefore == 0 ? "\(name) is starting" : "\(name) starts in \(ClassReminders.minutesBefore) min"
            content.body = [c["room"] as? String, c["location"] as? String].compactMap { $0 }.filter { !$0.isEmpty }
                .joined(separator: " · ")
            content.categoryIdentifier = Notifier.classCategory
            content.sound = .default
            content.userInfo = ["path": "/classes/\(id)", "recordPath": "/record?class=\(id)"]
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: key, content: content, trigger: nil))
        }
    }

    static func minutes(_ hhmm: String?) -> Int? {
        guard let s = hhmm, !s.isEmpty else { return nil }
        let bits = s.split(separator: ":").compactMap { Int($0) }
        guard let h = bits.first else { return nil }
        return h * 60 + (bits.count > 1 ? bits[1] : 0)
    }
}
