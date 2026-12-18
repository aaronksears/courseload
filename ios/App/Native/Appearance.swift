import SwiftUI
import WidgetKit

/// The look the app is in: which palette for light and dark, whether to follow the
/// phone, and the display font. Changing any of them redraws every screen.
@MainActor
final class Appearance: ObservableObject {
    static let shared = Appearance()

    /// Bumped on every change; the root view uses it to redraw with the new colors.
    @Published private(set) var version = 0
    @Published var mode: PaletteStore.Mode = PaletteStore.mode {
        didSet { PaletteStore.mode = mode; changed() }
    }
    @Published var lightId: String = PaletteStore.lightId {
        didSet { PaletteStore.lightId = lightId; changed() }
    }
    @Published var darkId: String = PaletteStore.darkId {
        didSet { PaletteStore.darkId = darkId; changed() }
    }
    @Published var font: DisplayFont = DisplayFont.current {
        didSet { DisplayFont.current = font; changed() }
    }
    @Published private(set) var custom: [Palette] = PaletteStore.custom

    var colorScheme: ColorScheme? {
        switch mode {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private func changed() {
        PaletteStore.reload()
        version += 1
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Brings in the palettes you made on the website.
    func syncCustomPalettes() async {
        struct Out: Decodable { var palettes: [Palette] }
        guard let api = APIClient.shared, let out = try? await api.get("/preferences/palettes", as: Out.self) else { return }
        // A palette someone saved by hand might be missing a color; skip it rather than fail.
        let good = out.palettes.filter { !$0.colors.paper.isEmpty && !$0.colors.ink.isEmpty }
        guard good != custom else { return }
        PaletteStore.custom = good
        custom = good
        changed()
    }
}
