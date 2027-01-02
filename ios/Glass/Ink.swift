import SwiftUI

// Design B's colors ("Soft ink"). They belong to B alone: design A's palettes aren't used here.

enum Ink {
    static let ink = Color(0x20233A, 0xECEDF6)
    /// A little stronger over the seasonal backgrounds, which aren't as pale.
    static var quiet: Color { let q = Look.shared.backdrop.sky == nil ? soft : firm; return Color(q.light, q.dark) }
    static let soft = (light: UInt32(0x4A4E66), dark: UInt32(0xB6BAD0)), firm = (light: UInt32(0x363A52), dark: UInt32(0xCDD0E0))
    /// From the palette you picked (Look.swift).
    static var accent: Color { Look.shared.accent }
    static let onAccent = Color(0xFFFFFF, 0x15183A)
    /// Behind groups of rows, behind one row, and behind text you read or write.
    static var sheet: Color { Look.shared.backdrop.strong ? Color(0xFFFFFF, dim(0x16151C)).opacity(0.8) : Color(0xFFFFFF, 0x191B28).opacity(0.62) }
    static var row: Color { Color(0xFFFFFF, dim(0x262938, 0.24)).opacity(0.95) }
    static var page: Color { Color(0xFFFFFF, dim(0x1B1D2A, 0.08)).opacity(0.93) }
    /// Over a seasonal background, dark sheets are a deep shade of its own color.
    static func dim(_ usual: UInt32, _ up: Double = 0) -> UInt32 { Look.shared.backdrop.sky.map { Shade.mix($0.deep, $0.lift, up) } ?? usual }
    /// Overdue, and things that went wrong.
    static let late = Color(0xA62F2B, 0xFF9C92)
    static let line = Color(0x20233A, 0xFFFFFF).opacity(0.08)
    /// Behind quiet text that sits on glass, so it reads over any part of the background.
    static var under: Color { Color(0xFFFFFF, dim(0x1F2130, 0.06)).opacity(Look.shared.backdrop.strong ? 0.8 : 0.6) }

    /// Small text in the sidebar, which stays clear glass: full strength over the film backgrounds.
    static var side: Color { Look.shared.backdrop.strong ? ink : quiet }
    /// Behind glass buttons and bars, only over the strong film backgrounds, where glass alone lets too much color through to read on.
    static var veil: Color { Color(0xFFFFFF, dim(0x16151C)).opacity(Look.shared.backdrop.strong ? 0.55 : 0) }

    /// A class's color for rings, dots and bars. In the dark, deep colors are lightened until they show on a row (3 to 1).
    static func tint(_ hex: String?) -> Color {
        guard let hex, let v = UInt32(hex.trimmingCharacters(in: ["#", " "]), radix: 16), hex.count >= 6 else { return hex == nil ? accent : Color(hex: hex) }
        return Color(v, lifted(v))
    }
    static func lifted(_ c: UInt32) -> UInt32 {
        func light(_ v: UInt32) -> Double {
            func f(_ v: UInt32) -> Double { let x = Double(v & 255) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(v >> 16) + 0.7152 * f(v >> 8) + 0.0722 * f(v)
        }
        for step in 0...25 {
            func part(_ s: UInt32) -> UInt32 { let v = Double(c >> s & 255); return UInt32((v + (255 - v) * Double(step) * 0.04).rounded()) << s }
            let new = part(16) | part(8) | part(0)
            if (light(new) + 0.05) / (light(0x262938) + 0.05) >= 3.1 { return new }
        }
        return 0xFFFFFF
    }
}

enum TimeOfDay: Equatable {
    case morning, afternoon, evening, night
    init(hour: Int) { switch hour { case 5..<12: self = .morning; case 12..<17: self = .afternoon; case 17..<21: self = .evening; default: self = .night } }
}

/// The background's paper and its five shapes, and the stronger colors of the film backgrounds.
struct Inks: Hashable {
    var paper: UInt32, shapes: [UInt32]
    /// Paper, halo, line, deep, ember, hot, core, far.
    var film: [UInt32] = [], dark = false

    static func make(dark: Bool, time: TimeOfDay, classColor: String? = nil, palette: GlassPalette = .ink) -> Inks {
        var inks = pick(dark: dark, time: time, classColor: classColor, palette: palette)
        inks.shapes = inks.shapes.map { readable($0, dark: dark) }
        inks.film = Shade.film(palette, dark: dark, classColor: classColor); inks.dark = dark
        return inks
    }

    /// Part of the way to other colors.
    func mixed(_ o: Inks, _ t: Double) -> Inks {
        func mix(_ a: UInt32, _ b: UInt32) -> UInt32 { [16, 8, 0].reduce(0) { r, s in let x = Double(a >> s & 255), y = Double(b >> s & 255); return r | UInt32((x + (y - x) * t).rounded()) << s } }
        guard shapes.count == o.shapes.count, film.count == o.film.count else { return o }
        return Inks(paper: mix(paper, o.paper), shapes: zip(shapes, o.shapes).map(mix), film: zip(film, o.film).map(mix), dark: o.dark)
    }

