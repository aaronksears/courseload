import Foundation
import UserNotifications

/// An app installed from Xcode with a free Apple ID stops opening 7 days after Xcode made its
/// signing files. Pressing Run again before then reuses them, so it doesn't add any time.
/// The date is in the provisioning profile Xcode puts in the app, so this reads it
/// and schedules reminders to renew them (ios/renew-install.sh) before then.
enum InstallExpiry {
    static let reminderIds = ["reinstall-day-before", "reinstall-soon"]

    /// Turned off in Settings by people who install with SideStore, which renews by itself.
    static var remindersOn: Bool {
        get { AppGroup.defaults.object(forKey: "reinstallReminders") as? Bool ?? true }
        set { AppGroup.defaults.set(newValue, forKey: "reinstallReminders") }
    }

    /// When this install stops opening, or nil when there's no profile (App Store, simulator).
    static let date: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expiration(inProfile: data)
    }()

    /// The profile is a signed envelope around a plain property list; pull the list out.
    static func expiration(inProfile data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }

    /// A reminder time moved out of the night: 10 PM to 8 AM becomes 8 PM the evening before.
    static func awake(_ d: Date, cal: Calendar = .current) -> Date {
        let hour = cal.component(.hour, from: d)
        guard hour >= 22 || hour < 8 else { return d }
        let day = hour < 8 ? cal.date(byAdding: .day, value: -1, to: d)! : d
        return cal.date(bySettingHour: 20, minute: 0, second: 0, of: day)!
    }

    /// The reminders for an install that ends at `end`: a day before, and a couple of
    /// hours before. Ones already past are left out.
    static func plan(end: Date, now: Date = Date(), cal: Calendar = .current) -> [(id: String, at: Date)] {
        let early = awake(end.addingTimeInterval(-24 * 3600), cal: cal)
        let late = awake(end.addingTimeInterval(-2 * 3600), cal: cal)
        var out = [(id: reminderIds[0], at: early)]
        if late.timeIntervalSince(early) > 3600 { out.append((id: reminderIds[1], at: late)) }
        return out.filter { $0.at > now }
    }

    /// Run whenever the app comes to the front. A new install from Xcode has a new
    /// date, so the old reminders are replaced each time.
    @MainActor static func schedule() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: reminderIds)
        guard remindersOn, let end = date else { return }
        let device = Device.name
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let when = end.formatted(.dateTime.weekday(.wide).hour().minute())
            for r in plan(end: end) {
                let c = UNMutableNotificationContent()
                c.title = "Reinstall CourseLoad"
                c.body = "It stops opening \(when). On the Mac, run ios/renew-install.sh, then plug in your \(device) and press Run in Xcode. Run alone doesn't add time. Nothing on the \(device) is lost."
                c.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: r.at)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                center.add(UNNotificationRequest(identifier: r.id, content: c, trigger: trigger))
            }
        }
    }
}
