import SwiftUI
import UIKit

/// CourseLoad's colors, to match the web app: "Sage & rose" in light mode and
/// "Night forest" in dark mode. Each one follows the phone's appearance, so text the
/// system colors (titles, secondary text, fields) always reads against them.
enum Theme {
    static let paper = adaptive(0xF1EEE6, 0x1B221E)
    static let surface = adaptive(0xFBFAF6, 0x242D28)
    static let ink = adaptive(0x2C3328, 0xE8ECE3)
    static let line = adaptive(0xDCD8CB, 0x3E4740)
    static let accent = adaptive(0x56633A, 0xA8C58A)
    /// Text on an accent background.
    static let accentInk = adaptive(0xFBFAF6, 0x1B221E)
    static let bloom = adaptive(0xC98E82, 0xD98F6B)
    static let danger = adaptive(0xA94A3C, 0xE88070)
    /// The record button: the same deep red in both modes, so white text reads on it.
    static let record = Color(hex: "#A94A3C")
    /// Secondary text with enough contrast on paper and surface (the system's is too faint on cream).
    static let muted = adaptive(0x5E6659, 0xA9B2A4)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        func ui(_ v: UInt32) -> UIColor {
            UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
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
