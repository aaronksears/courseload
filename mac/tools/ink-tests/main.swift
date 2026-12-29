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
for d in [false, true] { print(d ? "dark" : "light", "worst:", String(format: "%.2f", worst[d]!), "to 1, with", at[d]!) }
let ok = worst.values.allSatisfy { $0 >= 4.5 }
print(ok ? "All passed (\(n) pairs, 4.5 to 1 or better)" : "FAILED"); exit(ok ? 0 : 1)
