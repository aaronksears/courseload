import Foundation
import SwiftUI
import UIKit

/// A color palette, the same five colors the web app's Appearance settings use
/// (frontend/src/lib/theme.jsx). Everything else (lines, washes, text on the
/// accent) is derived from them the same way the web derives its CSS variables.
struct Palette: Codable, Identifiable, Hashable {
    struct Colors: Codable, Hashable {
        var paper: String
        var surface: String
        var ink: String
        var accent: String
        var bloom: String
    }

    var id: String
    var name: String
    var colors: Colors

    static let presets: [Palette] = [
        Palette(id: "sage", name: "Sage & rose", colors: .init(paper: "#F1EEE6", surface: "#FBFAF6", ink: "#2C3328", accent: "#56633A", bloom: "#C98E82")),
        Palette(id: "terracotta", name: "Terracotta", colors: .init(paper: "#F6EFE4", surface: "#FFFBF5", ink: "#3A2E28", accent: "#A84F2E", bloom: "#7E8F6E")),
        Palette(id: "lagoon", name: "Lagoon", colors: .init(paper: "#ECEFEA", surface: "#F9FAF7", ink: "#22302F", accent: "#2D6E6A", bloom: "#D08A4E")),
        Palette(id: "marigold", name: "Marigold", colors: .init(paper: "#F7F0DE", surface: "#FFFAEE", ink: "#3B3022", accent: "#B7791F", bloom: "#8C5A7A")),
        Palette(id: "lavender", name: "Lavender field", colors: .init(paper: "#EFEDF3", surface: "#FAF9FC", ink: "#2E2A38", accent: "#6B5B95", bloom: "#C9A66B")),
        Palette(id: "rose", name: "Rose quartz", colors: .init(paper: "#F6ECEB", surface: "#FFF9F8", ink: "#3A2A2C", accent: "#A44C66", bloom: "#5F877C")),
        Palette(id: "sky", name: "Clear sky", colors: .init(paper: "#EAF0F5", surface: "#F8FBFD", ink: "#23303D", accent: "#2D6296", bloom: "#C97B4E")),
        Palette(id: "mint", name: "Fresh mint", colors: .init(paper: "#E8F1EB", surface: "#F7FBF8", ink: "#21312A", accent: "#2B7450", bloom: "#C06684")),
        Palette(id: "citrus", name: "Citrus grove", colors: .init(paper: "#F4F2E2", surface: "#FDFCF3", ink: "#2F3122", accent: "#677719", bloom: "#C9692F")),
        Palette(id: "paperink", name: "Paper & ink", colors: .init(paper: "#F2F0EC", surface: "#FCFBF9", ink: "#26272A", accent: "#33507A", bloom: "#B8864A")),
        Palette(id: "dusk", name: "Plum dusk", colors: .init(paper: "#231C22", surface: "#2E252C", ink: "#F1E7E3", accent: "#D9A07E", bloom: "#9FB08A")),
        Palette(id: "forest", name: "Night forest", colors: .init(paper: "#1B221E", surface: "#242D28", ink: "#E8ECE3", accent: "#A8C58A", bloom: "#D98F6B")),
        Palette(id: "midnight", name: "Midnight blue", colors: .init(paper: "#161B26", surface: "#1F2533", ink: "#E6E9F1", accent: "#8FB4EA", bloom: "#E5B06A")),
        Palette(id: "espresso", name: "Espresso", colors: .init(paper: "#1E1814", surface: "#29211C", ink: "#F1E7DB", accent: "#DDA85E", bloom: "#93B3A5")),
        Palette(id: "deepsea", name: "Deep sea", colors: .init(paper: "#122020", surface: "#1A2B2A", ink: "#DCEBE7", accent: "#6CC6B5", bloom: "#E5937D")),
        Palette(id: "ember", name: "Ember", colors: .init(paper: "#1B1A19", surface: "#262423", ink: "#EEE9E4", accent: "#F5A47C", bloom: "#B5A7DC")),
        Palette(id: "twilight", name: "Violet hour", colors: .init(paper: "#1B1926", surface: "#252232", ink: "#ECE8F5", accent: "#B9A4EC", bloom: "#E8B57C")),
        Palette(id: "graphite", name: "Graphite", colors: .init(paper: "#17181A", surface: "#212225", ink: "#E8E9EB", accent: "#9DC3DC", bloom: "#DDA3B6")),
    ]

    static let defaultLight = presets.first { $0.id == "sage" }!
    static let defaultDark = presets.first { $0.id == "forest" }!

    var isDark: Bool { RGB(colors.paper).luminance < 0.2 }

    /// Every color the screens use, worked out from the five.
    var tokens: Tokens { Tokens(self) }

    struct Tokens {
        let paper, surface, ink, line, wash, accent, accentInk, bloom, danger, success, shadow: UIColor
        var muted: UIColor

