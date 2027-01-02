import CoreGraphics
import Foundation

/// The seasonal backgrounds: an evening sky (or a pale one, in light mode), two soft glows, and lights far out of focus that
/// slowly brighten and dim. They have colors of their own, so each comes with a palette to match.
struct Sky {
    /// Color, strength, where its middle is, and its size next to the window's longer side.
    struct Glow { var color: UInt32, strength, x, y, size: Double; init(_ c: UInt32, _ s: Double, _ x: Double, _ y: Double, _ r: Double = 0.6) { color = c; strength = s; self.x = x; self.y = y; size = r } }
    struct Half { var top: UInt32, bottom: UInt32, glows: [Glow], lights: [UInt32] }
    var dark: Half, light: Half
    /// The sheets over it in the dark, and the lighter color their rows lean toward.
    var deep: UInt32, lift: UInt32
    func half(_ d: Bool) -> Half { d ? dark : light }

    private static let warm: [UInt32] = [0xFFB454, 0xFFCB7D, 0xFF8F3C, 0xF2544E, 0x3FC58F], paleWarm: [UInt32] = [0xFFC26A, 0xFFD796, 0xFFAE66, 0xF47F76, 0x72C9A3]
    static let all: [Backdrop: Sky] = [
        .winter: Sky(dark: Half(top: 0x151827, bottom: 0x0E121B, glows: [Glow(0x4A3470, 0.33, 0.1, 0.05), Glow(0x1C5270, 0.4, 0.95, 1)], lights: []),
                     light: Half(top: 0xB3C3DC, bottom: 0xDAE3EF, glows: [Glow(0xCFC8E8, 0.4, 0.1, 0), Glow(0xF2F7FF, 0.53, 1, 1)], lights: []), deep: 0x121726, lift: 0x6C7FA8),
        .strings: Sky(dark: Half(top: 0x15233F, bottom: 0x0A1322, glows: [Glow(0x4A3A5E, 0.5, 0.6, -0.05), Glow(0x173F4A, 0.6, 1, 1)], lights: warm),
                      light: Half(top: 0xAFC6DA, bottom: 0xEDF1F3, glows: [Glow(0xFFEFD3, 0.9, 0.6, -0.05), Glow(0xC7DDDA, 0.7, 1, 1)], lights: paleWarm), deep: 0x101C33, lift: 0x6C86C0),
        .village: Sky(dark: Half(top: 0x0A1B30, bottom: 0x0B1826, glows: [Glow(0x6B3D4A, 0.5, 0.5, 1.15), Glow(0x1B3F57, 0.6, 0.9, -0.05)], lights: warm),
                      light: Half(top: 0xA8C3D8, bottom: 0xF3EEE4, glows: [Glow(0xFFE2B0, 0.9, 0.5, 1.1), Glow(0xDCEAF0, 0.8, 0.9, -0.05)], lights: paleWarm), deep: 0x0B1C2D, lift: 0x6489A8),
        .midnight: Sky(dark: Half(top: 0x16183A, bottom: 0x080915, glows: [Glow(0x4B3A7A, 0.55, 0.15, 0, 0.65), Glow(0x7A5A2A, 0.4, 0.9, 0.05, 0.55)], lights: [0xFFD98A, 0xFFE9BE, 0xF5B95A, 0xE9E4FF, 0xC9B4FF]),
                       light: Half(top: 0xC9CBE2, bottom: 0xF6F0E4, glows: [Glow(0xFFEBC0, 0.9, 0.85, 0), Glow(0xD9D2EE, 0.8, 0.1, 0.1)], lights: [0xF3C667, 0xF8DC9B, 0xE9B04C, 0xFFFFFF, 0xC3B2EA]), deep: 0x12142B, lift: 0x7A78B8),
        .rose: Sky(dark: Half(top: 0x54163A, bottom: 0x220A1C, glows: [Glow(0xC03A62, 0.55, 0.85, 0, 0.65), Glow(0x6A2A78, 0.5, 0, 1)], lights: [0xFF6F91, 0xFF9DB0, 0xF2476F, 0xFFC2B5, 0xD96BC0]),
                   light: Half(top: 0xF6C3CC, bottom: 0xFDEFEA, glows: [Glow(0xFFE3D8, 0.9, 0.85, 0), Glow(0xE9B6DC, 0.6, 0, 1)], lights: [0xF58CA4, 0xFBB3C0, 0xEE6C8C, 0xFFD3C4, 0xDE9AD2]), deep: 0x3A1027, lift: 0xC4587E),
        .clover: Sky(dark: Half(top: 0x0D4230, bottom: 0x051A16, glows: [Glow(0x3E8F4A, 0.55, 0.85, -0.05, 0.65), Glow(0x0E5A5C, 0.5, 0, 1)], lights: [0x5FCF7E, 0xA6E07A, 0x2FAE7A, 0xF2D36B, 0xCDEB9A]),
                     light: Half(top: 0xA9DBB4, bottom: 0xF1F7E2, glows: [Glow(0xF7F3BE, 0.9, 0.85, -0.05), Glow(0x8FD0B4, 0.6, 0, 1)], lights: [0x79CF8D, 0xB5E08D, 0x52BD92, 0xF2D67A, 0xD8EDA8]), deep: 0x08291F, lift: 0x4FA36B),
        .blossom: Sky(dark: Half(top: 0x2C2550, bottom: 0x16142A, glows: [Glow(0x8A4A7A, 0.5, 0.85, 0, 0.65), Glow(0x2A6A6E, 0.45, 0, 1)], lights: [0xFFB3CB, 0xFFD0DA, 0xC9B2F2, 0xFFE2A6, 0x9ADCC0]),
                      light: Half(top: 0xCFC6F0, bottom: 0xFFF3E6, glows: [Glow(0xFFD3DE, 0.9, 0.85, 0), Glow(0xBFE9D6, 0.8, 0, 1)], lights: [0xFFB9CE, 0xFFFFFF, 0xCDB9F2, 0xFFE3A3, 0xA5E0C6]), deep: 0x231B3A, lift: 0x9A86C8),
        .summer: Sky(dark: Half(top: 0x0C1536, bottom: 0x131A3A, glows: [Glow(0xB8434A, 0.5, 0.5, 1.2), Glow(0x27489A, 0.5, 0.1, -0.05, 0.65)], lights: [0xFF6B66, 0xFFFFFF, 0x6FA0FF, 0xFFD9A0, 0xFF8F7A]),
                     light: Half(top: 0x9DBBE6, bottom: 0xFBEFE8, glows: [Glow(0xFFC9BE, 0.85, 0.5, 1.15), Glow(0xDCE8FA, 0.8, 0.9, -0.05)], lights: [0xF4837E, 0xFFFFFF, 0x7FA6F0, 0xFFD9A0, 0xF7A293]), deep: 0x0D1938, lift: 0x5F7EC4),
        .moonlight: Sky(dark: Half(top: 0x2A1745, bottom: 0x120A1C, glows: [Glow(0xC4571A, 0.5, 0.5, 1.2), Glow(0x5A3A92, 0.55, 0.84, 0.1, 0.55)], lights: [0xFF8A2A, 0xFFAA4A, 0xFF6A1F, 0xB07AF0, 0xFFC57A]),
                        light: Half(top: 0xB9A6D8, bottom: 0xFBE3CC, glows: [Glow(0xFFB879, 0.8, 0.5, 1.15), Glow(0xE4D8F4, 0.9, 0.84, 0.1, 0.5)], lights: [0xF79A4A, 0xFFBE7A, 0xF28038, 0xB592E6, 0xFFD79E]), deep: 0x1E1230, lift: 0x7D5AA8),
        .harvest: Sky(dark: Half(top: 0x4A2110, bottom: 0x1C0D09, glows: [Glow(0xD9822B, 0.6, 0.88, 0, 0.7), Glow(0x7A2A22, 0.55, 0, 1)], lights: [0xFFB347, 0xFFD07A, 0xF0812E, 0xE2583A, 0xE8C25A]),
                      light: Half(top: 0xF3C88B, bottom: 0xFDF3E0, glows: [Glow(0xFFEBB8, 0.95, 0.88, 0, 0.65), Glow(0xE9A07A, 0.55, 0, 1)], lights: [0xFFBE5C, 0xFFDB94, 0xF3974C, 0xE97F5C, 0xEBCB6C]), deep: 0x33180D, lift: 0xB0693A),
    ]

