import AppKit
import SwiftUI

/// What the concept map is doing right now: the physics, and which part of it you're looking at.
@MainActor @Observable
final class MapStage {
    /// Goes up once for every frame that changed something.
    private(set) var frame = 0
    private(set) var over: String?
    private(set) var grabbing = false
    @ObservationIgnored private(set) var sim = MapSim()
    @ObservationIgnored private(set) var scale: CGFloat = 1
    @ObservationIgnored private(set) var shift = CGPoint.zero
    /// How brightly each topic shows, eased toward 1 or dim.
    @ObservationIgnored private(set) var bright: [CGFloat] = []
    @ObservationIgnored var picked: String? { didSet { if picked != oldValue { reveal(); wake() } } }
    @ObservationIgnored var still = false
    @ObservationIgnored weak var pad: MapPad?
    @ObservationIgnored private var graph: TopicGraph?
    @ObservationIgnored private var size = CGSize.zero
    /// Where the view is gliding to, and the speed it was thrown with.
    @ObservationIgnored private var goal: (scale: CGFloat, shift: CGPoint)?
    @ObservationIgnored private var thrown = CGVector.zero
    /// Until you move the map yourself, it keeps fitting its window.
    @ObservationIgnored private var mine = false
    @ObservationIgnored private var owed = 0.0

    func load(_ g: TopicGraph) {
        graph = g; sim.load(g, still: still); bright = sim.bodies.map { _ in 1 }
        if !mine { (scale, shift) = fit }
        wake()
    }
    func resize(_ s: CGSize) { guard s != size else { return }; size = s; if !mine { (scale, shift) = fit; goal = nil }; frame += 1 }

    /// The whole map, clear of the open topic's side whether or not one is open, so it never jumps.
    private var fit: (CGFloat, CGPoint) {
        guard let g = graph, !g.nodes.isEmpty, size.width > 1 else { return (1, CGPoint(x: size.width / 2, y: size.height / 2)) }
        let xs = g.nodes.map(\.x), ys = g.nodes.map(\.y), lo = CGPoint(x: xs.min()!, y: ys.min()!), hi = CGPoint(x: xs.max()!, y: ys.max()!)
        let room = CGSize(width: max(120, size.width - (size.width > 620 ? 300 : 0) - 130), height: max(120, size.height - 130))
        let k = min(2.4, room.width / max(1, hi.x - lo.x), room.height / max(1, hi.y - lo.y))
        return (k, CGPoint(x: room.width / 2 + 65 - (lo.x + hi.x) / 2 * k, y: size.height / 2 - (lo.y + hi.y) / 2 * k))
    }
    func showAll() { mine = false; thrown = .zero; goal = fit; wake() }

