import Foundation

// The slow way, as it was before: a formatter for each call.
func slow() -> DateFormatter {
    let f = DateFormatter()
    f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
    return f
}
let f = slow()
var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
var bad = 0
func check(_ name: String, _ ok: Bool) { if !ok { bad += 1; if bad < 12 { print("FAIL", name) } } }

let first = cal.date(from: DateComponents(year: 1999, month: 12, day: 20, hour: 12))!
for i in stride(from: 0, to: 13_500, by: 1) {
    let noon = cal.date(byAdding: .day, value: i, to: first)!, s = f.string(from: noon)
    check("dayString \(s)", ServerDate.dayString(noon) == s)
    check("day \(s)", ServerDate.day(s) == cal.startOfDay(for: noon))
    check("weekday \(s)", Day.weekday(s) == cal.component(.weekday, from: noon) - 1)
    let n = i * 37 % 800 - 400, moved = cal.date(byAdding: .day, value: n, to: noon)!
    check("add \(n) to \(s)", Day.add(n, to: s) == f.string(from: moved))
    check("between \(s)", Day.between(s, Day.add(n, to: s)) == n)
    check("weekStart \(s)", Day.weekStart(s) == f.string(from: cal.date(byAdding: .day, value: 1 - cal.component(.weekday, from: noon), to: noon)!))
}
for s in ["", "soon", "2026-02-30", "2026-13-01", "2026-00-10", "2026-1-5", "2025-02-29"] { check("not a day: \(s)", ServerDate.day(s) == nil && Day.add(1, to: s) == s) }
check("leap day", ServerDate.day("2028-02-29") != nil)
check("with a time after it", ServerDate.dayString(ServerDate.day("2026-12-29T10:00:00")!) == "2026-12-29")
let a = Date(); for i in 0..<20_000 { _ = Day.weekStart(Day.add(i % 300, to: "2026-08-20")) }
let ms = Date().timeIntervalSince(a) * 1000
check("20,000 weeks take \(Int(ms)) ms", ms < 400)
print(CommandLine.arguments.last!, bad == 0 ? "all days match" : "\(bad) wrong", "(\(Int(ms)) ms)")
exit(bad == 0 ? 0 : 1)
