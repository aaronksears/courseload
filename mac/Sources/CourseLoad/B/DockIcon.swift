import AppKit

/// The Dock icon goes with the style, and with light and dark. While CourseLoad is closed, DockTile/DockTile.m does the same: keep the two rules the same.
/// The installed app's own icon never changes. Editing the app would break its signature, and the Mac could go back to
/// showing a blank icon on notifications.
@MainActor
enum DockIcon {
    private static var watching: [Any] = []
    static func match() {
        NSApp.applicationIconImage = DesignSwitch.current == .b ? Bundle.main.image(forResource: dark ? "GlassIcon-Dark" : "GlassIcon") : nil
        let c = DistributedNotificationCenter.default()
        c.postNotificationName(.init("app.courseload.mac.style"), object: nil, userInfo: nil, deliverImmediately: true)
        guard watching.isEmpty else { return }
        watching = [NSApp.observe(\.effectiveAppearance) { _, _ in DispatchQueue.main.async { match() } },
                    c.addObserver(forName: .init("AppleIconAppearanceThemeChangedNotification"), object: nil, queue: .main) { _ in MainActor.assumeIsolated { match() } }]
    }
    /// The app's own choice first. On Match Mac, dark when the Mac is, or when System Settings asks for dark icons.
    private static var dark: Bool {
        switch LookStore.shared.mode {
        case .light: false
        case .dark: true
        case .auto: NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua || (UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? "").hasSuffix("Dark")
        }
    }
}
