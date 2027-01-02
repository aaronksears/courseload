import SwiftUI

/// One of design B's color sets: the color of buttons and links, and the five shapes behind the glass. Every light and dark
/// version, and each time of day, is worked out from these, so any colors you pick stay gentle and words stay readable.
struct GlassPalette: Codable, Hashable, Identifiable {
    var id: String, name: String, accent: String, shapes: [String]

    /// "Soft ink" is drawn from its own hand-picked colors (Inks.pick); the ones here are for its picture in Settings.
    static let ink = GlassPalette(id: "ink", name: "Soft ink", accent: "#4353C4", shapes: ["#A9C6F7", "#F9B9AE", "#FBDD80", "#A0DCC0", "#C9B2F2"])
    static let builtIn = [
        ink,
        GlassPalette(id: "tide", name: "Tide", accent: "#1F6F8B", shapes: ["#8CC7E8", "#8FDCCF", "#B9D3F5", "#7FC4D6", "#C3E6D8"]),
        GlassPalette(id: "meadow", name: "Meadow", accent: "#3E7347", shapes: ["#A9D8A0", "#F3E08E", "#8FD0B8", "#CFE39A", "#A8D5DE"]),
        GlassPalette(id: "ember", name: "Ember", accent: "#A8483A", shapes: ["#F7B39B", "#F6CF8B", "#EFA5AE", "#F9C3A4", "#D9B3DC"]),
        GlassPalette(id: "orchid", name: "Orchid", accent: "#8A4594", shapes: ["#D8B0EC", "#F3AFCF", "#B7B8F4", "#EBBBE0", "#A9CBF3"]),
        GlassPalette(id: "slate", name: "Slate", accent: "#4B5D75", shapes: ["#C3CDD9", "#D5D3DC", "#B8C8D3", "#D9D8D3", "#C6CADB"]),
        GlassPalette(id: "sunset", name: "Sunset", accent: "#B8401C", shapes: ["#F890C0", "#F7A25C", "#F0A0E4", "#FBC9BC", "#A9AAF0"]),
        GlassPalette(id: "dusk", name: "Dusk", accent: "#5A3FAE", shapes: ["#A58BE6", "#F79A8E", "#FBBB8C", "#E3B4DC", "#9CA6EC"]),
        GlassPalette(id: "lagoon", name: "Lagoon", accent: "#12666C", shapes: ["#8CC4F2", "#8FE0B8", "#7ADCCB", "#BCE6D2", "#93B4EE"]),
        GlassPalette(id: "orchard", name: "Orchard", accent: "#A13A26", shapes: ["#F9B23C", "#F58E74", "#F6D98A", "#F2B79A", "#DB9CC4"]),
        GlassPalette(id: "smoke", name: "Smoke", accent: "#4B5170", shapes: ["#C2C4CE", "#D4CFD8", "#B6BACA", "#DEDDDF", "#C9C6D2"]),
    ]
    /// The palette each seasonal background comes with. It's offered only while that background is on.
    static func matching(_ b: Backdrop) -> GlassPalette? {
        guard let sky = b.sky else { return nil }
        let accent = [.winter: "#3D62A8", .midnight: "#8A6412", .rose: "#B62A58", .clover: "#1F7A45", .blossom: "#7A4FA8", .moonlight: "#B4500F", .harvest: "#A3481A"][b] ?? "#B3263A"
        return GlassPalette(id: b.rawValue, name: b.name, accent: accent, shapes: sky.light.lights.isEmpty ? ["#A9C6F7", "#C9D8F2", "#CFC8E8", "#BFD0EE", "#B3C3DC"] : sky.light.lights.map(Shade.hex))
    }
    /// The color of buttons and links, for light and for dark. The seasonal ones are warm white in the dark, like their lights.
    var accents: (light: UInt32, dark: UInt32) {
        if id == "ink" { return (0x4353C4, 0x9FACFF) }
        let a = Shade.accent(accent); return Backdrop(rawValue: id)?.sky == nil || id == Backdrop.winter.rawValue ? a : (a.light, 0xFBE3C6)
    }
    /// The palettes made for the film backgrounds, light and then dark: paper, halo, line, deep, ember, hot, core, far.
    static let film: [String: [[UInt32]]] = [
        "sunset": [[0xF6EBE6, 0xFBD5D6, 0x4A4DB8, 0x35302F, 0x8A4632, 0xF7842C, 0xF890C0, 0xF08BE0], [0x0D0C10, 0x241425, 0x3A3FAE, 0x0B0A0D, 0x6E2F22, 0xF47A22, 0xEE6F96, 0xA878E0]],
        "dusk": [[0xF1EDF6, 0xE6D3EE, 0x2F3F9E, 0x241D33, 0x6B2C5C, 0xF26F6A, 0xFBA36B, 0xA58BE6], [0x0B0A12, 0x1A1430, 0x2B3C96, 0x09080E, 0x4E1E4E, 0xEE6A62, 0xF99A55, 0x8F86E8]],
        "lagoon": [[0xEEF2EE, 0xD2ECE6, 0x1F4FA8, 0x15242E, 0x14606A, 0x1FAE9E, 0x8FE0B8, 0x8CC4F2], [0x080D10, 0x0C2226, 0x20509E, 0x070B0D, 0x0F4A52, 0x1C9F92, 0x74CFA8, 0x6AA6E0]],
        "orchard": [[0xF5EFE2, 0xF6DDC4, 0x8A2F6A, 0x33232C, 0x8C3A2C, 0xEE5A3C, 0xF9B23C, 0xF6D98A], [0x0F0B0A, 0x2A1418, 0x7C2A62, 0x0C0909, 0x682A20, 0xE4502F, 0xF0A432, 0xD98A5A]],
        "smoke": [[0xF1F0EE, 0xDFE0E6, 0x5A6688, 0x2B2C31, 0x54525A, 0x8E8B94, 0xC2BCC6, 0xD9D6E0], [0x0C0C0E, 0x1A1B20, 0x46506C, 0x0A0A0B, 0x38373D, 0x77747D, 0xA59FAB, 0x8D90A4]],
    ]
}

