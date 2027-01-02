import CoreGraphics
import Foundation

/// What falls, flies or bursts on the home page, over any background.
enum Effect: String, CaseIterable, Identifiable {
    case none, snow, fireworks, hearts, clovers, petals, bats, leaves
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
}

/// Everything an effect keeps track of and how it moves: no views in here, so it can be tested on its own (mac/tools/effect-tests).
/// Places are in the window's points, y running down. Cards tell it where they are; snow and leaves land on them.
final class Flurry {
    static let step = 3.0, big = 34.0, pull = 2100.0, thin = 2.0, sit = 0.82, turn = 2 * Double.pi

    /// The top of one card, and the snow on it, measured every 3 points.
    final class Ledge {
        struct Melt { var from, to, now: [Double], area, middle: Double, t = 0.0, takes: Double }
        let id: String, look: Int
        var x = 0.0, y = 0.0, w = 0.0, tall = 0.0, on = true
        var snow: [Double] = [], goal: [Double] = [], melts: [Melt] = []
        /// What would lie here in the open, and how deep it can get before it reaches the card above.
        private var open: [Double] = [], roof: [CGRect] = [], fresh = true
        private(set) var room: [Double] = []
        init(_ id: String, _ n: Int) { self.id = id; look = n }

        func over(_ p: Double) -> Bool { p > x && p < x + w }
        /// 0 at the very end of the card, 1 once it's past the round corner.
        func ends(_ p: Double) -> Double { Flurry.hold(min(p - x, x + w - p) / 18, 0, 1) }
        func floor(_ p: Double) -> Double { let e = 1 - ends(p); return y + 1.5 + e * e * 8 }
        func column(_ p: Double) -> Int { Int(Flurry.hold(((p - x) / step).rounded(), 0, Double(snow.count - 1))) }
        func deep(_ p: Double) -> Double { snow.isEmpty ? 0 : snow[column(p)] }
        func top(_ p: Double) -> Double { floor(p) - deep(p) }
        /// The columns from a to b, never the two at the ends.
        func columns(_ a: Double, _ b: Double, edge: Int = 1) -> ClosedRange<Int>? {
            let i = max(edge, Int(((a - x) / step).rounded(.up))), j = min(snow.count - 1 - edge, Int(((b - x) / step).rounded(.down))); return i <= j ? i...j : nil
        }
        /// Where a ball comes to rest on the snow, and where it would with the snow pushed aside.
        func rest(_ p: Double, _ r: Double) -> Double? {
            guard let c = columns(p - r * 0.9, p + r * 0.9, edge: 0) else { return nil }
            var low = Double.infinity
            for i in c { let q = x + Double(i) * step; low = min(low, floor(q) - snow[i] - max(0, r * r - (q - p) * (q - p)).squareRoot()) }
            return low + 2
        }
        func bare(_ p: Double, _ r: Double) -> Double { floor(Flurry.hold(p, x, x + w)) - thin - r }

        fileprivate func resize() {
            let n = Int((w / step).rounded()) + 1; guard n != snow.count else { return }
            open = (0..<n).map { i in
                let v = Double(i) / Double(max(1, n - 1)), u = look % 2 == 1 ? 1 - v : v, end = Flurry.hold(Double(min(i, n - 1 - i)) * step / 24, 0, 1)
                return end.squareRoot() * (7 + 9 * pow(1 - u, 1.4) + 3 * sin(u * 8 + 1 + Double(look) * 1.7) + 1.3 * sin(u * 19))
            }
            goal = open; snow = open; room = open.map { _ in .infinity }; roof = []; fresh = true; melts = []
        }
        /// Snow comes from the sky: a card right under another only gets the little that blows in, most of it near the ends.
        fileprivate func shelter(_ all: [Ledge]) {
            let now = all.filter { $0 !== self && $0.y < y - 1 && $0.x < x + w && $0.x + $0.w > x }.map { CGRect(x: ($0.x - x).rounded(), y: ($0.y + $0.tall - y).rounded(), width: $0.w.rounded(), height: 0) }
            guard fresh || now != roof else { return }
            roof = now; let n = open.count
            room = (0..<n).map { i in let p = Double(i) * step; return now.filter { p > $0.minX - 4 && p < $0.maxX + 4 }.map { max(0, -$0.minY) }.min() ?? .infinity }
            var away = [Double](repeating: 0, count: n), d = 0.0
            for i in 0..<n { d = room[i] == .infinity ? 0 : d + step; away[i] = d }
            d = 0
            for i in (0..<n).reversed() { d = room[i] == .infinity ? 0 : d + step; away[i] = min(away[i], d) }
            goal = (0..<n).map { i in
                guard room[i] < .infinity else { return open[i] }
                let k = max(Flurry.hold((room[i] - 20) / 160, 0, 1), 0.2 + 0.45 * exp(-away[i] / 26)); 
                // Always enough to pick up.
                return min(max(open[i] * k, min(open[i], 3.4)), most(i))
            }
            if fresh { snow = goal; fresh = false }
        }
        /// Snow never reaches the card above.
        func most(_ i: Int) -> Double { max(0, room[i] * 0.6) }
        func sheltered(_ p: Double) -> Bool { !room.isEmpty && room[column(p)] < 60 }
    }
    final class Ball {
        var x, y, r: Double, a = Double.random(in: 0..<turn), seed = Double.random(in: 0..<9), vx = 0.0, vy = 0.0
        /// The card it's rolling along.
        var along: Ledge?
        /// How far it has dug into the snow, and how far off center it was set on a stack.
        var dig = 0.0, off = 0.0
        /// The card it's being rolled on.
        var over: Ledge?
        /// Where the hand is, and where in the hand the ball sits.
        var hand = CGPoint.zero, grip = CGVector.zero
        init(_ x: Double, _ y: Double, _ r: Double) { self.x = x; self.y = y; self.r = r }
    }
    /// One to three balls. Two or more get arms and a face; three get a scarf.
    final class Man {
        let on: Ledge
        var x: Double, y = 0.0, parts: [Ball], age = 0.0, lookX = 0.7, lookY = 0.0, blink = Double.random(in: 2..<6)
        init(_ l: Ledge, _ x: Double, _ parts: [Ball], age: Double = 0) { on = l; self.x = x; self.parts = parts; self.age = age; y = l.rest(x, parts[0].r) ?? l.y }
        func spots() -> [(x: Double, y: Double, r: Double, ball: Ball)] {
            var y = y, last = 0.0
            return parts.enumerated().map { i, p in if i > 0 { y -= (last + p.r) * sit }; last = p.r; return (x + p.off, y, p.r, p) }
        }
    }
    struct Flake { var x, y, r, v, p, a: Double, vx = 0.0, vy = 0.0 }
    struct Clump { var x, y, vx, vy, r: Double }
    struct Scrap { enum Kind { case scarf, arm, hat }; var kind: Kind, on: Ledge, x, y, r: Double, side = 1.0, a = 0.0, spin: Double, t = 0.0 }

