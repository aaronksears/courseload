import SwiftUI
import WidgetKit

/// Which of the app's two looks this device uses: Classic (App/Native) or Liquid Glass (App/B). Classic until you switch.
@MainActor
final class Style: ObservableObject {
    static let shared = Style()
    static var offered: Bool { if #available(iOS 26.0, *) { return true } else { return false } }
    @Published private var chosen = AppGroup.defaults.bool(forKey: "style.glass")
    var glass: Bool { chosen && Self.offered }
    private var opened: NSObjectProtocol?
    private init() {
        paint()
        // Not when the scene turns active: that comes a moment too early for iOS to allow a new icon.
        opened = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Style.shared.matchIcon() } }
    }
    /// Hands this style's colors to the pages and widgets that ask for the palette, or takes them back.
    func paint(_ on: Bool? = nil) {
        var pair: PaletteStore.GlassPair?
        if on ?? glass {
            _ = LookStore.shared  // reads the chosen palette
            let p = Look.shared.palette, a = p.id == "ink" ? (light: 0x4353C4, dark: 0x9FACFF) : Shade.accent(p.accent), bloom = p.shapes.count > 1 ? p.shapes[1] : p.accent
            pair = .init(light: Palette(id: "glass", name: "", colors: .init(paper: "#F6F6F8", surface: "#FFFFFF", ink: "#20233A", accent: Shade.hex(a.light), bloom: bloom)),
                         dark: Palette(id: "glass", name: "", colors: .init(paper: "#191B28", surface: "#262938", ink: "#ECEDF6", accent: Shade.hex(a.dark), bloom: bloom)))
        }
        if PaletteStore.setGlass(pair) { WidgetCenter.shared.reloadAllTimelines() }
    }
    func use(glass: Bool) {
        guard glass != chosen else { return }
        // Each style has tabs the other doesn't, so both start on their first page.
        Router.shared.sheet = nil; Router.shared.paths = [:]; AppModel.shared.tab = .home
        AppGroup.defaults.set(glass, forKey: "style.glass")
        // The settings sheet closes first: it belongs to the style that's going away.
        Task { try? await Task.sleep(for: .milliseconds(450)); paint(glass && Self.offered); chosen = glass; matchIcon() }
    }
    /// Gives the app this style's icon. iOS only allows it while the app is open, and says so in a message of its own,
    /// so it's asked for only when the icon is wrong.
    func matchIcon() {
        let want = glass ? "GlassIcon" : nil, app = UIApplication.shared
        guard app.supportsAlternateIcons, app.applicationState == .active, app.alternateIconName != want else { return }
        app.setAlternateIconName(want) { if let e = $0 { NSLog("App icon: %@", e.localizedDescription) } }
    }
}

/// The switch, at the top of Settings > Appearance.
struct StyleCard: View {
    @ObservedObject private var style = Style.shared
    var body: some View {
        if Style.offered {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(text: "Style", symbol: "sparkles")
                PillSegmented(selection: Binding(get: { style.glass }, set: { style.use(glass: $0) }), options: [(false, "Classic"), (true, "Liquid Glass")])
            }
            .card(padding: 20)
        }
    }
}