        init(_ p: Palette) {
            let paper = RGB(p.colors.paper), surface = RGB(p.colors.surface), ink = RGB(p.colors.ink)
            let accent = RGB(p.colors.accent), bloom = RGB(p.colors.bloom)
            let dark = paper.luminance < 0.2
            // Text on the accent: whichever of surface or ink stands out more.
            let accentInk = abs(accent.luminance - surface.luminance) > abs(accent.luminance - ink.luminance) ? surface : ink
            self.paper = paper.ui
            self.surface = surface.ui
            self.ink = ink.ui
            self.line = paper.mix(ink, dark ? 0.2 : 0.13).ui
            self.wash = paper.mix(ink, dark ? 0.1 : 0.05).ui
            self.accent = accent.ui
            self.accentInk = accentInk.ui
            self.bloom = bloom.ui
            self.danger = dark ? RGB(0xE88070).ui : RGB(0xA94A3C).ui
            self.success = dark ? RGB(0x9FBE80).ui : RGB(0x56703A).ui
            self.shadow = dark ? UIColor.black : ink.mix(paper, 0.25).ui
            // The web's text-ink/60 on paper, as a solid color so it stays readable on any card.
            self.muted = ink.mix(paper, dark ? 0.38 : 0.4).ui
        }
    }
}

/// Which palettes the app uses: one for the phone's light appearance, one for dark,
/// and whether to follow the phone or stay in one. Kept in the App Group so the
/// widgets and Live Activity can match.
enum PaletteStore {
    enum Mode: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        @MainActor var label: String {
            switch self {
            case .system: return "Match \(Device.name)"
            case .light: return "Always light"
            case .dark: return "Always dark"
            }
        }
    }

    private static var d: UserDefaults { AppGroup.defaults }

    /// Your own palettes from the web app (GET /api/preferences/palettes).
    static var custom: [Palette] {
        get { SharedStore.load([Palette].self, key: "customPalettes") ?? [] }
        set { SharedStore.save(newValue, as: "customPalettes"); reload() }
    }

    static var all: [Palette] { Palette.presets + custom }
    static var lightChoices: [Palette] { all.filter { !$0.isDark } }
    static var darkChoices: [Palette] { all.filter(\.isDark) }

    static var lightId: String {
        get { d.string(forKey: "paletteLight") ?? Palette.defaultLight.id }
        set { d.set(newValue, forKey: "paletteLight"); reload() }
    }
    static var darkId: String {
        get { d.string(forKey: "paletteDark") ?? Palette.defaultDark.id }
        set { d.set(newValue, forKey: "paletteDark"); reload() }
    }
    static var mode: Mode {
        get { Mode(rawValue: d.string(forKey: "paletteMode") ?? "") ?? .system }
        set { d.set(newValue.rawValue, forKey: "paletteMode") }
    }

    /// Resolved once and kept, since every color on screen asks for it.
    private static var cache: (light: Palette.Tokens, dark: Palette.Tokens)?
    private static let lock = NSLock()

    /// The Liquid Glass style's colors, while the phone uses that style. They stand in for the palettes everywhere, widgets too.
    struct GlassPair: Codable, Equatable { var light, dark: Palette }
    private static var glassPair: GlassPair? = SharedStore.load(GlassPair.self, key: "glassColors")
    static var isGlass: Bool { lock.lock(); defer { lock.unlock() }; return glassPair != nil }
    static func setGlass(_ p: GlassPair?) -> Bool {
        lock.lock(); let same = glassPair == p; glassPair = p; cache = nil; lock.unlock()
        if !same { if let p { SharedStore.save(p, as: "glassColors") } else { AppGroup.defaults.removeObject(forKey: "glassColors") } }
        return !same
    }

    static func reload() {
        // A widget's process can outlive a change made in the app, so the style is read again too.
        let g = SharedStore.load(GlassPair.self, key: "glassColors")
        lock.lock(); cache = nil; glassPair = g; lock.unlock()
    }

    static func tokens(dark: Bool) -> Palette.Tokens {
        lock.lock(); defer { lock.unlock() }
        if cache == nil, let g = glassPair {
            var light = g.light.tokens, dark = g.dark.tokens
            light.muted = RGB(0x4A4E66).ui; dark.muted = RGB(0xB6BAD0).ui
            cache = (light, dark)
        }
        if cache == nil {
            let palettes = all
            let light = palettes.first { $0.id == lightId && !$0.isDark } ?? Palette.defaultLight
            let darkP = palettes.first { $0.id == darkId && $0.isDark } ?? Palette.defaultDark
            cache = (light.tokens, darkP.tokens)
        }
        return dark ? cache!.dark : cache!.light
    }

    static func palette(dark: Bool) -> Palette {
        let id = dark ? darkId : lightId
        return all.first { $0.id == id && $0.isDark == dark } ?? (dark ? Palette.defaultDark : Palette.defaultLight)
    }
}

/// A color as 0...255 channels, with the web app's mixing and luminance math.
struct RGB {
    var r, g, b: Double

    init(_ hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let v = UInt32(s, radix: 16) ?? 0x808080
        self.init(v)
    }

    init(_ v: UInt32) {
        r = Double((v >> 16) & 0xFF); g = Double((v >> 8) & 0xFF); b = Double(v & 0xFF)
    }

    init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    func mix(_ o: RGB, _ t: Double) -> RGB {
        RGB(r: (r + (o.r - r) * t).rounded(), g: (g + (o.g - g) * t).rounded(), b: (b + (o.b - b) * t).rounded())
    }

    var luminance: Double {
        func f(_ c: Double) -> Double {
            let c = c / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
    }

    var ui: UIColor { UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
}
