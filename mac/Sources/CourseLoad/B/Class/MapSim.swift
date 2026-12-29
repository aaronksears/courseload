import Foundation

/// The concept map's physics. Topics push each other away, links pull like springs, and everything
/// drifts toward the middle. Uses the same forces as TopicGraph.layout, so a map at rest stays put.
struct MapSim {
    struct Body { var node: TopicGraph.Node, x: CGFloat, y: CGFloat, vx: CGFloat = 0, vy: CGFloat = 0 }
    private(set) var bodies: [Body] = []
    private(set) var links: [(a: Int, b: Int, edge: TopicGraph.Edge)] = []
    /// How lively it is: 1 while you drag, then cooling to a stop.
    private(set) var heat: CGFloat = 0
    private(set) var held: Int?
    private var hand = CGPoint.zero
    static let tick = 1.0 / 120

    /// A new graph. Topics already on the map keep their places and make room for the new ones.
    mutating func load(_ g: TopicGraph, still: Bool = false) {
        let old = Dictionary(bodies.map { ($0.node.id, $0) }, uniquingKeysWith: { a, _ in a }), first = bodies.isEmpty
        bodies = g.nodes.map { n in
            if let o = old[n.id] { return Body(node: n, x: o.x, y: o.y) }
            // The first time, the map opens out from the middle.
            let k: CGFloat = first && !still ? 0.55 : 1
            return Body(node: n, x: n.x * k, y: n.y * k)
        }
        let at = Dictionary(bodies.enumerated().map { ($1.node.id, $0) }, uniquingKeysWith: { a, _ in a })
        links = g.edges.compactMap { e in at[e.source].flatMap { a in at[e.target].map { (a, $0, e) } } }
        held = nil; heat = still ? 0 : 1
    }
    func index(_ id: String) -> Int? { bodies.firstIndex { $0.node.id == id } }

    mutating func grab(_ i: Int, at p: CGPoint) { held = i; hand = p; heat = max(heat, 0.6) }
    mutating func drag(to p: CGPoint) { hand = p }
    /// Let go with some speed (points a second) and it carries on for a moment.
    mutating func release(_ v: CGVector) {
        guard let i = held else { return }
        let most: CGFloat = 9; held = nil
        bodies[i].vx = min(most, max(-most, v.dx * Self.tick)); bodies[i].vy = min(most, max(-most, v.dy * Self.tick))
    }

    var moving: Bool { held != nil || heat > 0.25 || bodies.contains { abs($0.vx) + abs($0.vy) > 0.02 } }

    mutating func step() {
        let n = bodies.count
        guard n > 0 else { return }
        heat += ((held == nil ? 0 : 1) - heat) * (held == nil ? 0.006 : 0.05)
        var fx = [CGFloat](repeating: 0, count: n), fy = fx
        for i in 0..<n {
            for j in (i + 1)..<max(i + 1, n) {
                var dx = bodies[i].x - bodies[j].x, dy = bodies[i].y - bodies[j].y, d2 = dx * dx + dy * dy
                if d2 < 1 { dx = i % 2 == 0 ? 1 : -1; dy = j % 2 == 0 ? 0.5 : -0.5; d2 = 1.25 }
                let push = (bodies[i].node.kind == .lecture || bodies[j].node.kind == .lecture ? 900 : 2600) / d2, d = sqrt(d2)
                fx[i] += dx / d * push; fy[i] += dy / d * push; fx[j] -= dx / d * push; fy[j] -= dy / d * push
            }
        }
        for l in links {
            let dx = bodies[l.b].x - bodies[l.a].x, dy = bodies[l.b].y - bodies[l.a].y, d = max(sqrt(dx * dx + dy * dy), 1)
            let f = (d - (l.edge.lecture ? 55 : 85)) * 0.04 * CGFloat(min(3, l.edge.weight))
            fx[l.a] += dx / d * f; fy[l.a] += dy / d * f; fx[l.b] -= dx / d * f; fy[l.b] -= dy / d * f
        }
        for i in 0..<n {
            if i == held { bodies[i].vx = 0; bodies[i].vy = 0; bodies[i].x += (hand.x - bodies[i].x) * 0.35; bodies[i].y += (hand.y - bodies[i].y) * 0.35; continue }
            fx[i] -= bodies[i].x * 0.012; fy[i] -= bodies[i].y * 0.012 * (800.0 / 560)
            func next(_ v: CGFloat, _ f: CGFloat) -> CGFloat { min(9, max(-9, (v + f * heat * 0.12) * 0.9)) }
            bodies[i].vx = next(bodies[i].vx, fx[i]); bodies[i].vy = next(bodies[i].vy, fy[i])
            bodies[i].x += bodies[i].vx; bodies[i].y += bodies[i].vy
        }
    }
}
