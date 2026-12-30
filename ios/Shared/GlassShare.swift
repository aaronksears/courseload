import SwiftUI

/// What the app leaves in the shared folder for the widgets while the phone uses Liquid Glass: still pictures of the chosen
/// background, and each class's icon with its colors. The widgets can't draw either by themselves.
enum GlassShare {
    struct Tile: Codable, Equatable { var symbol: String, light: [UInt32], dark: [UInt32] }

    /// By class name, which is all some widgets know about a class.
    static var tiles: [String: Tile] {
        get { SharedStore.load([String: Tile].self, key: "glassTiles") ?? [:] }
        set { SharedStore.save(newValue, as: "glassTiles") }
    }

    /// What the saved pictures show, so they're only drawn again when it changes.
    static var drawn: String? {
        get { AppGroup.defaults.string(forKey: "glassStills") }
        set { AppGroup.defaults.set(newValue, forKey: "glassStills") }
    }
    static func file(wide: Bool, dark: Bool) -> URL { AppGroup.folder.appendingPathComponent("glass-\(wide ? "wide" : "square")-\(dark ? "dark" : "light").jpg") }
}