    func screen(_ b: MapSim.Body) -> CGPoint { CGPoint(x: shift.x + b.x * scale, y: shift.y + b.y * scale) }
    private func world(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - shift.x) / scale, y: (p.y - shift.y) / scale) }
    /// Dots grow a little as you zoom in, but not as fast as the space between them.
    func width(_ n: TopicGraph.Node) -> CGFloat { (n.kind == .lecture ? 9 : n.r * 1.7) * min(1.7, max(0.6, sqrt(scale / max(0.01, fit.0)))) }
    /// Names step back when you zoom far out.
    var names: CGFloat { min(1, max(0, (scale / max(0.01, fit.0) - 0.42) / 0.2)) }

    /// The topic under a point: its dot first, then its name.
    func hit(_ p: CGPoint) -> Int? {
        var best: (Int, CGFloat)?
        for (i, b) in sim.bodies.enumerated() {
            let at = screen(b), d = hypot(at.x - p.x, at.y - p.y)
            if d <= max(12, width(b.node) / 2 + 7), d < best?.1 ?? .infinity { best = (i, d) }
        }
        if let best { return best.0 }
        guard names > 0.5 else { return nil }
        return sim.bodies.firstIndex { b in
            let at = screen(b), y = p.y - at.y - width(b.node) / 2
            return y > 0 && y < 22 && abs(p.x - at.x) < min(65, CGFloat(b.node.label.count) * 3.3 + 5)
        }
    }

    // MARK: what the pointer does

    func hover(_ p: CGPoint?) { let new = p.flatMap(hit).map { sim.bodies[$0].node.id }; if new != over { over = new; wake() } }
    func grab(_ i: Int, at p: CGPoint) { grabbing = true; sim.grab(i, at: world(p)); wake() }
    func drag(to p: CGPoint) { sim.drag(to: world(p)); wake() }
    func drop(_ v: CGVector) { grabbing = false; sim.release(CGVector(dx: v.dx / scale, dy: v.dy / scale)); wake() }
    func pan(_ dx: CGFloat, _ dy: CGFloat, by hand: Bool = false) { mine = true; goal = nil; thrown = .zero; grabbing = hand; shift.x += dx; shift.y += dy; wake() }
    /// The mouse went down: a map still gliding from a throw stops under it.
    func catchIt(hand: Bool) { thrown = .zero; grabbing = hand; frame += 1 }
    func panned(_ v: CGVector) { grabbing = false; if !still, hypot(v.dx, v.dy) > 60 { thrown = v }; wake() }
    func zoom(_ k: CGFloat, at p: CGPoint) { (scale, shift) = zoomed(k, at: p); mine = true; goal = nil; thrown = .zero; wake() }
    /// The buttons zoom about the middle, gliding.
    func step(_ k: CGFloat) { goal = zoomed(k, at: CGPoint(x: size.width / 2, y: size.height / 2), from: goal); mine = true; thrown = .zero; wake() }
    private func zoomed(_ k: CGFloat, at p: CGPoint, from: (scale: CGFloat, shift: CGPoint)? = nil) -> (CGFloat, CGPoint) {
        let s = from?.scale ?? scale, o = from?.shift ?? shift, new = min(fit.0 * 5, max(fit.0 * 0.35, s * k))
        return (new, CGPoint(x: p.x - (p.x - o.x) * new / s, y: p.y - (p.y - o.y) * new / s))
    }
    /// A topic picked in the list slides into view if it's off to the side.
    private func reveal() {
        guard let picked, let i = sim.index(picked), size.width > 1 else { return }
        let p = screen(sim.bodies[i]), right = size.width - (size.width > 620 ? 320 : 50)
        guard p.x < 50 || p.x > right || p.y < 50 || p.y > size.height - 60 else { return }
        mine = true; thrown = .zero; goal = (scale, CGPoint(x: shift.x + right / 2 - p.x, y: shift.y + size.height / 2 - p.y))
    }

    // MARK: frames

    func wake() { frame += 1; pad?.run() }
    /// Moves everything on by one frame. False once nothing moves any more, and the clock stops.
    func advance(_ dt: Double) -> Bool {
        owed = min(owed + dt, 1.0 / 20)
        while owed >= MapSim.tick { owed -= MapSim.tick; if sim.moving { sim.step() } }
        if let g = goal {
            let e = still ? 1 : 1 - pow(0.0004, dt * 1.6)
            scale += (g.scale - scale) * e; shift.x += (g.shift.x - shift.x) * e; shift.y += (g.shift.y - shift.y) * e
            if abs(g.scale - scale) < 0.001, hypot(g.shift.x - shift.x, g.shift.y - shift.y) < 0.3 { (scale, shift) = g; goal = nil }
        } else if thrown != .zero {
            shift.x += thrown.dx * dt; shift.y += thrown.dy * dt
            let k = pow(0.02, dt); thrown.dx *= k; thrown.dy *= k; if hypot(thrown.dx, thrown.dy) < 8 { thrown = .zero }
        }
        let focus = over ?? picked, near = focus.flatMap { f in sim.index(f).flatMap { _ in graph?.neighborhood(f) } }
        var fading = false
        for i in bright.indices {
            let want: CGFloat = near.map { $0.contains(sim.bodies[i].node.id) ? 1 : 0.32 } ?? 1
            if abs(want - bright[i]) > 0.01 { bright[i] += (want - bright[i]) * min(1, dt * 14); fading = true } else { bright[i] = want }
        }
        frame += 1
        return sim.moving || goal != nil || thrown != .zero || fading
    }
}

