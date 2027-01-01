import AppKit

/// The Dock icon goes with the style. While CourseLoad is closed, DockTile/DockTile.m does the same: keep the two rules the same.
/// The installed app's own icon never changes. Editing the app would break its signature, and the Mac could go back to
/// showing a blank icon on notifications.
@MainActor
enum DockIcon {
    private static var watching = false
    static func match() {
        NSApp.applicationIconImage = DesignSwitch.current == .b ? Bundle.main.image(forResource: dark ? "GlassIcon-Dark" : "GlassIcon") : nil
        let c = DistributedNotificationCenter.default()
        c.postNotificationName(.init("app.courseload.mac.style"), object: nil, userInfo: nil, deliverImmediately: true)
        guard !watching else { return }
        watching = true
        for n in ["AppleInterfaceThemeChangedNotification", "AppleIconAppearanceThemeChangedNotification"] {
            c.addObserver(forName: .init(n), object: nil, queue: .main) { _ in MainActor.assumeIsolated { match() } }
        }
    }
    /// As chosen in System Settings > Appearance, where icons can stay light in dark mode.
    private static var dark: Bool {
        let d = UserDefaults.standard, icons = d.string(forKey: "AppleIconAppearanceTheme") ?? ""
        return icons.hasSuffix("Dark") || icons.hasSuffix("Automatic") && d.string(forKey: "AppleInterfaceStyle") == "Dark"
    }
}