    /// Moves a shape toward white (or black, in dark mode) just until the quietest text reads
    /// on it at 4.5 to 1. Most colors are already there and don't change.
    static func readable(_ c: UInt32, dark: Bool) -> UInt32 {
        func light(_ v: UInt32) -> Double {
            func f(_ v: UInt32) -> Double { let x = Double(v & 255) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(v >> 16) + 0.7152 * f(v >> 8) + 0.0722 * f(v)
        }
        let text = light(dark ? 0xB6BAD0 : 0x4A4E66), end: Double = dark ? 0 : 255
        for step in 0...25 {
            let t = Double(step) * 0.04
            func part(_ s: UInt32) -> UInt32 { let v = Double(c >> s & 255); return UInt32((v + (end - v) * t).rounded()) << s }
            let new = part(16) | part(8) | part(0), a = light(new)
            if (max(a, text) + 0.05) / (min(a, text) + 0.05) >= 4.55 { return new }
        }
        return dark ? 0 : 0xFFFFFF
    }

    /// One shape's color with the Color slider applied, still readable.
    func shown(_ i: Int, _ t: Tune) -> UInt32 {
        let c = shapes[i], up = (t.color - 0.5) * 2
        if abs(up) < 0.01 { return c }
        if up < 0 { return Self.readable(Shade.mix(c, paper, -up * 0.75), dark: dark) }
        let e = Shade.evenly(c); return Self.readable(Shade.even(e.l, e.c * (1 + up * 0.7), e.h), dark: dark)
    }

    private static func pick(dark: Bool, time: TimeOfDay, classColor: String?, palette: GlassPalette) -> Inks {
        // A class tints two of the five shapes. All five at once made opening one feel like another app.
        if let hex = classColor {
            var inks = pick(dark: dark, time: time, classColor: nil, palette: palette)
            let own = family(hex, dark: dark); inks.shapes[1] = own[0]; inks.shapes[4] = own[1]
            return inks
        }
        if palette.id != "ink" { return Shade.inks(palette, dark: dark, time: time) }
        switch (dark, time) {
        case (false, .morning): return Inks(paper: 0xF7F6F6, shapes: [0xBAD3F8, 0xFBC8B0, 0xFCE497, 0xB6E3CC, 0xD9C6F3])
        case (false, .afternoon): return Inks(paper: 0xF4F5F9, shapes: [0xA9C6F7, 0xF9B9AE, 0xFBDD80, 0xA0DCC0, 0xC9B2F2])
        case (false, .evening): return Inks(paper: 0xF7F3F6, shapes: [0xB9B8F3, 0xF7AE9F, 0xF9CB86, 0xE6B2CF, 0xC5ABEE])
        case (false, .night): return Inks(paper: 0xEEF0F7, shapes: [0xA3B4EC, 0xCDB6E6, 0xBFD0EE, 0xA9D2DA, 0xB6AEEB])
        case (true, .morning): return Inks(paper: 0x15161F, shapes: [0x2C4F8C, 0x84473F, 0x5E4660, 0x2A6454, 0x4E3F86])
        case (true, .afternoon): return Inks(paper: 0x14151F, shapes: [0x29488A, 0x7F3E44, 0x563A66, 0x235C4C, 0x483882])
        case (true, .evening): return Inks(paper: 0x15131E, shapes: [0x38397F, 0x823D42, 0x70394E, 0x69365A, 0x4B3580])
        case (true, .night): return Inks(paper: 0x10121B, shapes: [0x22376E, 0x40306A, 0x24405F, 0x1C4A52, 0x352F70])
        }
    }

    /// A class color and its neighbors on the color wheel, at a strength that suits the
    /// background whatever color was picked. A gray class stays gray.
    static func family(_ hex: String, dark: Bool) -> [UInt32] {
        let c = NativeColor(Ink.tint(hex)).srgb ?? .gray
        let gray = c.saturationComponent < 0.12, own = c.hueComponent
        var hues = [0.0, 0.05, -0.055, 0.025, -0.03].map { (own + $0 + 1).truncatingRemainder(dividingBy: 1) }
        // Dark orange and yellow turn to brown, so in dark mode warm classes glow wine and
        // violet instead, and yellow ones keep a little of their own color.
        if dark, own < 0.07 || own > 0.95 { hues = [0.95, 0.75, 0.9, 0.98, 0.71] } else if dark, own < 0.2 { hues = [0.11, 0.83, 0.93, 0.72, 0.88] }
        return hues.enumerated().map { i, h in
                        let s = gray ? 0.05 : dark ? 0.54 : 0.25, b = dark ? [0.42, 0.37, 0.39, 0.35, 0.40][i] : [0.97, 0.96, 0.95, 0.98, 0.94][i]
            let n = NativeColor.hsb(h, s, b)
            func part(_ v: CGFloat) -> UInt32 { UInt32((v * 255).rounded()) }
            return part(n.redComponent) << 16 | part(n.greenComponent) << 8 | part(n.blueComponent)
        }
    }
}
