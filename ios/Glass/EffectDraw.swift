import SwiftUI

/// Draws what Flurry keeps track of. Places are the window's, so the caller moves the drawing to where its canvas is.
struct FlurryBrush {
    let f: Flurry, dark: Bool, christmas: Bool

    private func c(_ v: UInt32) -> Color { Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
    private func dot(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)) }
    private func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

    // MARK: behind the cards

    func air(_ g: GraphicsContext) {
        if f.snowing > 0 { for q in f.flakes { g.fill(dot(q.x, q.y, q.r), with: .color(.white.opacity(q.a * f.snowing))) } }
        for q in f.litter where q.on == nil { bit(g, q) }
        for q in f.bats where !q.hanging { bat(g, q) }
        fireworks(g)
    }
    private func fireworks(_ g: GraphicsContext) {
        guard !f.sparks.isEmpty || !f.shells.isEmpty || !f.flashes.isEmpty else { return }
        var g = g; if dark { g.blendMode = .plusLighter }
        for q in f.flashes {
            let r = min(f.area.width, f.area.height) * 0.42, o = pow(1 - q.t / 0.5, 2) * (dark ? 0.23 : 0.33)
            g.fill(dot(q.x, q.y, r), with: .radialGradient(Gradient(colors: [c(q.color).opacity(o), c(q.color).opacity(0)]), center: p(q.x, q.y), startRadius: 0, endRadius: r))
        }
        // Tails with the same color, strength and width are drawn together: a few strokes instead of thousands.
        struct Ink: Hashable { var color: UInt32, strength: Int, width: Int }
        var tails: [Ink: Path] = [:], heads: [Ink: Path] = [:], halos: [Ink: Path] = [:], cores: [Ink: Path] = [:]
        for q in f.sparks {
            let u = q.t / q.life, o = min(1, (1 - u) * 1.7) * (u > 0.65 ? 0.6 + 0.4 * sin(q.t * 46 + q.vx) : 1), n = Double(q.tail.count)
            for j in q.tail.indices.dropLast() {
                let s = Int((o * 0.5 * pow(Double(j + 1) / n, 1.5) * 16).rounded()); guard s > 0 else { continue }
                let k = Ink(color: q.color, strength: s, width: Int((q.width * (0.4 + 0.6 * Double(j) / n) * 4).rounded(.up)))
                tails[k, default: Path()].move(to: q.tail[j]); tails[k]!.addLine(to: q.tail[j + 1])
            }
            let k = Ink(color: q.color, strength: Int((o * 16).rounded()), width: 0); guard k.strength > 0 else { continue }
            heads[k, default: Path()].addPath(dot(q.x, q.y, q.width * 0.72))
            if dark, q.width > 1.3 { halos[k, default: Path()].addPath(dot(q.x, q.y, q.width * 2.6)); let w = Ink(color: 0xFFFFFF, strength: Int((o * (1 - u) * 0.8 * 16).rounded()), width: 0); if w.strength > 0 { cores[w, default: Path()].addPath(dot(q.x, q.y, q.width * 0.4)) } }
        }
        for (k, path) in tails { g.stroke(path, with: .color(c(k.color).opacity(Double(k.strength) / 16)), style: StrokeStyle(lineWidth: Double(k.width) / 4, lineCap: .round)) }
        for (k, path) in halos { g.fill(path, with: .color(c(k.color).opacity(Double(k.strength) / 16 * 0.16))) }
        for (k, path) in heads { g.fill(path, with: .color(c(k.color).opacity(Double(k.strength) / 16))) }
        for (k, path) in cores { g.fill(path, with: .color(.white.opacity(Double(k.strength) / 16))) }
        for s in f.shells where s.t > 0.02 { g.stroke(Path { $0.move(to: p(s.x, s.y)); $0.addLine(to: p(s.px, s.py + 5)) }, with: .color(c(dark ? 0xFFE2B0 : 0xC98A3A)), style: StrokeStyle(lineWidth: 2, lineCap: .round)) }
    }

    // MARK: on a card

    /// The snow along a card's top edge, the snowmen on it, and what has settled there.
    func ledge(_ g: GraphicsContext, _ l: Flurry.Ledge) {
        for q in f.litter where q.on === l { bit(g, q) }
        guard f.snowing > 0, l.snow.count > 1 else { return }
        var g = g; g.opacity = f.snowing
        let men = f.men.filter { $0.on === l }
        lit(g) { g in
            for m in men { for q in m.spots() { ball(g, q.x, q.y, q.r, q.ball.a, q.ball.seed) } }
            var bank = Path(); let n = l.snow.count
            for i in 0..<n { let x = l.x + min(l.w, Double(i) * Flurry.step), at = p(x, l.floor(x) - l.snow[i]); if i == 0 { bank.move(to: at) } else { bank.addLine(to: at) } }
            for i in (0..<n).reversed() { let x = l.x + min(l.w, Double(i) * Flurry.step); bank.addLine(to: p(x, l.floor(x) + min(5, l.goal[i] * 0.3) * l.ends(x))) }
            bank.closeSubpath(); g.fill(bank, with: .color(c(0xFAFCFF)))
        }
        for m in men { dress(g, m) }
        for s in f.scraps where s.on === l {
            if s.kind == .hat, !christmas { continue }
            var g = g; g.clip(to: Path(CGRect(x: l.x - 300, y: l.y - 600, width: l.w + 600, height: 602)))
            g.opacity *= Flurry.hold((0.5 - s.t) / 0.22, 0, 1); g.translateBy(x: s.x, y: s.y); g.rotate(by: .radians(s.a))
            switch s.kind { case .scarf: scarf(g, s.r, s.r * 0.84); case .hat: hat(g, s.r); case .arm: arm(g, s.r, s.side) }
        }
    }
    /// Bats asleep under a card.
    func eaves(_ g: GraphicsContext, _ l: Flurry.Ledge) { for q in f.bats where q.hanging && q.on === l { bat(g, q) } }

    /// In front of everything: the ball in your hand, and snow in the air.
    func hands(_ g: GraphicsContext) {
        guard f.snowing > 0 else { return }
        var g = g; g.opacity = f.snowing
        lit(g) { g in for o in f.balls { ball(g, o.x, o.y, o.r, o.a, o.seed) } }
        var all = Path(); for q in f.clumps { all.addPath(dot(q.x, q.y, q.r)) }; g.fill(all, with: .color(.white))
        if let o = f.held { lit(g) { g in ball(g, o.x, o.y, o.r, o.a, o.seed) } }
    }
    /// In light mode snow needs a little shadow to show up on a white card.
    private func lit(_ g: GraphicsContext, _ draw: (GraphicsContext) -> Void) {
        if dark { draw(g); return }
        var s = g; s.addFilter(.shadow(color: Color(.sRGB, red: 50 / 255, green: 72 / 255, blue: 120 / 255, opacity: 0.26), radius: 2.5, x: 0, y: 1)); s.drawLayer { draw($0) }
    }

    private func ball(_ g: GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ a: Double, _ seed: Double) {
        var path = Path()
        for i in 0..<44 { let u = Double(i) / 44 * Flurry.turn, k = r * (1 + 0.022 * sin(2 * u + seed) + 0.016 * sin(3 * u - seed * 1.3)), at = p(x + cos(u + a) * k, y + sin(u + a) * k); if i == 0 { path.move(to: at) } else { path.addLine(to: at) } }
        path.closeSubpath()
        g.fill(path, with: .radialGradient(Gradient(stops: [.init(color: .white, location: 0), .init(color: c(0xFAFCFF), location: 0.72), .init(color: c(dark ? 0xE3EAF6 : 0xD3DDED), location: 1)]), center: p(x - r * 0.12, y - r * 0.15), startRadius: r * 0.3, endRadius: r * 1.2))
    }
    private func arm(_ g: GraphicsContext, _ r: Double, _ s: Double) {
        let l = r * 0.62
        g.stroke(Path { $0.move(to: .zero); $0.addLine(to: p(s * l, -l * 0.5)); $0.move(to: p(s * l * 0.62, -l * 0.31)); $0.addLine(to: p(s * l * 0.74, -l * 0.82)) }, with: .color(c(dark ? 0x8A7A70 : 0x5D4A42)), style: StrokeStyle(lineWidth: max(1.6, r * 0.09), lineCap: .round))
    }
    private func scarf(_ g: GraphicsContext, _ r: Double, _ w: Double) {
        let h = r * 0.32
        g.fill(Path { $0.move(to: p(w * 0.18, h * 0.2)); $0.addLine(to: p(w * 0.62, h * 0.2)); $0.addLine(to: p(w * 0.74, r * 0.98)); $0.addLine(to: p(w * 0.3, r * 1.02)); $0.closeSubpath() }, with: .color(c(christmas ? 0xB22F33 : 0x47699A)))
        g.fill(Path { $0.move(to: p(-w, -h * 0.55)); $0.addQuadCurve(to: p(w, -h * 0.55), control: p(0, h * 0.2)); $0.addLine(to: p(w * 1.02, h * 0.4)); $0.addQuadCurve(to: p(-w * 1.02, h * 0.4), control: p(0, h * 1.15)); $0.closeSubpath() }, with: .color(c(christmas ? 0xDB3F3F : 0x5B82B8)))
    }
    private func hat(_ g: GraphicsContext, _ r: Double) {
        let y = -r * 0.66, fur = c(0xF3F6FC)
        g.fill(Path {
            $0.move(to: p(-r * 0.66, y)); $0.addQuadCurve(to: p(r * 0.35, y - r * 1.05), control: p(-r * 0.3, y - r * 1.15)); $0.addQuadCurve(to: p(r * 1.02, y - r * 0.35), control: p(r * 0.95, y - r * 0.95))
            $0.addQuadCurve(to: p(r * 0.5, y - r * 0.5), control: p(r * 0.7, y - r * 0.62)); $0.addLine(to: p(r * 0.66, y)); $0.closeSubpath()
        }, with: .color(c(0xDB3F3F)))
        g.stroke(Path { $0.move(to: p(-r * 0.66, y)); $0.addQuadCurve(to: p(r * 0.66, y), control: p(0, y - r * 0.14)) }, with: .color(fur), style: StrokeStyle(lineWidth: r * 0.28, lineCap: .round))
        g.fill(dot(r * 1.02, y - r * 0.3, r * 0.17), with: .color(fur))
    }
    /// Arms, a face and a scarf arrive one after another once there are enough balls.
    private func dress(_ g: GraphicsContext, _ m: Flurry.Man) {
        let q = m.spots(), n = q.count; guard n > 1 else { return }
        let head = q[n - 1], body = q[n - 2], r = head.r
        func after(_ s: Double, _ d: Double) -> Double { Flurry.hold((m.age - s) / d, 0, 1) }
        let face = after(0.3, 0.14), arms = after(0.26, 0.16), wear = after(0.42, 0.16)
        if arms > 0 { for s in [-1.0, 1] { var a = g; a.opacity *= arms; a.translateBy(x: body.x + s * body.r * 0.9, y: body.y - body.r * 0.08); a.scaleBy(x: arms, y: arms); arm(a, body.r, s) } }
        if face > 0 {
            var h = g; h.opacity *= face; h.translateBy(x: head.x, y: head.y)
            let ex = m.lookX * r * 0.2, ey = m.lookY * r * 0.13, e = max(1.2, r * 0.088), lid = m.blink < 0 ? 0.15 : 1
            for s in [-1.0, 1] { h.fill(Path(ellipseIn: CGRect(x: ex + s * r * 0.29 - e, y: ey - r * 0.14 - e * lid, width: e * 2, height: e * 2 * lid)), with: .color(c(0x2A2D3A))) }
            // The nose points wherever the snowman is looking.
            let bx = m.lookX * r * 0.26, by = ey + r * 0.12, tx = m.lookX * r * 0.86, ty = by + r * (0.34 * (1 - abs(m.lookX)) + 0.05 + m.lookY * 0.12), d = max(0.01, hypot(tx - bx, ty - by)), nx = -(ty - by) / d * r * 0.1, ny = (tx - bx) / d * r * 0.1
            h.fill(Path { $0.move(to: p(bx + nx, by + ny)); $0.addLine(to: p(tx, ty)); $0.addLine(to: p(bx - nx, by - ny)); $0.closeSubpath() }, with: .color(c(0xE8824A)))
        }
        if christmas, wear > 0 { var h = g; h.opacity *= wear; h.translateBy(x: head.x + m.lookX * r * 0.05, y: head.y); hat(h, r) }
        if n > 2, wear > 0 { var s = g; s.opacity *= wear; s.translateBy(x: (head.x + body.x) / 2, y: (head.y + r * 0.9 + body.y - body.r * 0.9) / 2); scarf(s, r, min(r, body.r) * 0.84) }
    }

    // MARK: leaves, petals, clovers, hearts and bats

    private func heart(_ r: Double) -> Path {
        Path { $0.move(to: p(0, r * 0.95)); $0.addCurve(to: p(0, -r * 0.42), control1: p(-r * 1.5, -r * 0.05), control2: p(-r * 0.95, -r * 1.1)); $0.addCurve(to: p(0, r * 0.95), control1: p(r * 0.95, -r * 1.1), control2: p(r * 1.5, -r * 0.05)) }
    }
    private static let maple: [(Double, Double)] = [(0, -1.15), (0.2, -0.62), (0.52, -0.78), (0.46, -0.38), (1.05, -0.34), (0.8, -0.02), (0.95, 0.22), (0.38, 0.4), (0.42, 0.62), (0, 0.52), (-0.42, 0.62), (-0.38, 0.4), (-0.95, 0.22), (-0.8, -0.02), (-1.05, -0.34), (-0.46, -0.38), (-0.52, -0.78), (-0.2, -0.62)]
    private func leaf(_ q: Flurry.Litter) -> Path {
        let r = q.r
        return Path {
            if q.kind == .petals {
                $0.move(to: p(0, r)); $0.addCurve(to: p(-r * 0.14, -r * 0.95), control1: p(-r * 1.1, r * 0.2), control2: p(-r * 0.8, -r)); $0.addLine(to: p(0, -r * 0.76)); $0.addLine(to: p(r * 0.14, -r * 0.95)); $0.addCurve(to: p(0, r), control1: p(r * 0.8, -r), control2: p(r * 1.1, r * 0.2))
            } else if q.shape < 0.45 { $0.addLines(Self.maple.map { p($0.0 * r, $0.1 * r) }); $0.closeSubpath() } else {
                $0.move(to: p(0, -r * 1.2)); $0.addCurve(to: p(0, r * 0.95), control1: p(r * 0.85, -r * 0.5), control2: p(r * 0.7, r * 0.55)); $0.addCurve(to: p(0, -r * 1.2), control1: p(-r * 0.7, r * 0.55), control2: p(-r * 0.85, -r * 0.5))
            }
        }
    }
    func bit(_ g: GraphicsContext, _ q: Flurry.Litter) {
        var g = g; g.opacity *= q.shown; g.translateBy(x: q.x, y: q.y)
        // Lying ones are seen nearly edge on. Falling ones turn over as they go.
        if q.on != nil { g.scaleBy(x: 1, y: q.flat) }
        g.rotate(by: .radians(q.kind == .hearts ? 0.25 * sin(f.t * q.pace + q.p) : q.a))
        if q.on == nil, q.kind != .hearts { g.scaleBy(x: 0.45 + 0.55 * abs(cos(f.t * q.pace * 1.1 + q.p)), y: 1) }
        let r = q.r, ink = GraphicsContext.Shading.color(c(q.lucky ? 0xE3B23C : q.color))
        switch q.kind {
        case .hearts: g.fill(heart(r), with: ink)
        case .clovers:
            let n = q.lucky ? 4 : 3
            g.stroke(Path { $0.move(to: .zero); $0.addQuadCurve(to: p(r * 0.42, r * 1.25), control: p(r * 0.1, r * 0.7)) }, with: ink, style: StrokeStyle(lineWidth: r * 0.16, lineCap: .round))
            for i in 0..<n { var l = g; l.rotate(by: .radians((Double(i) - Double(n - 1) / 2) * Flurry.turn / Double(n) + (n == 4 ? Flurry.turn / 8 : 0))); l.translateBy(x: 0, y: -r * 0.62); l.fill(heart(r * 0.56), with: ink) }
        default:
            g.fill(leaf(q), with: ink)
            if q.kind == .leaves { g.stroke(Path { $0.move(to: p(0, -r * 0.8)); $0.addLine(to: p(0, r * 1.3)) }, with: .color(Color(.sRGB, red: 60 / 255, green: 20 / 255, blue: 5 / 255, opacity: 0.28)), lineWidth: max(0.7, r * 0.09)) }
        }
    }
    func bat(_ g: GraphicsContext, _ q: Flurry.Bat) {
        let r = q.r, body = GraphicsContext.Shading.color(c(dark ? 0x8B74BC : 0x43305E)), t = f.t
        var g = g; g.opacity *= q.shown; g.translateBy(x: q.x, y: q.y)
        guard q.hanging else {
            g.rotate(by: .radians(Flurry.hold(q.vx / 600, -0.35, 0.35)))
            let w = sin(t * 17 + q.p) * 0.75
            g.fill(Path(ellipseIn: CGRect(x: -r * 0.32, y: -r * 0.52, width: r * 0.64, height: r * 1.04)), with: body)
            for k in [-1.0, 1] {
                g.fill(Path { $0.move(to: p(k * r * 0.05, -r * 0.3)); $0.addLine(to: p(k * r * 0.14, -r * 0.78)); $0.addLine(to: p(k * r * 0.3, -r * 0.35)); $0.closeSubpath() }, with: body)
                g.fill(Path {
                    $0.move(to: p(k * r * 0.15, -r * 0.2)); $0.addQuadCurve(to: p(k * r * 2, -r * (0.1 + w)), control: p(k * r * 0.9, -r * (0.55 + w))); $0.addQuadCurve(to: p(k * r * 1.45, r * (0.45 - w * 0.45)), control: p(k * r * 1.55, r * (0.1 - w * 0.5)))
                    $0.addQuadCurve(to: p(k * r * 0.8, r * (0.5 - w * 0.2)), control: p(k * r * 1.05, r * (0.05 - w * 0.25))); $0.addQuadCurve(to: p(k * r * 0.15, r * 0.35), control: p(k * r * 0.5, r * 0.15)); $0.closeSubpath()
                }, with: body)
            }
            return
        }
        // Feet, then the head upside down, then the wings folded round.
        let br = 1 + 0.03 * sin(t * 1.6 + q.p), hy = r * 1.5
        g.rotate(by: .radians(sin(t * 0.8 + q.p) * 0.07))
        for k in [-1.0, 1] {
            g.stroke(Path { $0.move(to: p(k * r * 0.13, -1)); $0.addLine(to: p(k * r * 0.13, r * 0.3)) }, with: body, style: StrokeStyle(lineWidth: r * 0.1, lineCap: .round))
            g.fill(Path { $0.move(to: p(k * r * 0.08, hy + r * 0.2)); $0.addLine(to: p(k * r * 0.34, hy + r * 0.74)); $0.addLine(to: p(k * r * 0.44, hy)); $0.closeSubpath() }, with: body)
        }
        g.fill(Path(ellipseIn: CGRect(x: -r * 0.42, y: hy - r * 0.38, width: r * 0.84, height: r * 0.76)), with: body)
        if (t + q.p).truncatingRemainder(dividingBy: 5) > 0.16 { for k in [-1.0, 1] { g.fill(dot(k * r * 0.16, hy + r * 0.12, r * 0.065), with: .color(c(dark ? 0xFFE3A8 : 0xFFD27A))) } }
        for k in [-1.0, 1] {
            g.fill(Path {
                $0.move(to: p(-k * r * 0.1, r * 0.12)); $0.addCurve(to: p(k * r * 0.62 * br, r * 1.3), control1: p(k * r * 0.6, r * 0.1), control2: p(k * r * 0.86 * br, r * 0.55))
                $0.addQuadCurve(to: p(k * r * 0.22, r * 1.3), control: p(k * r * 0.4, r * 1.08)); $0.addQuadCurve(to: p(-k * r * 0.14, r * 1.16), control: p(k * r * 0.02, r * 1.05)); $0.closeSubpath()
            }, with: k < 0 ? body : .color(c(dark ? 0x7A63AC : 0x382650)))
        }
    }

    /// The colors fireworks burst in, to go with the background.
    static func sparks(_ b: Backdrop, dark: Bool) -> [[UInt32]] {
        switch b {
        case .midnight: dark ? [[0xFFD98A, 0xFFF1CF], [0xFFB84F, 0xFFE2A0], [0xC9B4FF, 0xF1ECFF]] : [[0xD39A2A, 0xF0B94A], [0xB98420, 0x8E74D0], [0x8E74D0, 0xC9A0E8]]
        case .summer: dark ? [[0xFF4F4F, 0xFFC0B0], [0xFFFFFF, 0xCFE0FF], [0x4F8BFF, 0xC5DAFF]] : [[0xD93A3F, 0xF28C86], [0xFFFFFF, 0xE0565A], [0x2F62D0, 0x86A9F2]]
        default: [[0xFF6B6B, 0xFFC07A], [0x6FA8FF, 0xC9E0FF], [0xFFD27A, 0xFFF0C8], [0xB08CFF, 0xF0C0FF], [0x5FD6A0, 0xD6FFC8]]
        }
    }
}
