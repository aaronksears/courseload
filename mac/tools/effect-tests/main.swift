import CoreGraphics
import Foundation

var bad = 0, n = 0
func check(_ name: String, _ ok: Bool, _ more: @autoclosure () -> String = "") { n += 1; if !ok { bad += 1; print("FAILED", name, more()) } }
let frame = 1.0 / 60
func fresh(_ e: Effect, w: Double = 1180, h: Double = 800) -> Flurry {
    let f = Flurry(); f.set(area: CGRect(x: 220, y: 0, width: w, height: h)); f.set(e)
    if w > 600 {
        f.place("semester", CGRect(x: 246, y: 20, width: w - 52, height: 54)); f.place("today", CGRect(x: 246, y: 300, width: w - 386, height: 162)); f.place("late", CGRect(x: 246, y: 476, width: w - 386, height: 180)); f.place("schedule", CGRect(x: 246 + w - 372, y: 300, width: 320, height: 300))
    } else { f.place("today", CGRect(x: 236, y: 180, width: w - 32, height: 200)); f.place("late", CGRect(x: 236, y: 400, width: w - 32, height: 160)) }
    return f
}
func run(_ f: Flurry, _ s: Double) { for _ in 0..<Int(s / frame) { f.advance(frame) } }
func drag(_ f: Flurry, _ a: CGPoint, _ b: CGPoint, _ s: Double) { let k = max(1, Int(s / frame)); var was = a; for i in 1...k { let u = Double(i) / Double(k), p = CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u); f.move(p, dx: p.x - was.x, dy: p.y - was.y); was = p; f.advance(frame) } }
func fine(_ f: Flurry) -> Bool {
    f.ledges.allSatisfy { $0.snow.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 400 } } && f.balls.allSatisfy { ($0.x + $0.y + $0.r + $0.vx + $0.vy).isFinite } && f.men.allSatisfy { ($0.x + $0.y).isFinite && !$0.parts.isEmpty && $0.parts.count < 4 }
        && f.litter.allSatisfy { ($0.x + $0.y + $0.a).isFinite } && f.sparks.allSatisfy { ($0.x + $0.y).isFinite } && f.bats.allSatisfy { ($0.x + $0.y).isFinite } && (f.held.map { ($0.x + $0.y + $0.r).isFinite && $0.r <= Flurry.big } ?? true)
}
/// How far the lowest ball of a snowman is from the snow under it.
func gap(_ f: Flurry) -> Double { f.men.filter(\.on.on).map { abs(($0.on.rest($0.x, $0.parts[0].r) ?? .infinity) - $0.y) }.max() ?? 0 }