    private(set) var t = 0.0, effect = Effect.none, area = CGRect.zero
    private(set) var ledges: [Ledge] = [], flakes: [Flake] = [], clumps: [Clump] = [], balls: [Ball] = [], men: [Man] = [], scraps: [Scrap] = [], held: Ball?
    /// How much of the snow shows: it comes and goes in half a second.
    private(set) var snowing = 0.0
    private var built = false
    var cards: [Ledge] { ledges.filter(\.on) }
    /// Where the pointer or finger is, how it's moving, and what a snowman looks at.
    private(set) var wind = (x: 0.0, y: 0.0, vx: 0.0, vy: 0.0), eye: CGPoint?
    /// Colors for the fireworks follow the background.
    var sparkColors: [[UInt32]] = [[0xFF6B6B, 0xFFC07A]]

    static func hold(_ v: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, v)) }
    static func any(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b) }
    private func hold(_ v: Double, _ a: Double, _ b: Double) -> Double { Self.hold(v, a, b) }
    private func any(_ a: Double, _ b: Double) -> Double { Self.any(a, b) }

    // MARK: what the page tells it

    func set(_ e: Effect) { guard e != effect else { return }; effect = e; nextShell = 0.6; if e != .snow { drop() } }
    func set(area r: CGRect) {
        guard r != area, r.width > 0, r.height > 0 else { return }
        area = r
        let n = Int(hold((r.width * r.height / 13000).rounded(), 26, 90))
        if flakes.count != n { flakes = (0..<n).map { _ in flake(anywhere: true) } }
    }
    func place(_ id: String, _ r: CGRect) {
        guard r.width > 60 else { return }
        let l = ledges.first { $0.id == id } ?? { let l = Ledge(id, ledges.count); l.x = r.minX; l.y = r.minY; ledges.append(l); return l }()
        let dx = r.minX - l.x, dy = r.minY - l.y
        l.x = r.minX; l.y = r.minY; l.w = r.width; l.tall = r.height; l.on = true; l.resize()
        // Snow, and everything standing on it, goes where its card goes.
        for m in men where m.on === l { m.x = hold(m.x + dx, l.x + 24, l.x + l.w - 24); m.y += dy }
        for b in balls where b.along === l { b.x += dx; b.y += dy }
    }
    func remove(_ id: String) { if let l = ledges.first(where: { $0.id == id }) { l.on = false; for b in balls where b.along === l { b.along = nil } } }

    func move(_ p: CGPoint, dx: Double, dy: Double) {
        eye = p; wind.x = p.x; wind.y = p.y; wind.vx = hold(wind.vx + dx * 6, -500, 500); wind.vy = hold(wind.vy + dy * 6, -500, 500)
        held?.hand = p
    }
    func look(_ p: CGPoint?) { eye = p }
    func onCard(_ p: CGPoint) -> Bool { cards.contains { $0.over(p.x) && p.y > $0.y && p.y < $0.y + $0.tall } }

    /// Nothing is left on screen, so the clock can stop.
    var empty: Bool { effect == .none && snowing == 0 && litter.isEmpty && shells.isEmpty && sparks.isEmpty && bats.isEmpty }
    /// Snow is being moved on the cards.
    var stirred: Bool { held != nil || !balls.isEmpty || !clumps.isEmpty || !scraps.isEmpty || men.contains { $0.age < 1 } || cards.contains { !$0.melts.isEmpty } || snowing > 0 && snowing < 1 }
    var windy: Bool { hypot(wind.vx, wind.vy) > 20 }
    /// A snowball or loose snow is in the air.
    var tossed: Bool { held != nil || !balls.isEmpty || !clumps.isEmpty }
    /// How many things sit on the cards.
    var settled: Int { litter.count { $0.on != nil } + bats.count { $0.hanging } }
    /// Something quick is going on, which needs every frame.
    var lively: Bool { stirred || windy || !shells.isEmpty || !sparks.isEmpty || bats.contains { !$0.hanging } }

    func advance(_ dt: Double) {
        let n = max(1, Int((min(dt, 0.1) / 0.017).rounded(.up)))
        for _ in 0..<n { tick(min(dt, 0.1) / Double(n)) }
    }
    private func tick(_ dt: Double) {
        guard area.width > 0 else { return }
        t += dt
        drift(dt)
        wind.vx *= 1 - 6 * dt; wind.vy *= 1 - 6 * dt
        snowing = hold(snowing + (effect == .snow ? dt : -dt) / 0.5, 0, 1)
        guard snowing > 0 else { return }
        for l in cards { l.shelter(cards) }
        if !built, effect == .snow, let l = cards.filter({ $0.w > 200 }).min(by: { ($0.y, $0.x) < ($1.y, $1.x) }) { built = true; men.append(Man(l, l.x + l.w * 0.8, [Ball(0, 0, 17), Ball(0, 0, 12.5)], age: 9)) }
        for i in flakes.indices {
            var q = flakes[i]
            let dx = q.x - wind.x, dy = q.y - wind.y, k = exp(-(dx * dx + dy * dy) / 5200) * dt * 2
            q.vx = (q.vx + wind.vx * k) * (1 - 1.6 * dt); q.vy = (q.vy + wind.vy * k) * (1 - 1.6 * dt)
            q.y += (q.v + q.vy) * dt; q.x += (sin(t * 0.5 + q.p) * 7 + q.vx) * dt
            let landed = effect == .snow && cards.contains { $0.over(q.x) && !$0.sheltered(q.x) && q.y > $0.top(q.x) && q.y < $0.y + 6 }
            flakes[i] = landed || q.y > area.maxY + 6 || q.y < area.minY - 40 ? flake(anywhere: false) : q
        }
        if let held { carry(held, dt) }
        for o in balls { fly(o, dt) }
        for m in men where m.on.on { tend(m, dt) }
        let dug = held.flatMap { $0.dig > 0.2 ? $0.over : nil }
        for l in cards { settle(l, dt, dug: l === dug) }
        for i in clumps.indices {
            clumps[i].vy += 1150 * dt; clumps[i].x += clumps[i].vx * dt; clumps[i].y += clumps[i].vy * dt
            let c = clumps[i]
            if c.vy > 0, let l = under(c.x, c.y, past: 16), c.y > l.top(c.x) + c.r {
                let i0 = l.column(c.x), more = c.r * c.r * .pi / Self.step * 0.6
                for j in -5...5 where i0 + j > 0 && i0 + j < l.snow.count - 1 { l.snow[i0 + j] += more * Double(6 - abs(j)) / 36 }
                clumps[i].r = 0
            } else if c.y > area.maxY + 5 { clumps[i].r = 0 }
        }
        clumps.removeAll { $0.r == 0 }
        for i in scraps.indices { scraps[i].t += dt; scraps[i].a += scraps[i].spin * dt; scraps[i].y += (scraps[i].kind == .arm ? 170 : 60 + 330 * (1 - scraps[i].t)) * dt }
        scraps.removeAll { $0.t >= 0.5 }
    }

    private func flake(anywhere: Bool) -> Flake {
        let s = any(0, 1); return Flake(x: any(area.minX, area.maxX), y: anywhere ? any(area.minY, area.maxY) : area.minY - 6, r: 0.8 + 1.5 * s * s, v: any(16, 34), p: any(0, Self.turn), a: any(0.45, 0.95))
    }
    /// The card something is over: of those it hasn't fallen past, the one whose top is nearest the bottom of it.
    private func under(_ x: Double, _ y: Double, _ r: Double = 0, past: Double = 30, side: Double = 0) -> Ledge? {
        var best: Ledge?, d = Double.infinity
        for l in ledges where l.on && x > l.x - side && x < l.x + l.w + side && y < l.y + past { let e = abs(y + r - l.y); if e < d { d = e; best = l } }
        return best
    }

    // MARK: snow

    /// Loose snow slides down steep sides and smooths over, and a little more falls.
    private func settle(_ l: Ledge, _ dt: Double, dug: Bool) {
        let n = l.snow.count; guard n > 24 else { return }
        func soften(_ h: inout [Double], _ a: Int, _ b: Int, _ s: Double, _ times: Int) { for _ in 0..<times { for i in a...b { let q = (h[i] - h[i - 1]) * s; h[i] -= q; h[i - 1] += q } } }
        for k in l.melts.indices {
            l.melts[k].t += dt
            let m = l.melts[k], u = hold(m.t / m.takes, 0, 1), e = 1 - pow(1 - u, 2.1), w = 1 + 0.55 * e, mix = pow(e, 1.5), c = (m.middle - l.x) / Self.step
            var next = [Double](repeating: 0, count: n)
            for i in 1..<(n - 1) {
                let x = c + (Double(i) - c) / w, j = Int(x.rounded(.down)), f = x - Double(j), v = j > 0 && j < n - 2 ? m.from[j] * (1 - f) + m.from[j + 1] * f : 0
                next[i] = v / w * (1 - mix) + m.to[i] * mix
            }
            soften(&next, 1, n - 2, 0.3, Int((2 + 70 * e * (1 - e) + 8 * e).rounded(.up)))
            let sum = next.reduce(0, +) * Self.step, scale = sum > 0 ? m.area / sum : 0
            for i in 1..<(n - 1) { let v = next[i] * scale; l.snow[i] = max(0, l.snow[i] + v - m.now[i]); l.melts[k].now[i] = v }
        }
        l.melts.removeAll { $0.t >= $0.takes }
        if l.melts.isEmpty {
            let most = 1.3 * Self.step
            l.snow.withUnsafeMutableBufferPointer { h in
                for k in 0..<8 { for j in 1...(n - 1) { let i = k % 2 == 1 ? n - j : j, d = h[i] - h[i - 1]; if abs(d) > most { let q = (abs(d) - most) * (d < 0 ? -0.45 : 0.45); h[i] -= q; h[i - 1] += q } } }
            }
            if dug { soften(&l.snow, 2, n - 2, 0.02, 1) } else {
                var steep = 0.0
                for i in 10..<(n - 10) { steep = max(steep, abs(l.snow[i] - l.snow[i - 1]) / Self.step) }
                if steep > 0.2 { soften(&l.snow, 4, n - 5, 0.24, Int((2 + 5 * hold((steep - 0.2) * 2, 0, 1)).rounded())) }
            }
        }
        let more = 1 + min(0.5, t / 400)
        for i in 0..<n { let g = min(l.goal[i] * more, l.most(i)); if l.snow[i] < g { l.snow[i] += min(g - l.snow[i], 0.28 * dt) } else { l.snow[i] -= (l.snow[i] - g) * 0.012 * dt } }
        // What a fallen snowman leaves in a narrow gap packs down quickly.
        if l.melts.isEmpty { for i in 0..<n where l.snow[i] > l.most(i) { l.snow[i] -= (l.snow[i] - l.most(i)) * min(1, 4 * dt) } }
        l.snow[0] = 0; l.snow[n - 1] = 0
    }
    private func scatter(_ x: Double, _ y: Double, _ r: Double, _ n: Int, _ vx: Double = 0) {
        for i in 0..<n { let k = i % 2 == 1 ? 1.0 : -1, q = any(0, 1); clumps.append(Clump(x: x + k * r * any(0.5, 1), y: y + any(-0.5, 0.5) * r, vx: k * any(50, 270) + vx * 0.25, vy: -any(30, 230), r: 1.5 + 4.2 * q * q)) }
    }
    /// A shape made of balls turns into the snow it's made of, then sinks into a low round mound with the same amount of it.
    private func slump(_ l: Ledge, _ list: [(x: Double, y: Double, r: Double)], _ vx: Double = 0) {
        var lo = Double.infinity, hi = -Double.infinity
        let was = l.snow, n = was.count; guard n > 24 else { return }
        for o in list {
            lo = min(lo, o.x - o.r); hi = max(hi, o.x + o.r)
            guard let c = l.columns(o.x - o.r, o.x + o.r) else { continue }
            for i in c { let x = l.x + Double(i) * Self.step; l.snow[i] = max(l.snow[i], l.floor(x) - o.y + max(0, o.r * o.r - (x - o.x) * (x - o.x)).squareRoot()) }
        }
        let from = (0..<n).map { l.snow[$0] - was[$0] }, area = from.reduce(0, +) * Self.step; guard area > 0 else { return }
        let middle = (lo + hi) / 2 + any(-0.12, 0.12) * (hi - lo) + hold(vx * 0.03, -30, 30), w = (area / 0.36).squareRoot(), skew = any(-0.18, 0.18)
        var to = [Double](repeating: 0, count: n)
        for i in 1..<(n - 1) { let x = l.x + Double(i) * Self.step, u = (x - middle) / (w * (x < middle ? 1 + skew : 1 - skew)); if abs(u) < 1 { to[i] = pow(cos(u * .pi / 2), 2) * l.ends(x).squareRoot() } }
        let sum = to.reduce(0, +) * Self.step, k = sum > 0 ? area / sum : 0
        l.melts.append(.init(from: from, to: to.map { $0 * k }, now: from, area: area, middle: (lo + hi) / 2, takes: list.count > 1 ? 0.46 : 0.26))
    }
    private func collapse(_ m: Man, _ extra: Ball? = nil, _ vx: Double = 0) {
        let q = m.spots(), n = q.count
        men.removeAll { $0 === m }
        if n > 1 {
            let head = q[n - 1], body = q[n - 2]
            if n > 2 { scraps.append(Scrap(kind: .scarf, on: m.on, x: head.x, y: (head.y + body.y) / 2, r: head.r, spin: -3.2)) }
            for s in [-1.0, 1] { scraps.append(Scrap(kind: .arm, on: m.on, x: body.x + s * body.r * 0.8, y: body.y, r: body.r, side: s, spin: s * 2.2)) }
            scraps.append(Scrap(kind: .hat, on: m.on, x: head.x, y: head.y, r: head.r, spin: 2))
        }
        slump(m.on, q.map { ($0.x, $0.y, $0.r) } + (extra.map { [(m.x, q[n - 1].y - (q[n - 1].r + $0.r) * Self.sit, $0.r)] } ?? []), vx)
        scatter(m.x, q[0].y, q[0].r, 12 + n * 7, vx)
    }
    private func splat(_ o: Ball, _ l: Ledge, _ vx: Double) {
        guard l.over(o.x) else { return }
        slump(l, [(o.x, max(o.y, (l.rest(o.x, o.r) ?? o.y) - 4), o.r)]); scatter(o.x, o.y + o.r * 0.4, o.r * 0.8, 10, vx)
    }
    private func put(_ o: Ball, _ l: Ledge) {
        if o.r < 6 { splat(o, l, o.vx); return }
        o.off = 0; o.along = nil; men.append(Man(l, o.x, [o]))
    }
    /// Sets a ball on a stack. A fourth is one too many.
    private func stack(_ m: Man, _ o: Ball) {
        if m.parts.count > 2 { collapse(m, o); return }
        o.off = hold(o.x - m.x, -o.r, o.r); o.along = nil; m.parts.append(o); m.age = 0
    }
    private func target(_ o: Ball) -> Man? {
        men.first { m in guard m.on.on, let e = m.spots().last else { return false }; return abs(o.x - e.x) < max(e.r, o.r) * 0.95 && o.y < e.y - e.r * 0.35 && hypot(o.x - e.x, o.y - e.y) < (e.r + o.r) * Self.sit + 2 }
    }
    /// Everything under the ball goes into it.
    private func plow(_ o: Ball, _ l: Ledge) {
        guard let c = l.columns(o.x - o.r, o.x + o.r) else { return }
        var got = 0.0
        for i in c { let x = l.x + Double(i) * Self.step, left = max(Self.thin, l.floor(x) - o.y - max(0, o.r * o.r - (x - o.x) * (x - o.x)).squareRoot()); if l.snow[i] > left { got += (l.snow[i] - left) * Self.step; l.snow[i] = left } }
        o.r = min(Self.big, (o.r * o.r + got / .pi).squareRoot())
    }
    private func carry(_ o: Ball, _ dt: Double) {
        let k = 1 - exp(-26 * dt), x0 = o.x, y0 = o.y, gx = (o.hand.x + o.grip.dx - o.x) * k, gy = (o.hand.y + o.grip.dy - o.y) * k, n = Int(hold((abs(gx) / 3).rounded(.up), 1, 400)), sx = gx / Double(n), sy = gy / Double(n)
        for _ in 0..<n {
            o.x += sx; o.y += sy
            // Where your hand is decides the card, so a ball can go past a short one to the one below it.
            // Near the top of a snowman it's that snowman's card, however close the card above is.
            let at = o.hand.y + o.grip.dy
            o.over = men.first { m in m.on.on && m.spots().last.map { abs(o.x - $0.x) < max($0.r, o.r) * 1.3 && abs(at + o.r - $0.y + $0.r) < o.r + 30 } ?? false }?.on ?? under(o.x, at, o.r, past: 70, side: o.r * 0.5)
            guard let l = o.over, let a = l.rest(o.x, o.r) else { continue }
            let b = max(a, l.bare(o.x, o.r)), full = o.r >= Self.big, low = full ? a : a + (b - a) * o.dig
            if o.y >= low - 3 {
                o.y = min(o.y, low)
                if !full { o.dig = min(1, o.dig + abs(sx) / 46); plow(o, l); o.y = min(o.y, max(l.rest(o.x, o.r) ?? o.y, l.bare(o.x, o.r))) }
                o.a += sx / o.r
            } else if o.y < a - o.r * 0.6 { o.dig = 0 }
        }
        let f = 1 - exp(-dt * 30); o.vx += ((o.x - x0) / dt - o.vx) * f; o.vy += ((o.y - y0) / dt - o.vy) * f
    }
    private func fly(_ o: Ball, _ dt: Double) {
        func out() { balls.removeAll { $0 === o } }
        if let l = o.along {
            let s = o.vx < 0 ? -1.0 : 1, v = max(0, abs(o.vx) - 620 * dt); o.vx = s * v; o.x += o.vx * dt; o.a += o.vx * dt / o.r
            for m in men where m.on === l && abs(m.x - o.x) < m.parts[0].r + o.r && (m.x - o.x) * s > 0 { o.x = m.x - s * (m.parts[0].r + o.r); o.vx = 0 }
            guard l.over(o.x), let y = l.rest(o.x, o.r) else { o.along = nil; o.vy = 0; return }
            o.y = y; if o.vx == 0 { out(); put(o, l) }
            return
        }
        o.vy += Self.pull * dt; o.x += o.vx * dt; o.y += o.vy * dt; o.a += o.vx * dt / o.r * 0.6
        let speed = hypot(o.vx, o.vy)
        if abs(o.vx) > 330, let m = men.first(where: { m in m.on.on && m.spots().contains { hypot($0.x - o.x, $0.y - o.y) < ($0.r + o.r) * 0.9 } }) { out(); if speed > 620 { collapse(m, nil, o.vx) }; splat(o, m.on, -o.vx * 0.3); return }
        if o.vy > 0, let m = target(o) { out(); stack(m, o); return }
        // It lands on a card only by coming down onto it, so one let go below a card's top falls to the next.
        if let l = cards.first(where: { l in l.over(o.x) && l.rest(o.x, o.r).map { o.y >= $0 && o.y - max(0, o.vy) * dt <= $0 + 14 } ?? false }), let r = l.rest(o.x, o.r), o.y >= r {
            if o.vy > 1000 || abs(o.vx) > 760 || o.r < 6 { out(); splat(o, l, o.vx) } else if abs(o.vx) > 50 { o.along = l; o.vy = 0 } else { out(); put(o, l) }
            return
        }
        if o.y > area.maxY + 60 || o.x < area.minX - 90 || o.x > area.maxX + 90 { out() }
    }
    private func tend(_ m: Man, _ dt: Double) {
        let l = m.on; m.age += dt
        if let r = l.rest(m.x, m.parts[0].r) { if r > m.y + 0.5 { m.y += min(r - m.y, 260 * dt) } else if r < m.y - 3 { m.y -= min(m.y - 3 - r, 90 * dt) } }
        for p in m.parts { p.off *= exp(-16 * dt) }
        // Two that touch make room for each other; the shorter one moves.
        for o in men where o !== m && o.on === l && o.x <= m.x {
            let g = o.parts[0].r + m.parts[0].r - (m.x - o.x); guard g > 0.5 else { continue }
            let k = g * min(1, 12 * dt) * 0.5, f = o.parts.count > m.parts.count ? 0.0 : o.parts.count < m.parts.count ? 2 : 1; o.x -= k * f; m.x += k * (2 - f)
        }
        m.x = hold(m.x, l.x + 12, l.x + l.w - 12)
        guard let e = m.spots().last else { return }
        let see = held.map { CGPoint(x: $0.x, y: $0.y) } ?? eye, k = 1 - exp(-9 * dt)
        m.lookX += ((see.map { hold(($0.x - e.x) / 90, -1, 1) } ?? 0.7 * sin(t * 0.35 + m.x)) - m.lookX) * k; m.lookY += ((see.map { hold(($0.y - e.y) / 120, -1, 1) } ?? 0) - m.lookY) * k
        m.blink -= dt; if m.blink < -0.13 { m.blink = any(2.5, 7) }
    }

    // MARK: picking snow up

    private enum Hit { case snow(Ledge), ball(Ball), part(Man, Int) }
    /// `near` is how far off a ball can be touched: more for a finger than for a pointer.
    private func find(_ p: CGPoint, near: Double) -> Hit? {
        guard effect == .snow else { return nil }
        var best: Hit?, d = near
        for o in balls { let e = hypot(p.x - o.x, p.y - o.y) - o.r; if e < d { d = e; best = .ball(o) } }
        for m in men where m.on.on { for (i, q) in m.spots().enumerated() { let e = hypot(p.x - q.x, p.y - q.y) - q.r; if e < d { d = e; best = .part(m, i) } } }
        if let best { return best }
        return cards.first { $0.over(p.x) && p.y > $0.top(p.x) - near - 2 && p.y < $0.y + 9 && $0.deep(p.x) > 1 }.map { .snow($0) }
    }
    enum Touch { case snow, ball }
    func touch(_ p: CGPoint, near: Double = 7) -> Touch? { switch find(p, near: near) { case .snow: .snow; case nil: nil; default: .ball } }
    @discardableResult func grab(_ p: CGPoint, near: Double = 7) -> Bool {
        let o: Ball
        switch find(p, near: near) {
        case nil: return false
        case .snow(let l): o = Ball(p.x, l.bare(p.x, 7), 7); o.dig = 1; plow(o, l)
        case .ball(let b): o = b; balls.removeAll { $0 === b }; o.grip = CGVector(dx: o.x - p.x, dy: o.y - p.y)
        case .part(let m, let i):
            let q = m.spots(); o = m.parts[i]
            for e in q { e.ball.x = e.x; e.ball.y = e.y; e.ball.dig = 0; e.ball.vx = 0; e.ball.vy = 0 }
            balls += m.parts[(i + 1)...]; m.parts.removeSubrange(i...); m.age = 0
            if i == 0 { men.removeAll { $0 === m } }
            o.grip = CGVector(dx: o.x - p.x, dy: o.y - p.y)
        }
        o.along = nil; o.vx = 0; o.vy = 0; o.hand = p; held = o; return true
    }
    func drop() {
        guard let o = held else { return }; held = nil
        let v = hypot(o.vx, o.vy); if v < 170 { o.vx = 0; o.vy = 0 } else if v > 1700 { o.vx *= 1700 / v; o.vy *= 1700 / v }
        if v < 500, let m = target(o) { stack(m, o); return }
        if let l = o.over, l.on, l.over(o.x), let r = l.rest(o.x, o.r), o.y >= r - 3, abs(o.vx) < 170, o.vy > -170 { put(o, l); return }
        balls.append(o)
    }

    // MARK: everything else

    /// A leaf, petal, clover or heart.
    struct Litter {
        var kind: Effect, x, y, v, r: Double, color: UInt32, a, spin, p, pace, shape: Double, lucky: Bool
        var vx = 0.0, vy = 0.0, shown = 0.0, gone = false
        /// The card it's lying on, where along it, how high in the pile, for how long, and the one it was just swept off.
        var on: Ledge?, dx = 0.0, up = 0.0, age = 0.0, stay = 0.0, flat = 1.0, skip: Ledge?
    }
    struct Shell { var x0, y0, tx, ty, x, y: Double, px = 0.0, py = 0.0, t = 0.0, takes: Double }
    struct Spark { var x, y, vx, vy: Double, color: UInt32, t = 0.0, life, width, fall, drag: Double, keep: Int, tail: [CGPoint] = [] }
    struct Flash { var x, y: Double, color: UInt32, t = 0.0 }
    final class Bat { var r = Flurry.any(13, 17), p = Flurry.any(0, turn), shown = 0.0, x = 0.0, y = 0.0, vx = 0.0, vy = 0.0, hanging = true, wake = Flurry.any(6, 40), t = 0.0, takes = 0.0, tx = 0.0, ty = 0.0, on: Ledge, dx = 0.0; init(_ l: Ledge) { on = l } }
    private struct Kind { var count: Double, v, r: ClosedRange<Double>, colors: [UInt32], sway: Double }
    private static let kinds: [Effect: Kind] = [
        .leaves: Kind(count: 26, v: 34...58, r: 7...12, colors: [0xC8502A, 0xE08A2E, 0xD9A63A, 0x9C3A24, 0xB8702C], sway: 34),
        .petals: Kind(count: 34, v: 22...40, r: 4.5...7.5, colors: [0xF7B3C6, 0xFBCBD8, 0xF39AB4, 0xFFE0E6], sway: 30),
        .clovers: Kind(count: 22, v: 26...44, r: 6...9.5, colors: [0x3FA45C, 0x5CBF6E, 0x2C8A52, 0x7CCB76], sway: 22),
        .hearts: Kind(count: 20, v: -38 ... -20, r: 6...13, colors: [0xF2557E, 0xF88AA4, 0xE23A66, 0xFFB0BE], sway: 16),
    ]
    private(set) var litter: [Litter] = [], shells: [Shell] = [], sparks: [Spark] = [], flashes: [Flash] = [], bats: [Bat] = []
    private var nextShell = 0.6, nextDrop = 0.0

    private func toss(_ e: Effect, _ k: Kind, anywhere: Bool = false) -> Litter {
        Litter(kind: e, x: any(area.minX - 20, area.maxX + 20), y: anywhere ? any(area.minY, area.maxY) : e == .hearts ? area.maxY + 20 : area.minY - 20, v: .random(in: k.v), r: .random(in: k.r), color: k.colors.randomElement()!,
               a: any(0, Self.turn), spin: any(-0.7, 0.7), p: any(0, Self.turn), pace: any(0.7, 1.3), shape: any(0, 1), lucky: e == .clovers && any(0, 1) < 0.05)
    }
    private func drift(_ dt: Double) {
        let gust = hypot(wind.vx, wind.vy), cards = cards
        if let k = Self.kinds[effect] {
            let mine = litter.filter { $0.kind == effect }, want = Int((k.count * hold(area.width * area.height / 1e6, 0.55, 1.6)).rounded())
            if mine.isEmpty { for _ in 0..<want { litter.append(toss(effect, k, anywhere: true)) } } else if mine.count(where: { $0.on == nil }) < want { nextDrop -= dt; if nextDrop < 0 { litter.append(toss(effect, k)); nextDrop = 0.12 } }
        }
        for i in litter.indices {
            var q = litter[i]; defer { litter[i] = q }
            guard let kind = Self.kinds[q.kind] else { continue }
            q.shown = hold(q.shown + (q.kind == effect && !q.gone ? dt : -dt) / 0.7, 0, 1)
            let away = (q.x - wind.x) * (q.x - wind.x) + (q.y - wind.y) * (q.y - wind.y)
            if let l = q.on {
                q.age += dt; if q.age > q.stay || !l.on || q.dx > l.w { q.gone = true }
                q.x = l.x + q.dx; q.y = l.floor(q.x) - q.up
                let k = exp(-away / 1500)
                if gust > 70, k > 0.25 { q.on = nil; q.skip = l; q.vx = wind.vx * any(0.35, 0.8) * k; q.vy = -any(70, 190) * k - abs(wind.vy) * 0.15; q.spin = any(-5, 5) }
                continue
            }
            let k = exp(-away / 5200) * dt * 2.4, was = q.y, s = sin(t * q.pace * 1.5 + q.p)
            q.vx = (q.vx + wind.vx * k) * (1 - 1.5 * dt); q.vy = (q.vy + wind.vy * k) * (1 - 1.5 * dt); q.spin *= 1 - 0.5 * dt
            q.x += (s * kind.sway + q.vx) * dt; q.y += (q.v * (1 - 0.45 * abs(s)) + q.vy) * dt; q.a += (q.spin + s * 0.9) * dt
            if q.kind != .hearts, q.y > was {
                for l in cards where l.over(q.x) && l.ends(q.x) >= 0.3 && was <= l.y + 12 && q.y > l.y - 9 {
                    let near = litter.count { $0.on === l && abs($0.dx - (q.x - l.x)) < q.r * 1.3 }, high = min(9, Double(near) * 2.4), y = l.floor(q.x) - high
                    guard was <= y, q.y > y else { continue }
                    if q.skip !== l, near < 5, any(0, 1) < 0.72 { q.on = l; q.dx = q.x - l.x; q.up = high + q.r * 0.22; q.age = 0; q.stay = any(25, 60); q.vx = 0; q.vy = 0; q.flat = any(0.45, 0.7) }
                    break
                }
            }
            if q.y > area.maxY + 30 || q.y < area.minY - 40 || q.x < area.minX - 60 || q.x > area.maxX + 60 {
                if q.kind != effect { q.gone = true } else if !(q.v < 0 ? q.y > area.maxY : q.y < area.minY) { q = toss(q.kind, kind) }
            }
        }
        litter.removeAll { $0.shown <= 0 && ($0.kind != effect || $0.gone) }

        if effect == .fireworks { nextShell -= dt; if nextShell < 0 { launch(area.minX + any(0.08, 0.92) * area.width, area.minY + any(0.08, 0.34) * area.height); nextShell = any(1.8, 4.2) } }
        for i in shells.indices {
            shells[i].t += dt
            let s = shells[i], u = hold(s.t / s.takes, 0, 1), e = 1 - (1 - u) * (1 - u)
            shells[i].px = s.x; shells[i].py = s.y; shells[i].x = s.x0 + (s.tx - s.x0) * u; shells[i].y = s.y0 + (s.ty - s.y0) * e
            if any(0, 1) < dt * 50 { sparks.append(Spark(x: shells[i].x, y: shells[i].y, vx: any(-8, 8), vy: any(10, 40), color: 0xFFD9A0, life: any(0.25, 0.5), width: 1.1, fall: 30, drag: 1, keep: 3)) }
            if u >= 1 { burst(s) }
        }
        shells.removeAll { $0.t >= $0.takes }
        for i in sparks.indices {
            sparks[i].t += dt
            let k = exp(-sparks[i].drag * dt); sparks[i].vx *= k; sparks[i].vy = sparks[i].vy * k + sparks[i].fall * dt
            sparks[i].tail.append(CGPoint(x: sparks[i].x, y: sparks[i].y)); if sparks[i].tail.count > sparks[i].keep { sparks[i].tail.removeFirst() }
            sparks[i].x += sparks[i].vx * dt; sparks[i].y += sparks[i].vy * dt
        }
        sparks.removeAll { $0.t >= $0.life }
        for i in flashes.indices { flashes[i].t += dt }; flashes.removeAll { $0.t >= 0.5 }

        if effect == .bats, bats.isEmpty, !cards.isEmpty { for _ in 0..<Int(hold((area.width / 190).rounded(), 4, 8)) { let q = Bat(cards[0]); roost(q); perch(q); q.wake = any(6, 40); bats.append(q) } }
        for q in bats {
            q.shown = hold(q.shown + (effect == .bats ? dt : -dt) / 0.5, 0, 1)
            if !q.on.on || q.dx > q.on.w - 20 { if q.hanging { scare(q) } else { roost(q) } }
            let hx = q.on.x + q.dx, hy = q.on.y + q.on.tall
            if q.hanging { q.x = hx; q.y = hy; q.wake -= dt; if q.wake < 0 || gust > 20 && hypot(wind.x - q.x, wind.y - q.y - q.r) < 46 { scare(q) }; continue }
            q.t += dt
            let home = q.t > q.takes, dx = (home ? hx : q.tx) - q.x, dy = (home ? hy + 6 : q.ty) - q.y, d = max(0.01, hypot(dx, dy)), speed = home ? min(230, 40 + d * 2.2) : 230
            if !home, d < 50 { q.tx = area.minX + any(0.05, 0.95) * area.width; q.ty = area.minY + any(0.05, 0.6) * area.height }
            let k = 1 - exp(-(home ? 4.5 : 2.6) * dt); q.vx += (dx / d * speed - q.vx) * k; q.vy += (dy / d * speed - q.vy) * k
            q.x += q.vx * dt; q.y += (q.vy + sin(t * 9 + q.p) * 26 * (home && d < 60 ? 0.2 : 1)) * dt
            if home, d < 9 { perch(q) }
        }
        bats.removeAll { $0.shown <= 0 && effect != .bats }
    }
    private func roost(_ q: Bat) {
        let cards = cards.filter { $0.w > 100 }
        for i in 0..<30 { guard let l = cards.randomElement() else { return }; let dx = any(34, l.w - 34); if i == 29 || l.y + l.tall < area.maxY - 30 && l.y + l.tall > area.minY + 60 && !bats.contains(where: { $0 !== q && $0.on === l && abs($0.dx - dx) < 44 }) { q.on = l; q.dx = dx; return } }
    }
    private func perch(_ q: Bat) { q.hanging = true; q.x = q.on.x + q.dx; q.y = q.on.y + q.on.tall; q.vx = 0; q.vy = 0; q.wake = any(14, 50) }
    private func scare(_ q: Bat) { q.hanging = false; q.t = 0; q.takes = any(2.2, 4.5); q.vx = any(-120, 120); q.vy = 120; q.tx = area.minX + any(0.05, 0.95) * area.width; q.ty = area.minY + any(0.05, 0.5) * area.height; roost(q) }
    private func launch(_ x: Double, _ y: Double) { let low = area.maxY + 10, x0 = x + any(-60, 60); shells.append(Shell(x0: x0, y0: low, tx: x, ty: y, x: x0, y: low, px: x0, py: low, takes: hold((area.maxY - y) / 900, 0.45, 0.95))) }
    private func burst(_ s: Shell) {
        let c = sparkColors.randomElement() ?? [0xFFFFFF, 0xFFFFFF], willow = any(0, 1) < 0.3, n = willow ? 60 : 78, v0 = any(210, 290) * hold(min(area.width, area.height) / 800, 0.7, 1.1)
        flashes.append(Flash(x: s.tx, y: s.ty, color: c[0]))
        for i in 0..<n {
            let a = Double(i) / Double(n) * Self.turn + any(-0.05, 0.05), z = willow ? any(0.25, 1) : i % 3 > 0 ? any(0.9, 1.02) : any(0.45, 0.55)
            sparks.append(Spark(x: s.tx, y: s.ty, vx: cos(a) * v0 * z, vy: sin(a) * v0 * z, color: c[i % 3 > 0 ? 0 : 1], life: willow ? any(2, 2.9) : any(1.3, 1.9), width: willow ? 1.7 : 2.4, fall: willow ? 62 : 44, drag: willow ? 1.5 : 1.75, keep: willow ? 26 : 13))
        }
    }
    /// A tap sets off a firework there, bursts a heart, or wakes a bat.
    func tap(_ p: CGPoint) {
        switch effect {
        case .fireworks: if !onCard(p), shells.count < 6 { launch(p.x, hold(p.y, area.minY + 30, area.minY + area.height * 0.8)) }
        case .bats: for q in bats where q.hanging && hypot(p.x - q.x, p.y - q.y - q.r) < 40 { scare(q) }
        case .hearts:
            guard !onCard(p), let k = Self.kinds[.hearts], let i = litter.firstIndex(where: { $0.kind == .hearts && !$0.gone && hypot(p.x - $0.x, p.y - $0.y) < $0.r + 14 }) else { return }
            let q = litter[i]
            for j in 0..<9 { let a = Double(j) / 9 * Self.turn + any(0, 1); var n = toss(.hearts, k); n.x = q.x; n.y = q.y; n.r = q.r * any(0.25, 0.45); n.color = q.color; n.vx = cos(a) * any(60, 150); n.vy = sin(a) * any(60, 150); n.shown = 1; n.gone = true; litter.append(n) }
            litter[i].shown = 0; litter[i].gone = true
        default: break
        }
    }

    /// One moment of an effect, for its picture in Settings: about 78 points wide around 0, 0.
    func pose(_ e: Effect) {
        effect = e; area = CGRect(x: -60, y: -60, width: 120, height: 120); t = 1
        func put(_ x: Double, _ y: Double, _ r: Double, _ a: Double, _ color: Int, _ shape: Double = 0.2) {
            guard let k = Self.kinds[e] else { return }
            var q = toss(e, k); q.x = x; q.y = y; q.r = r; q.a = a; q.color = k.colors[color]; q.shown = 1; q.shape = shape; q.lucky = false; q.pace = 1; q.p = -1.1; litter.append(q)
        }
        switch e {
        case .snow:
            let l = Ledge("", 0); l.x = -90; l.y = 31; l.w = 180; l.tall = 60; l.resize(); ledges = [l]; snowing = 1
            men = [Man(l, -6, [Ball(0, 0, 13), Ball(0, 0, 9.5), Ball(0, 0, 7)], age: 9)]
            for (x, y, r) in [(-29.0, -22.0, 1.6), (22, -27, 2), (30, -4, 1.5), (-24, 4, 1.9), (12, -12, 1.3), (-10, -30, 1.4), (27, 13, 1.8)] { flakes.append(Flake(x: x, y: y, r: r, v: 0, p: 0, a: 0.9)) }
        case .fireworks:
            guard let c = sparkColors.first else { return }
            for i in 0..<30 { let a = Double(i) / 30 * Self.turn, z = i % 3 > 0 ? 1.0 : 0.55; sparks.append(Spark(x: cos(a) * 25 * z, y: sin(a) * 25 * z, vx: 0, vy: 0, color: c[i % 3 > 0 ? 0 : 1], t: 0.2, life: 1, width: 1.9, fall: 0, drag: 0, keep: 9, tail: (3...9).map { let d = Double($0) / 9.6 * 25 * z; return CGPoint(x: cos(a) * d, y: sin(a) * d) })) }
        case .bats:
            for (x, y, r, p) in [(-9.0, 6.0, 15.0, 0.3), (18, -16, 9, 1.2)] { let q = Bat(Ledge("", 0)); q.hanging = false; q.x = x; q.y = y; q.r = r; q.p = p; q.shown = 1; q.vx = x * 9; bats.append(q) }
        case .none: break
        default: put(-15, 9, 13, -0.5, 0); put(15, -12, 10, 0.7, 1, 0.8); put(17, 19, 7.5, 2.2, 2); put(-16, -21, 7, 1.4, 3, 0.8)
        }
    }
}
