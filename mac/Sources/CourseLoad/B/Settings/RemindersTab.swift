import SwiftUI
import UserNotifications

struct RemindersTab: View {
    @State private var d: Upcoming?
    @State private var here = MorningDigest.enabled
    @State private var allowed = true
    struct Upcoming: Decodable {
        struct Device: Decodable, Identifiable { let id: String; var label: String }
        struct Digest: Decodable { var date: String, title: String, body: String }
        var enabled: Bool, time: String, timezone: String, devices: [Device], digests: [Digest]
    }
    private static let keys: [(String, String)] = [
        ("Search or go anywhere", "⌘K"), ("Today, Week, Day and the rest", "⌘1 to ⌘6"), ("New assignment", "⇧⌘A"), ("New note", "⌥⌘N"), ("New recording", "⇧⌘N"), ("Mark a moment while recording, from any app", "⌃⌥M"), ("Pause or resume recording, from any app", "⌃⌥P"),
        ("Back and forward", "⌘[ and ⌘]"), ("New tab", "⌘T"), ("New window", "⌘N"), ("Close tab", "⌘W"), ("Next tab", "⌃Tab"), ("Show or hide the sidebar", "⌃⌘S"), ("Bold, italic, highlight in a note", "⌘B, ⌘I, ⌃⌘H"), ("Code and formula in a note", "⌘E and ⇧⌘E"), ("Settings", "⌘,")]

    var body: some View {
        Panel(title: "Morning digest") {
            Say("One notification with what you planned for today, what's due soon, your classes and the next test.")
            if let d {
                SetSwitch("Send a morning digest", on: Binding(get: { d.enabled }, set: { put(["enabled": $0]) }))
                if d.enabled {
                    SetRow(title: "Time", hint: d.timezone.replacingOccurrences(of: "_", with: " ")) { TimePill(time: d.time, name: "Digest time", none: nil) { if !$0.isEmpty { put(["time": $0]) } }.frame(width: 150) }
                    SetSwitch("Show it on this Mac", allowed ? "" : "Notifications are off for CourseLoad. Turn them on in System Settings.", on: Binding(get: { here }, set: { here = $0; MorningDigest.enabled = $0 }))
                    ForEach(d.devices) { v in SetRow(title: v.label, hint: "A web browser") { Button("Stop") { Task { await Settle.run { try await $0.ok("DELETE", "/push/subscriptions/\(v.id)") }; await load() } } } }
                    if let t = d.digests.first {
                        VStack(alignment: .leading, spacing: 4) { Text(t.title).fontWeight(.semibold).foregroundStyle(Ink.ink); Text(t.body).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                            .padding(13).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 11)).accessibilityLabel("The next one: \(t.title). \(t.body)")
                    }
                    HStack(spacing: 10) { Button("Send a Test") { test() }; Spacer() }.padding(.top, 5)
                }
            } else { ProgressView().controlSize(.small) }
        }
        .task { await load(); allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus != .denied }
        Panel(title: "Keyboard shortcuts") {
            ForEach(Self.keys, id: \.0) { k in
                HStack { Text(k.0).foregroundStyle(Ink.ink); Spacer(); Text(k.1).font(.body.weight(.medium)).foregroundStyle(Ink.quiet) }.padding(.horizontal, 13).frame(height: 34).background(Ink.row, in: .rect(cornerRadius: 11))
            }
            SetRow(title: "Change one", hint: "The Mac can change the keys for anything in CourseLoad's menus: Keyboard, Keyboard Shortcuts, App Shortcuts.") { Button("Open Keyboard Settings") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!) } }
        }
    }
    private func load() async { do { d = try await APIClient.shared?.get("/digest/upcoming", query: ["days": "7"], as: Upcoming.self) } catch { Store.shared.say(error.localizedDescription, error: true) } }
    private func put(_ body: [String: Any]) { Task { await Settle.run { try await $0.ok("PUT", "/digest/settings", json: body) }; MorningDigest.shared.refresh(); await load() } }
    private func test() {
        Task { await Settle.run { api in
            var n = try await api.ok("POST", "/digest/test").dict["sent"] as? Int ?? 0
            if here { try await MorningDigest.shared.test(); n += 1 }
            Store.shared.say(n > 0 ? "Sent to \(Settle.many(n, "device"))." : "No device gets the digest yet. Turn it on for this Mac first.", error: n == 0)
        } }
    }
}
