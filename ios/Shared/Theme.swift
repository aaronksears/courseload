import SwiftUI
import UIKit

/// CourseLoad's colors, to match the web app. They come from the palettes picked
/// in Settings > Appearance (Sage & rose in light mode and Night forest in dark
/// mode until you choose), and follow the phone's appearance so text the system
/// colors (titles, secondary text, fields) always reads against them.
enum Theme {
    static let paper = token(\.paper)
    static let surface = token(\.surface)
    static let ink = token(\.ink)
    static let line = token(\.line)
    /// The faint fill behind segmented controls, chips and empty slots.
    static let wash = token(\.wash)
    static let accent = token(\.accent)
    /// Text on an accent background.
    static let accentInk = token(\.accentInk)
    static let bloom = token(\.bloom)
    static let danger = token(\.danger)
    static let success = token(\.success)
    static let shadow = token(\.shadow)
    /// The record button: the same deep red in both modes, so white text reads on it.
    static let record = Color(hex: "#A94A3C")
    /// Secondary text with enough contrast on paper and surface (the system's is too faint on cream).
    static let muted = token(\.muted)

    static func uiColor(_ key: KeyPath<Palette.Tokens, UIColor>) -> UIColor {
        UIColor { PaletteStore.tokens(dark: $0.userInterfaceStyle == .dark)[keyPath: key] }
    }

    private static func token(_ key: KeyPath<Palette.Tokens, UIColor>) -> Color {
        Color(uiColor: uiColor(key))
    }
}

extension Color {
    init(hex: String?) {
        var s = (hex ?? "").trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else {
            self = Theme.accent
            return
        }
        self = Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// A small bar meter for the microphone level, used in the app and the Live Activity.
struct LevelBars: View {
    var levels: [Double]
    var color: Color = .red
    var spacing: CGFloat = 2

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: spacing) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, l in
                    Capsule()
                        .fill(color.opacity(0.35 + 0.65 * min(1, max(0, l))))
                        .frame(height: max(3, geo.size.height * CGFloat(min(1, max(0.08, l)))))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}