// Rolling a ball picks up the snow it rolls over, and setting three down makes a snowman.
do {
    let f = fresh(.snow); run(f, 1)
    check("it starts with one snowman", f.men.count == 1)
    let l = f.ledges[1], before = l.snow.reduce(0, +) * 3
    check("snow can be picked up", f.grab(CGPoint(x: 300, y: l.top(300) + 4)))
    drag(f, CGPoint(x: 300, y: l.y - 6), CGPoint(x: 620, y: l.y - 6), 1.4)
    let r = f.held?.r ?? 0, gone = before - l.snow.reduce(0, +) * 3
    check("a rolled ball grows", r > 14, "\(r)"); check("out of the snow on the card", abs(.pi * (r * r - 49) - gone) < 260, "\(Double.pi * (r * r - 49)) from \(gone)")
    f.drop(); run(f, 1); check("it stays where it's put", f.men.count == 2 && f.balls.isEmpty); check("on the snow", gap(f) < 4, "\(gap(f))")
}
// Rolling along a card with a short one just above it.
do {
    let f = fresh(.snow); f.place("semester", CGRect(x: 246, y: 228, width: 1128, height: 54)); run(f, 1); let l = f.ledges[1]
    f.grab(CGPoint(x: 400, y: l.top(400) + 3)); drag(f, CGPoint(x: 400, y: l.y - 6), CGPoint(x: 800, y: l.y - 6), 1); let r = f.held?.r ?? 0
    check("the ball rolls on its own card", r > 8 && f.held?.over === l, "\(r)")
}
// Snow comes from the sky: deep in the open, a dusting under another card, and never up against the card above.
do {
    let f = fresh(.snow); f.place("semester", CGRect(x: 246, y: 172, width: 1128, height: 92)); f.place("today", CGRect(x: 246, y: 278, width: 794, height: 112)); f.place("late", CGRect(x: 246, y: 404, width: 794, height: 180)); f.place("schedule", CGRect(x: 1054, y: 278, width: 320, height: 300))
    func mid(_ id: String) -> Double { let l = f.ledges.first { $0.id == id }!; return l.snow[20..<(l.snow.count - 20)].reduce(0, +) / Double(l.snow.count - 40) }
    for s in [1.0, 60] {
        run(f, s)
        check("deep snow in the open", mid("semester") > 7, "\(mid("semester"))")
        for id in ["today", "late", "schedule"] { let l = f.ledges.first { $0.id == id }!; check("a dusting under a card", mid(id) > 0.8 && mid(id) < mid("semester") * 0.45, "\(id) \(mid(id))"); check("it stays in the gap", l.snow.max()! < 14 * 0.65, "\(id) \(l.snow.max()!)") }
    }
    let l = f.ledges[1]; f.remove("semester"); run(f, 1); let was = mid("today"); run(f, 20); check("more falls once it's in the open", l.id != "today" || mid("today") > was, "\(was) \(mid("today"))")
}
// Stacking there too, where the snowman is taller than the gap.
do {
    let f = fresh(.snow); f.place("semester", CGRect(x: 246, y: 172, width: 1128, height: 92)); f.place("today", CGRect(x: 246, y: 282, width: 794, height: 112)); run(f, 1); build(f, 560, f.ledges[1], lift: 130)
    check("a snowman can be built under another card", f.men.contains { $0.on === f.ledges[1] && $0.parts.count == 3 }, "\(f.men.map { ($0.on.id, $0.parts.count) })")
}
// Stacking: two more on top, and a fourth is too many. Then a soft throw leaves it standing and a hard one doesn't.
func build(_ f: Flurry, _ x: Double, _ l: Flurry.Ledge, lift: Double = 190) {
    for i in 0..<3 {
        f.grab(CGPoint(x: x + 130, y: l.top(x + 130) + 3)); drag(f, CGPoint(x: x + 130, y: l.y - 6), CGPoint(x: x + 250 - Double(i) * 30, y: l.y - 6), 0.8)
        let p = f.held.map { CGPoint(x: $0.x, y: $0.y) } ?? .zero, high = CGPoint(x: x, y: (f.men.first { abs($0.x - x) < 12 }?.spots().last.map { $0.y - $0.r } ?? l.y) - (i == 0 ? 16 : 9))
        drag(f, p, CGPoint(x: p.x, y: l.y - lift), 0.35); drag(f, CGPoint(x: p.x, y: l.y - lift), CGPoint(x: x, y: l.y - lift), 0.35); drag(f, CGPoint(x: x, y: l.y - lift), high, 0.4); run(f, 0.5); f.drop(); run(f, 1)
    }
}
do {
    for speed in [250.0, 500, 800, 1400] {
        let f = fresh(.snow); run(f, 1); let l = f.ledges[1]; build(f, 560, l)
        guard let m = f.men.first(where: { $0.on === l && $0.parts.count == 3 }) else { check("three balls make a snowman", false, "\(f.men.map(\.parts.count))"); continue }
        let low = m.y; var over = 0.0; for _ in 0..<60 { f.advance(frame); over = max(over, abs(m.y - low)) }; check("it stands still", over < 1.5, "\(over)")
        let b = Flurry.Ball(m.x - 90, m.spots()[1].y, 12); _ = b
        f.grab(CGPoint(x: 900, y: l.top(900) + 3)); drag(f, CGPoint(x: 900, y: l.y - 6), CGPoint(x: 960, y: l.y - 6), 0.5)
        // Carried over and thrown at its middle ball.
        let y = m.spots()[1].y, from = CGPoint(x: m.x + 190, y: y - 2); drag(f, CGPoint(x: 960, y: l.y - 6), CGPoint(x: 960, y: y - 90), 0.4); drag(f, CGPoint(x: 960, y: y - 90), from, 0.4); run(f, 0.3)
        let s = 110 / speed; drag(f, from, CGPoint(x: from.x - 110, y: y - 2), s); f.drop(); run(f, 1.5)
        let stands = f.men.contains { $0 === m }; check("thrown at \(Int(speed))", stands == (speed < 620), stands ? "still stands" : "fell")
        check("nothing floats after \(Int(speed))", gap(f) < 4, "\(gap(f))")
        let steep = l.snow.indices.dropFirst(12).dropLast(12).map { abs(l.snow[$0] - l.snow[$0 - 1]) / 3 }.max() ?? 0; check("drifts stay round", steep < 1, "\(steep)")
    }
}
// Leaves, petals and clovers settle on cards, a sweep clears them, and everything is gone soon after it's turned off.
for e in [Effect.leaves, .petals, .clovers] {
    let f = fresh(e); run(f, 50); let l = f.ledges[1]; let lying = f.litter.count { $0.on === l }
    check("\(e.name) settle", f.litter.count { $0.on != nil } > 5); for _ in 0..<2 { drag(f, CGPoint(x: l.x - 20, y: l.y - 3), CGPoint(x: l.x + l.w + 20, y: l.y - 3), 0.7) }
    check("a sweep clears \(e.name.lowercased())", f.litter.count { $0.on === l } <= max(1, lying / 4), "\(lying) to \(f.litter.count { $0.on === l })")
}
for e in Effect.allCases where e != .none { let f = fresh(e); run(f, 8); check("\(e.name) shows something", !f.empty); f.tap(CGPoint(x: 700, y: 180)); run(f, 0.5); f.set(.none); run(f, 4); check("\(e.name) is gone after it's off", f.empty && f.snowing == 0) }
do {
    let f = fresh(.hearts); run(f, 3); let q = f.litter.first { !f.onCard(CGPoint(x: $0.x, y: $0.y)) && $0.y > 0 && $0.y < 790 }!; let was = f.litter.count; f.tap(CGPoint(x: q.x, y: q.y)); check("a heart bursts", f.litter.count == was + 9)
    let b = fresh(.bats); run(b, 2); check("bats hang up", b.bats.count >= 4 && b.bats.allSatisfy(\.hanging)); let one = b.bats[0]; b.tap(CGPoint(x: one.x, y: one.y + one.r)); check("a tap wakes one", !one.hanging); for c in b.bats { c.wake = 99 }; run(b, 16); check("it comes back", one.hanging)
    let s = fresh(.snow); run(s, 1); check("snow can be touched", s.touch(CGPoint(x: 500, y: s.ledges[1].top(500) + 3)) == .snow); check("the middle of a card can't", s.touch(CGPoint(x: 500, y: 390)) == nil); s.set(.leaves); check("nor can snow that's been turned off", s.touch(CGPoint(x: 500, y: s.ledges[1].top(500) + 3)) == nil)
    // Scrolling, a card that goes away, and one that changes its width.
    let m = s.men[0], off = m.y - m.on.y; s.place("semester", CGRect(x: 246, y: 50, width: 1128, height: 54)); check("a snowman scrolls with its card", abs(m.y - m.on.y - off) < 0.01)
}
// Anything at all, on a wide window and a phone. A fixed time limit keeps this short.
let start = Date(); var plays = 0
while Date().timeIntervalSince(start) < 14 {
    plays += 1
    let phone = plays % 2 == 0, f = fresh(plays % 4 == 3 ? Effect.allCases.randomElement()! : .snow, w: phone ? 402 : 1180, h: phone ? 874 : 800)
    let r = f.area; func spot() -> CGPoint { CGPoint(x: .random(in: r.minX - 20...r.maxX + 20), y: .random(in: 0...r.maxY)) }
    run(f, 0.3)
    for _ in 0..<14 {
        switch Int.random(in: 0..<10) {
        case 0: f.set(Effect.allCases.randomElement()!)
        case 1: f.set(.snow)
        case 2: let d = Double.random(in: -200...200); for l in f.cards { f.place(l.id, CGRect(x: l.x, y: l.y + d, width: l.w, height: l.tall)) }
        case 3: if let l = f.cards.randomElement(), f.cards.count > 1 { f.remove(l.id) }
        case 4: if let l = f.ledges.randomElement() { f.place(l.id, CGRect(x: l.x, y: l.y, width: .random(in: 61...1100), height: 200)) }
        case 5: f.tap(spot())
        default:
            guard let l = f.cards.randomElement() else { break }
            let m = f.men.filter { $0.on.on }.randomElement()?.spots().randomElement(), a = Bool.random() ? CGPoint(x: .random(in: l.x...l.x + l.w), y: l.y) : m.map { CGPoint(x: $0.x, y: $0.y) } ?? CGPoint(x: l.x + 60, y: l.y)
            f.grab(a, near: 16); var at = a; for _ in 0..<Int.random(in: 1...4) { let b = Bool.random() ? spot() : CGPoint(x: .random(in: l.x...l.x + l.w), y: l.y - .random(in: 0...120)); drag(f, at, b, .random(in: 0.03...0.8)); at = b }
            f.drop()
        }
        run(f, .random(in: 0...0.6)); if !fine(f) { break }
    }
    check("nothing breaks", fine(f)); if f.held != nil { f.drop() }
    f.set(.snow); run(f, 4); check("nothing floats", gap(f) < 6, "\(gap(f))"); check("no ball is stuck in the air", f.balls.isEmpty, "\(f.balls.count)"); if bad > 5 { break }
}
do { let f = fresh(.snow, w: 1380, h: 1000); run(f, 1); let t = Date(); run(f, 20); print(String(format: "snow takes %.2f ms a picture", Date().timeIntervalSince(t) / 1200 * 1000)) }
print(bad == 0 ? "All passed (\(n) checks, \(plays) random games)" : "\(bad) FAILED"); exit(bad == 0 ? 0 : 1)