    /// One light: where it is, its size, how strong, which color, how far out of focus, and how it brightens and dims.
    struct Lamp { var x, y, r, strength: Double, color: Int, blur: Double, pace, start: Double }

    /// Hangs the lights for a window this size. The same size always gets the same ones.
    static func lamps(_ b: Backdrop, _ w: Double, _ h: Double, dark: Bool) -> [Lamp] {
        var seed = 7
        func any() -> Double { seed = seed * 16807 % 2147483647; return Double(seed) / 2147483647 }
        let q = min(w, h) / 800 * (w < 600 ? 1.35 : 1)
        var out: [Lamp] = []
        func add(_ x: Double, _ y: Double, _ r: Double, _ o: Double, _ soft: Bool) {
            let v = any(), c = v < 0.4 ? 0 : v < 0.7 ? 1 : v < 0.8 ? 2 : v < 0.92 ? 3 : 4, pace = 0.25 + any() * 0.5
            out.append(Lamp(x: x, y: y, r: r * q, strength: o * (dark ? 1 : 1.15), color: c, blur: soft ? 0.42 : 0.1, pace: pace, start: any() * 2 * .pi))
        }
        // Lights along the bottom, more of them at the sides.
        func low(_ n: Int, _ k: Double = 1) {
            for _ in 0..<n {
                let v = pow(any(), 2.1), x = any() * w * 1.04 - w * 0.02, edge = abs(x / w - 0.5) * 2, y = h * (1.03 - v * (0.28 + 0.5 * edge * edge)), big = any()
                let r = big < 0.6 ? 6 + any() * 10 : 20 + any() * 26, o = ((big < 0.6 ? 0.55 : 0.2) * (1 - v * 0.6) + any() * 0.08) * k
                add(x, y, r, o, big > 0.6 && any() < 0.5)
            }
        }
        // Light coming from the top right, thinning out across the page.
        func corner(_ n: Int, _ k: Double = 1, _ size: Double = 1) {
            for _ in 0..<n {
                let d = pow(any(), 1.3), a = Double.pi * (0.5 + 0.5 * any()), x = w * 1.02 + cos(a) * d * w * 0.62, y = -h * 0.02 + sin(a) * d * h * 0.95, big = any()
                add(x, y, (big < 0.5 ? 8 + any() * 10 : 22 + any() * 30) * size, (big < 0.5 ? 0.5 : 0.2) * (1 - d * 0.75) * k, big > 0.5 && any() < 0.6)
            }
        }
        switch b {
        case .strings:
            for (x0, y0, x1, y1, sag, r, o, soft, gap) in [(-0.04, 0.02, 0.56, -0.03, 0.15, 26, 0.2, true, 92), (0.5, -0.05, 1.05, 0.1, 0.2, 30, 0.22, true, 104), (-0.03, -0.02, 0.44, -0.02, 0.085, 9, 0.72, false, 46), (0.4, -0.03, 1.03, 0.03, 0.14, 10, 0.75, false, 50)] as [(Double, Double, Double, Double, Double, Double, Double, Bool, Double)] {
                let n = max(5, Int(((x1 - x0) * w / (gap * q)).rounded()))
                for i in 0...n { let u = Double(i) / Double(n); add(w * (x0 + (x1 - x0) * u), h * (y0 + (y1 - y0) * u + sag * 4 * u * (1 - u)), r * (0.85 + any() * 0.3), o, soft) }
            }
        case .village: low(90)
        case .moonlight: low(46, 0.75)
        case .summer: low(44, 0.6)
        case .midnight:
            corner(46, 0.9, 0.8)
            for _ in 0..<70 { let x = any() * w, y = pow(any(), 1.6) * h * 0.8; add(x, y, 1.2 + any() * 2.2, 0.25 + any() * 0.5, false) }
        case .rose: corner(30, 0.85, 1.25)
        case .clover: corner(44, 0.7, 1.15)
        case .blossom: corner(40, dark ? 0.6 : 0.9, 1.2)
        case .harvest: corner(60, 0.9, 1.1)
        default: break
        }
        return out
    }
}