/// Changing a color without changing how it feels.
enum Shade {
    static func number(_ hex: String) -> UInt32 { UInt32(hex.trimmingCharacters(in: ["#", " "]), radix: 16) ?? 0x7A7F9A }
    static func hex(_ c: UInt32) -> String { String(format: "#%06X", c) }
    static func light(_ v: UInt32) -> Double {
        func f(_ v: UInt32) -> Double { let x = Double(v & 255) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(v >> 16) + 0.7152 * f(v >> 8) + 0.0722 * f(v)
    }
    static func ratio(_ a: UInt32, _ b: UInt32) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func part(_ s: UInt32) -> UInt32 { UInt32((Double(a >> s & 255) * (1 - t) + Double(b >> s & 255) * t).rounded()) << s }
        return part(16) | part(8) | part(0)
    }
    /// Moves a color toward black or white just until it reads on everything in `on`.
    static func until(_ c: UInt32, toward end: UInt32, on: [UInt32], _ least: Double) -> UInt32 {
        for i in 0...50 { let n = mix(c, end, Double(i) * 0.02); if on.allSatisfy({ ratio(n, $0) >= least }) { return n } }
        return end
    }
    static func hsb(_ c: UInt32) -> (h: Double, s: Double, b: Double) {
        let n = NativeColor(hex: c); return (Double(n.hueComponent), Double(n.saturationComponent), Double(n.brightnessComponent))
    }
    static func from(_ h: Double, _ s: Double, _ b: Double) -> UInt32 {
        let n = NativeColor.hsb((h + 2).truncatingRemainder(dividingBy: 1), s, b)
        func part(_ v: CGFloat) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }
        return part(n.redComponent) << 16 | part(n.greenComponent) << 8 | part(n.blueComponent)
    }

    /// The picker's colors, spaced the way eyes see them (OKLCH), so no hue shouts louder than the others.
    /// `l` is how light, 0 to 1, `c` how strong, `h` the hue as a turn. Too strong for a screen, it's weakened until it fits.
    static func even(_ l: Double, _ c: Double, _ h: Double) -> UInt32 {
        func rgb(_ c: Double) -> [Double] {
            let a = c * cos(h * 2 * .pi), b = c * sin(h * 2 * .pi)
            let x = pow(l + 0.3963377774 * a + 0.2158037573 * b, 3), y = pow(l - 0.1055613458 * a - 0.0638541728 * b, 3), z = pow(l - 0.0894841775 * a - 1.2914855480 * b, 3)
            return [4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z, -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z, -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z]
        }
        func fits(_ v: [Double]) -> Bool { v.allSatisfy { $0 >= -0.0005 && $0 <= 1.0005 } }
        var v = rgb(c)
        if !fits(v) { var lo = 0.0, hi = c; for _ in 0..<12 { let m = (lo + hi) / 2; if fits(rgb(m)) { lo = m } else { hi = m } }; v = rgb(lo) }
        return v.reduce(0) { n, x in let g = min(1, max(0, x)), s = g <= 0.0031308 ? 12.92 * g : 1.055 * pow(g, 1 / 2.4) - 0.055; return n << 8 | UInt32((s * 255).rounded()) }
    }
    static func evenly(_ n: UInt32) -> (l: Double, c: Double, h: Double) {
        func f(_ v: UInt32) -> Double { let x = Double(v & 255) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let r = f(n >> 16), g = f(n >> 8), b = f(n)
        let x = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), y = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b), z = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let a = 1.9779984951 * x - 2.4285922050 * y + 0.4505937099 * z, k = 0.0259040371 * x + 0.7827717662 * y - 0.8086757660 * z
        let h = atan2(k, a) / (2 * .pi)
        return (0.2104542553 * x + 0.7936177850 * y - 0.0040720468 * z, hypot(a, k), h < 0 ? h + 1 : h)
    }

    /// A class's icon: a pale tile with its icon in a deep shade of the same color, or the other way around in the dark.
    /// Lighter and darker colors stay a little apart, so two greens can still be told from each other.
    static func tile(_ hex: String?, dark: Bool) -> (back: UInt32, mark: UInt32) {
        let c = evenly(number(hex ?? "#7A7F9A")), apart = min(0.03, max(-0.03, (c.l - 0.58) * 0.3))
        return dark ? (even(0.40 + apart, min(0.05, c.c * 0.5), c.h), even(0.88, min(0.055, c.c * 0.55), c.h))
                    : (even(0.845 + apart, min(0.055, c.c * 0.55), c.h), even(0.40, min(0.075, c.c * 0.75), c.h))
    }

    /// A color picked for the icon alone is shown just as it was picked, with the icon in whatever shade of it reads.
    static func tile(own hex: String) -> (back: UInt32, mark: UInt32) {
        let c = number(hex); return (c, until(c, toward: light(c) > 0.18 ? 0x000000 : 0xFFFFFF, on: [c], 4.6))
    }

    /// Buttons and links: dark enough on white, light enough on the dark sheets, whatever was picked.
    static func accent(_ hex: String) -> (light: UInt32, dark: UInt32) {
        let c = number(hex)
        return (until(c, toward: 0x000000, on: [0xFFFFFF, 0xF4F5F9], 5.4), until(c, toward: 0xFFFFFF, on: [0x1F2130, 0x262938], 7))
    }

    /// A selected pill in the dark: as much of the accent as its words can take. The glass over it adds light of its own,
    /// so this aims well past 4.5.
    static func pill(_ accent: UInt32) -> UInt32 {
        let under: UInt32 = 0x262938
        return mix(under, accent, stride(from: 0.4, to: 0.1, by: -0.02).first { ratio(0xECEDF6, mix(under, accent, $0)) >= 7 } ?? 0.1)
    }

    /// The film backgrounds' eight colors. Five palettes have hand-picked ones; the rest get theirs from their own shapes, much
    /// stronger, with a deep version of the button color for the line. A class lends its color to the two brightest.
    static func film(_ p: GlassPalette, dark: Bool, classColor: String? = nil) -> [UInt32] {
        func strong(_ c: UInt32, _ l: Double) -> UInt32 { let e = evenly(c); return even(l, min(0.18, e.c * 2.4), e.h) }
        var out: [UInt32]
        if let own = GlassPalette.film[p.id] { out = own[dark ? 1 : 0] } else {
            let s = (p.shapes + Array(repeating: "#C6CADB", count: 5)).prefix(5).map(number), a = evenly(number(p.accent))
            let line = even(dark ? 0.44 : 0.47, min(0.17, a.c * 1.2), a.h), hot = strong(s[1], dark ? 0.69 : 0.73)
            let paper: UInt32 = dark ? mix(0x0B0B0F, line, 0.04) : mix(0xF6F5F6, s[0], 0.10), deep: UInt32 = dark ? 0x09090D : mix(0x26262C, line, 0.10)
            out = [paper, dark ? mix(paper, line, 0.18) : mix(paper, s[1], 0.55), line, deep, mix(deep, hot, dark ? 0.38 : 0.45), hot, strong(s[4], dark ? 0.73 : 0.80), strong(s[0], dark ? 0.68 : 0.78)]
        }
        if let classColor { let c = strong(number(classColor), dark ? 0.70 : 0.78); out[6] = c; out[7] = mix(out[7], c, 0.6) }
        return out
    }

    /// A palette's shapes at one time of day: paler in the morning, rosier in the evening, bluer and quieter at night.
    static func inks(_ p: GlassPalette, dark: Bool, time: TimeOfDay) -> Inks {
        let shapes = p.shapes.prefix(5).enumerated().map { i, hex -> UInt32 in
            var (h, s, b) = hsb(number(hex))
            if s < 0.03 { s = 0 }
            if dark {
                // Dark yellow and orange turn to brown, so warm shapes glow wine and rose instead.
                if s > 0, (0.03..<0.19).contains(h) { h = 0.97 - (h - 0.03) * 0.6 }
                s = min(0.56, s * 1.7); b = [0.52, 0.46, 0.42, 0.40, 0.48][i]
                if time == .night { b *= 0.8 } else if time == .evening { b *= 0.93 }
            } else {
                s = min(0.44, s) * [.morning: 0.8, .afternoon: 1, .evening: 1, .night: 0.72][time]!; b = max(0.9, b)
            }
            let c = from(h, s, b)
            return s == 0 ? c : time == .evening ? mix(c, dark ? 0x7A3850 : 0xF2AFC0, 0.16) : time == .night ? mix(c, dark ? 0x22376E : 0xAEBBEA, 0.2) : c
        }
        let paper: UInt32 = dark ? (time == .night ? 0x10121B : 0x15161F) : (time == .night ? 0xEEF0F7 : 0xF6F6F8)
        return Inks(paper: mix(paper, shapes.first ?? paper, dark ? 0.06 : 0.08), shapes: shapes)
    }
}

/// The colors design B is using now. Every view that uses one redraws when it changes.
@Observable
final class Look: @unchecked Sendable {
    static let shared = Look()
    private(set) var palette = GlassPalette.ink
    var backdrop = Backdrop.ink
    /// The background's sliders, for light and for dark.
    var tunes = [Tune(), Tune()]
    /// The same for your own picture, which keeps separate ones.
    var ownTunes = [Tune.own, Tune.own]
    var own: Own?
    /// What falls, flies or bursts on the home page (Effect.swift).
    var effect = Effect.none
    func tune(dark: Bool, _ b: Backdrop? = nil) -> Tune { ((b ?? backdrop) == .own ? ownTunes : tunes)[dark ? 1 : 0] }
    func start(_ b: Backdrop) -> Tune { b == .own ? .own : Tune() }
    private(set) var accent = Color(0x4353C4, 0x9FACFF)
    private(set) var pill = Color(native: NativeColor(hex: Shade.pill(0x9FACFF)))

    func use(_ p: GlassPalette) {
        palette = p
        let a = p.accents
        accent = Color(a.light, a.dark); pill = Color(native: NativeColor(hex: Shade.pill(a.dark)))
    }
}