/// Everything the mouse and trackpad do on the map. SwiftUI has no scrolling or two-finger moves of its own.
final class MapPad: NSView {
    weak var stage: MapStage?
    var click: ((TopicGraph.Node?) -> Void)?
    private var clock: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var down: (at: CGPoint, node: Int?)?
    private var dragging = false
    private var before = CGPoint.zero
    private var trail: [(CGPoint, TimeInterval)] = []
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func run() {
        if clock == nil { clock = displayLink(target: self, selector: #selector(tick)); clock?.add(to: .main, forMode: .common) }
        if clock?.isPaused != false || last == 0 { last = 0; clock?.isPaused = false }
    }
    @objc private func tick(_ c: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.05, c.timestamp - last); last = c.timestamp
        if stage?.advance(dt) != true { c.isPaused = true; last = 0 }
    }
    override func viewDidMoveToWindow() { if window == nil { clock?.invalidate(); clock = nil } else { run() } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }
    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }

    override func mouseMoved(with e: NSEvent) { stage?.hover(at(e)) }
    override func mouseExited(with e: NSEvent) { if down == nil { stage?.hover(nil) } }
    override func mouseDown(with e: NSEvent) {
        if e.clickCount == 2, stage?.hit(at(e)) == nil { stage?.showAll(); return }
        let p = at(e); down = (p, stage?.hit(p)); before = p; dragging = false; trail = [(p, e.timestamp)]
        stage?.catchIt(hand: down?.node == nil)
    }
    override func mouseDragged(with e: NSEvent) {
        guard let down, let stage else { return }
        let p = at(e)
        if !dragging { guard hypot(p.x - down.at.x, p.y - down.at.y) > 3 else { return }; dragging = true; if let i = down.node { stage.grab(i, at: p) } }
        if down.node != nil { stage.drag(to: p) } else { stage.pan(p.x - before.x, p.y - before.y, by: true) }
        before = p; trail.append((p, e.timestamp)); trail.removeAll { e.timestamp - $0.1 > 0.09 }
    }
    override func mouseUp(with e: NSEvent) {
        guard let down, let stage else { return }
        self.down = nil
        let v = trail.first.map { f -> CGVector in let t = e.timestamp - f.1; return t > 0.008 ? CGVector(dx: (before.x - f.0.x) / t, dy: (before.y - f.0.y) / t) : .zero } ?? .zero
        if !dragging { stage.panned(.zero); click?(down.node.map { stage.sim.bodies[$0].node }) } else if down.node != nil { stage.drop(v) } else { stage.panned(v) }
        stage.hover(at(e))
    }
    /// Two fingers move the map. A mouse's wheel, or Command, zooms toward the pointer.
    override func scrollWheel(with e: NSEvent) {
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
            let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY * 0.01 : e.scrollingDeltaY * 0.12
            stage?.zoom(exp(min(0.4, max(-0.4, d))), at: at(e))
        } else { stage?.pan(e.scrollingDeltaX, e.scrollingDeltaY) }
        stage?.hover(at(e))
    }
    override func magnify(with e: NSEvent) { stage?.zoom(1 + e.magnification, at: at(e)) }
    override func smartMagnify(with e: NSEvent) { stage?.showAll() }
}
private struct Pad: NSViewRepresentable {
    var stage: MapStage, click: (TopicGraph.Node?) -> Void
    func makeNSView(context: Context) -> MapPad { let v = MapPad(); v.stage = stage; v.click = click; stage.pad = v; return v }
    func updateNSView(_ v: MapPad, context: Context) { v.click = click }
}

/// The concept map: a dot for each topic, bigger the more it was stressed, joined where they connect.
/// Drag a topic and the rest follow. Drag anywhere else to move around.
struct TopicMap<M: View, C: View>: View {
    @Environment(\.accessibilityReduceMotion) private var still
    var data: ClassTopicsData, color: String?, seed: String, withLectures: Bool
    @Binding var picked: String?
    var open: (String, Double?) -> Void
    @ViewBuilder var menu: M
    @ViewBuilder var card: C
    @State private var stage = MapStage()
    @State private var nodes: [TopicGraph.Node] = []

