import Foundation
// Text that sits right on the moving background, in every light, for any class color.
func lum(_ c: UInt32) -> Double {
    func f(_ v: UInt32) -> Double { let x = Double(v & 255) / 255; return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return 0.2126 * f(c >> 16) + 0.7152 * f(c >> 8) + 0.0722 * f(c)
}
func ratio(_ a: UInt32, _ b: UInt32) -> Double { let x = lum(a), y = lum(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
var worst = [true: 99.0, false: 99.0], at = [true: "", false: ""], n = 0
func check(_ inks: Inks, _ dark: Bool, _ name: String) {
    for text in dark ? [0xECEDF6, 0xB6BAD0] as [UInt32] : [0x20233A, 0x4A4E66] {
        for back in inks.shapes + [inks.paper] { n += 1; let r = ratio(text, back); if r < worst[dark]! { worst[dark] = r; at[dark] = name } }
    }
}
for dark in [false, true] {
    for t in [TimeOfDay.morning, .afternoon, .evening, .night] { check(.make(dark: dark, time: t), dark, "\(t)") }
    for r in stride(from: 0, through: 255, by: 51) { for g in stride(from: 0, through: 255, by: 51) { for b in stride(from: 0, through: 255, by: 51) {
        let hex = String(format: "#%02X%02X%02X", r, g, b)
        check(.make(dark: dark, time: .afternoon, classColor: hex), dark, hex)
    } } }
}
// Every palette, and odd ones someone could make: words on the background, and buttons and links on the sheets.
let odd = ["#000000", "#FFFFFF", "#FFFF00", "#00FF00", "#FF0000", "#0000FF", "#808080"].map { GlassPalette(id: $0, name: $0, accent: $0, shapes: Array(repeating: $0, count: 5)) }
var weak = 0
for p in GlassPalette.builtIn + odd {
    for dark in [false, true] { for t in [TimeOfDay.morning, .afternoon, .evening, .night] { for k in [nil, "#B5603E", "#FFFF00"] { check(.make(dark: dark, time: t, classColor: k, palette: p), dark, p.name) } } }
    let a = p.id == "ink" ? (light: 0x4353C4, dark: 0x9FACFF) : Shade.accent(p.accent)
    for (x, y, least) in [(a.light, 0xFFFFFF, 4.5), (a.light, 0xF4F5F9, 4.5), (a.dark, 0x15183A, 4.5), (a.dark, 0x262938, 4.5)] as [(UInt32, UInt32, Double)] { n += 1; if ratio(x, y) < least { weak += 1; print("accent of", p.name, ratio(x, y)) } }
}
// Words on a selected pill, lying on a row, in every palette.
for p in GlassPalette.builtIn + odd {
    let a = p.id == "ink" ? (light: UInt32(0x4353C4), dark: UInt32(0x9FACFF)) : Shade.accent(p.accent)
    let l = Shade.mix(Shade.mix(Shade.mix(0xFFFFFF, 0x20233A, 0.09), 0xFFFFFF, 0.34), a.light, 0.13), d = Shade.pill(a.dark)
    for (x, y) in [(UInt32(0x20233A), l), (0xECEDF6, d)] { n += 1; if ratio(x, y) < 4.5 { weak += 1; print("pill of", p.name, ratio(x, y)) } }
}
// The film backgrounds are too strong for words, so words over them sit on a sheet. Here is every film color under one.
for p in GlassPalette.builtIn + odd { for d in [false, true] { for k in [nil, "#B5603E", "#FFFF00", "#0000FF"] {
    let f = Shade.film(p, dark: d, classColor: k); n += 1; if f.count != 8 { weak += 1; print("film colors of", p.name, f.count) }
    for c in f { n += 1; let on = Shade.mix(c, d ? 0x16151C : 0xFFFFFF, 0.8), r = ratio(d ? 0xB6BAD0 : 0x4A4E66, on); if r < 4.5 { weak += 1; print("sheet over", p.name, d ? "dark" : "light", Shade.hex(c), r) } }
} } }
// The seasonal backgrounds: words right on them where the titles are, on the sheets over every light and glow, and on the rows.
for (b, sky) in Sky.all { for d in [false, true] {
    let h = sky.half(d), quiet = d ? Ink.firm.dark : Ink.firm.light, ink: UInt32 = d ? 0xECEDF6 : 0x20233A, all = [h.top, h.bottom] + h.lights + h.glows.map { Shade.mix(h.top, $0.color, $0.strength) } + h.glows.map { Shade.mix(h.bottom, $0.color, $0.strength) }
    let sheet: UInt32 = d ? sky.deep : 0xFFFFFF, row: UInt32 = d ? Shade.mix(sky.deep, sky.lift, 0.24) : 0xFFFFFF, a = GlassPalette.matching(b)!.accents, accent = d ? a.dark : a.light, late: UInt32 = d ? 0xFF9C92 : 0xA62F2B
    var pairs: [(String, UInt32, UInt32)] = [("quiet", quiet, h.top), ("quiet", quiet, h.bottom), ("title", ink, h.top), ("on accent", d ? 0x15183A : 0xFFFFFF, accent)]
    for c in all {
        let s = Shade.mix(c, sheet, 0.8), r = Shade.mix(s, row, 0.95)
        pairs += [("quiet on a sheet", quiet, s), ("quiet on a row", quiet, r), ("accent on a row", accent, r), ("accent on a sheet", accent, s), ("late on a row", late, r)]
    }
    for (what, x, y) in pairs {
        n += 1; if ratio(x, y) < 4.5 { weak += 1; print(what, "over", b.name, d ? "dark" : "light", Shade.hex(y), String(format: "%.2f", ratio(x, y))) }
    }
} }
for d in [false, true] { print(d ? "dark" : "light", "worst:", String(format: "%.2f", worst[d]!), "to 1, with", at[d]!) }
// A class's icon reads on its tile, whatever color the class is.
for i in stride(from: UInt32(0), through: 0xFFFFFF, by: 65_537 / 3) { for d in [false, true] {
    let t = Shade.tile(Shade.hex(i), dark: d); n += 1
    if ratio(t.back, t.mark) < 4.5 { weak += 1; print("class icon", Shade.hex(i), d ? "dark" : "light", ratio(t.back, t.mark)) }
} 
    let o = Shade.tile(own: Shade.hex(i)); n += 1; if o.back != i || ratio(o.back, o.mark) < 4.5 { weak += 1; print("icon color", Shade.hex(i), ratio(o.back, o.mark)) }
}
// The color picker reads any color back as itself.
for i in stride(from: UInt32(0), through: 0xFFFFFF, by: 65_537 / 3) {
    let c = Shade.evenly(i), b = Shade.even(c.l, c.c, c.h); n += 1
    if [16, 8, 0].contains(where: { abs(Int(i >> $0 & 255) - Int(b >> $0 & 255)) > 1 }) { weak += 1; print("picker changes", Shade.hex(i), "to", Shade.hex(b)) }
}
let ok = weak == 0 && worst.values.allSatisfy { $0 >= 4.5 }
print(ok ? "All passed (\(n) pairs, 4.5 to 1 or better)" : "FAILED"); exit(ok ? 0 : 1)
