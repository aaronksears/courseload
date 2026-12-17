import SwiftUI

/// CourseLoad's default "Sage & rose" colors, to match the web app.
enum Theme {
    static let paper = Color(red: 241 / 255, green: 238 / 255, blue: 230 / 255)
    static let surface = Color(red: 251 / 255, green: 250 / 255, blue: 246 / 255)
    static let ink = Color(red: 44 / 255, green: 51 / 255, blue: 40 / 255)
    static let line = Color(red: 220 / 255, green: 216 / 255, blue: 203 / 255)
    static let accent = Color(red: 86 / 255, green: 99 / 255, blue: 58 / 255)
    static let bloom = Color(red: 201 / 255, green: 142 / 255, blue: 130 / 255)
    static let danger = Color(red: 169 / 255, green: 74 / 255, blue: 60 / 255)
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