    /// What the map was drawn from, so it's only worked out again when that changes.
    private var version: String { "\(data.topics.map { $0.id + "\($0.level)" + $0.name }.joined())|\(data.links.count)|\(withLectures)" }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Pad(stage: stage, click: click).pointerStyle(stage.grabbing ? .grabActive : stage.over != nil ? .link : .grabIdle).accessibilityHidden(true)
            MapDrawing(stage: stage, nodes: nodes, color: color, picked: picked, choose: click).allowsHitTesting(false)
            VStack(alignment: .trailing, spacing: 12) {
                HStack(spacing: 8) {
                    RoundButton("Zoom Out", "minus") { stage.step(1 / 1.35) }
                    RoundButton("Zoom In", "plus") { stage.step(1.35) }
                    RoundMenu(name: "Topic options") { Button("Fit the Map") { stage.showAll() }; menu }
                }
                card
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).onGeometryChange(for: CGSize.self) { $0.size } action: { stage.resize($0) }
        .background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line).allowsHitTesting(false) }.clipShape(.rect(cornerRadius: 18))
        .onChange(of: picked, initial: true) { stage.picked = $1 }
        .task(id: version) {
            let d = data, s = seed, w = withLectures, g = await Task.detached { TopicGraph.layout(.build(d, withLectures: w), seed: s) }.value
            guard !Task.isCancelled else { return }
            stage.still = still; nodes = g.nodes; stage.load(g)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Concept map")
    }
    private func click(_ n: TopicGraph.Node?) {
        guard let n else { picked = nil; return }
        if let r = n.recordingId { open(r, nil) } else { picked = picked == n.id ? nil : n.id }
    }
}

/// Redrawn every frame while something moves, and not at all otherwise.
private struct MapDrawing: View {
    var stage: MapStage, nodes: [TopicGraph.Node], color: String?, picked: String?, choose: (TopicGraph.Node?) -> Void
    var body: some View {
        let _ = stage.frame
        Canvas { c, _ in
            let sim = stage.sim, at = sim.bodies.map(stage.screen), over = stage.over, focus = over ?? picked, names = stage.names
            for l in sim.links {
                let lit = focus != nil && (l.edge.source == focus || l.edge.target == focus)
                var p = Path(); p.move(to: at[l.a]); p.addLine(to: at[l.b])
                c.stroke(p, with: .color(lit ? Ink.accent.opacity(0.75) : Ink.ink.opacity(0.18 * min(stage.bright[l.a], stage.bright[l.b]))), lineWidth: lit ? 2 : l.edge.lecture ? 0.8 : 1.3)
            }
            for (i, b) in sim.bodies.enumerated() {
                let n = b.node, r = stage.width(n) / 2, p = at[i], show = stage.bright[i], on = n.id == picked
                func ring(_ by: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r - by, y: p.y - r - by, width: (r + by) * 2, height: (r + by) * 2)) }
                c.fill(ring(0), with: .color((n.kind == .lecture ? Ink.quiet.opacity(0.7) : Ink.tint(color).opacity(0.4 + Double(n.level) / 100 * 0.6)).opacity(show)))
                if on { c.stroke(ring(4.5), with: .color(Ink.accent), lineWidth: 3) } else if over == n.id { c.stroke(ring(4), with: .color(Ink.accent.opacity(0.5)), lineWidth: 2) }
                if let name = c.resolveSymbol(id: n.id) {
                    var d = c; d.opacity = show * (n.id == focus ? 1 : names); d.draw(name, at: CGPoint(x: p.x, y: p.y + r + (on ? 9 : 4)), anchor: .top)
                }
            }
        } symbols: {
            ForEach(nodes, id: \.id) { n in
                Text(n.label).font(.system(size: n.kind == .lecture ? 11 : 12, weight: n.id == picked ? .bold : .medium)).foregroundStyle(n.kind == .lecture ? Ink.quiet : Ink.ink).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 5).background(Color(0xF4F5FC, 0x1F2233).opacity(0.82), in: .rect(cornerRadius: 6)).frame(width: 130).tag(n.id)
            }
        }
        .accessibilityChildren {
            ForEach(nodes, id: \.id) { n in
                Button(n.label) { choose(n) }.accessibilityValue(n.kind == .lecture ? "Lecture" : TopicWords.levelLabel(n.level)).accessibilityAddTraits(n.id == picked ? .isSelected : [])
            }
        }
    }
}
