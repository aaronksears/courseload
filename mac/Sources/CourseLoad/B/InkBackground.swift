import AppKit
import CoreImage
import QuartzCore
import SwiftUI

/// Big soft shapes that drift. Each is blurred once into a small picture, then moved by the
/// window server, so the app itself does almost nothing while they move.
final class InkLayer: CALayer {
    private let field = CALayer(), grain = CALayer()
    private var blobs: [CALayer] = []
    /// A smaller drop that follows the pointer under the page.
    private let trail = CALayer()
    private var inks: Inks?
    private static let ci = CIContext(options: [.workingFormat: CIFormat.RGBAh])
    static let base = CGSize(width: 1440, height: 900)
    static let paths: [CGPath] = {
        func p(_ f: (CGMutablePath) -> Void) -> CGPath { let m = CGMutablePath(); f(m); m.closeSubpath(); return m }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        return [
            p { $0.move(to: pt(-160, -160)); $0.addLine(to: pt(620, -160)); $0.addCurve(to: pt(210, 580), control1: pt(700, 240), control2: pt(540, 540)); $0.addCurve(to: pt(-160, 300), control1: pt(-100, 620), control2: pt(-160, 480)) },
            p { $0.addEllipse(in: CGRect(x: 840, y: -480, width: 860, height: 880)) },
            p { $0.move(to: pt(280, 1060)); $0.addCurve(to: pt(860, 500), control1: pt(310, 640), control2: pt(560, 440)); $0.addCurve(to: pt(1230, 1060), control1: pt(1160, 560), control2: pt(1260, 700)) },
            p { $0.move(to: pt(960, 1060)); $0.addCurve(to: pt(1620, 510), control1: pt(990, 680), control2: pt(1180, 480)); $0.addLine(to: pt(1620, 1060)) },
            p { $0.move(to: pt(-160, 620)); $0.addCurve(to: pt(410, 1060), control1: pt(120, 570), control2: pt(350, 670)); $0.addLine(to: pt(-160, 1060)) },
        ]
    }()

    override init() {
        super.init()
        masksToBounds = true
        addSublayer(field)
        for _ in Self.paths { let l = CALayer(); l.contentsGravity = .resize; field.addSublayer(l); blobs.append(l) }
        trail.contentsGravity = .resize; trail.opacity = 0; field.addSublayer(trail)
        // A trace of grain hides the steps in long, dark gradients.
        if let n = CIFilter(name: "CIRandomGenerator")?.outputImage?.applyingFilter("CIColorControls", parameters: ["inputSaturation": 0]),
           let img = Self.ci.createCGImage(n, from: CGRect(x: 0, y: 0, width: 256, height: 256)) {
            grain.backgroundColor = NSColor(patternImage: NSImage(cgImage: img, size: CGSize(width: 128, height: 128))).cgColor
        }
        grain.opacity = 0.022
        addSublayer(grain)
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSublayers() {
        super.layoutSublayers()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let k = max(bounds.width / Self.base.width, bounds.height / Self.base.height)
        field.bounds = CGRect(origin: .zero, size: Self.base)
        field.position = CGPoint(x: bounds.midX, y: bounds.midY)
        field.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        grain.frame = bounds
        CATransaction.commit()
    }

    func show(_ new: Inks) {
        guard new != inks else { return }
        let first = inks == nil
        inks = new
        CATransaction.begin(); CATransaction.setAnimationDuration(first ? 0 : 2.4)
        backgroundColor = NSColor(hex: new.paper).cgColor
        for (i, blob) in blobs.enumerated() {
            let (img, frame) = Self.render(Self.paths[i], NSColor(hex: new.shapes[i]).cgColor)
            if !first { let t = CATransition(); t.type = .fade; t.duration = 2.4; blob.add(t, forKey: "ink") }
            blob.contents = img
            if first { blob.frame = frame }
        }
        // One of the background's own colors, so words stay as easy to read over it.
        let (drop, frame) = Self.render(CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 330, height: 330), transform: nil), NSColor(hex: new.shapes[1]).cgColor)
        trail.contents = drop; if first { trail.bounds.size = frame.size }
        CATransaction.commit()
        if first { if resting { homes = blobs.map(\.position) } else { drift() } }
    }

    private static func render(_ path: CGPath, _ color: CGColor) -> (CGImage?, CGRect) {
        let blur: CGFloat = 60, s: CGFloat = 0.3
        let frame = path.boundingBox.insetBy(dx: -blur * 3, dy: -blur * 3)
        let w = Int(frame.width * s), h = Int(frame.height * s)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        // The layer is flipped to match the paths, so draw the picture upside down.
        ctx.translateBy(x: 0, y: frame.minY + frame.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(color.copy(alpha: 0.9)!); ctx.addPath(path); ctx.fillPath()
        let out = CIImage(cgImage: ctx.makeImage()!).applyingGaussianBlur(sigma: blur * s)
        return (ci.createCGImage(out, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA16, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!), frame)
    }

    /// Ten small steps a second while nothing is stirred. The drift is so slow and soft that it looks
    /// continuous, and the screen is redrawn far less often, which matters for the battery.
    private var clock: Timer?
    private var elapsed = 0.0
    private var homes: [CGPoint] = []
    private func drift() { homes = blobs.map(\.position); place(); start() }
    private func start() {
        clock?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in guard let self, !self.stirred else { return }; self.elapsed += 0.1; self.place() }
        t.tolerance = 0.02; RunLoop.main.add(t, forMode: .common); clock = t
    }
    private func place() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for (i, blob) in blobs.enumerated() where i < homes.count {
            let d = Double(i), x = [60.0, -75, 70, -60, 55][i], y = [40.0, 50, -45, -50, -35][i]
            blob.position = CGPoint(x: homes[i].x + x * sin(elapsed * 2 * .pi / (76 + d * 14)) + push[i].x, y: homes[i].y + y * sin(elapsed * 2 * .pi / (102 - d * 10)) + push[i].y)
        }
        trail.position = drop; trail.opacity = Float(shine)
        CATransaction.commit()
    }
    private(set) var resting = false
    func rest(_ on: Bool) {
        guard on != resting else { return }
        resting = on
        if on { clock?.invalidate(); clock = nil; stirred = false } else { start() }
    }

    // MARK: answering the pointer

    /// How far each shape is from where it would drift, and how fast it's going.
    private var push = [CGPoint](repeating: .zero, count: 5), pace = [CGVector](repeating: .zero, count: 5)
    private var lean = CGPoint.zero
    private var hand: CGPoint?
    private var drop = CGPoint.zero, dropSpeed = CGVector.zero, shine = 0.0
    /// Something is still moving because of you, so every frame counts.
    private(set) var stirred = false
    var stirring: (() -> Void)?
    /// Near shapes follow the pointer further than far ones, which gives the background depth.
    private static let depth: [CGFloat] = [70, 118, 92, 54, 104]

    private func inField(_ p: CGPoint) -> CGPoint { let k = max(0.01, field.affineTransform().a); return CGPoint(x: (p.x - bounds.midX) / k + Self.base.width / 2, y: (p.y - bounds.midY) / k + Self.base.height / 2) }
    private func wake() { if !stirred { stirred = true; stirring?() } }

    /// The pointer moved. Shapes lean after it, and the ones it passes over are carried along.
    func pointer(_ p: CGPoint?) {
        guard !resting else { return }
        guard let p else { hand = nil; lean = .zero; wake(); return }
        let new = inField(p)
        lean = CGPoint(x: p.x / max(1, bounds.width) * 2 - 1, y: p.y / max(1, bounds.height) * 2 - 1)
        if let old = hand { let dx = new.x - old.x, dy = new.y - old.y; if hypot(dx, dy) < 400 { shove(at: new, reach: 420) { _ in CGVector(dx: dx * 1.1, dy: dy * 1.1) } } } else if shine < 0.05 { drop = new }
        hand = new; wake()
    }
    /// A click pushes the shapes around it outward, like a finger pressed into water.
    func press(_ p: CGPoint) {
        guard !resting else { return }
        shove(at: inField(p), reach: 520) { away in CGVector(dx: away.dx * 210, dy: away.dy * 210) }
        shine = 1; wake()
    }
    /// Scrolling carries everything along a little, near shapes more than far ones.
    func scrolled(_ dy: CGFloat) {
        guard !resting else { return }
        for i in pace.indices { pace[i].dy += max(-60, min(60, dy)) * Self.depth[i] / 46 }
        wake()
    }
    private func shove(at p: CGPoint, reach: CGFloat, _ by: (CGVector) -> CGVector) {
        for (i, b) in blobs.enumerated() {
            // Measured from the shape's edge: they're so big that their middles are often outside the window.
            let dx = b.position.x - p.x, dy = b.position.y - p.y, d = max(1, hypot(dx, dy)), gap = max(0, d - min(b.bounds.width, b.bounds.height) * 0.28)
            let near = exp(-(gap * gap) / (2 * reach * reach)), v = by(CGVector(dx: dx / d, dy: dy / d))
            pace[i].dx += v.dx * near; pace[i].dy += v.dy * near
        }
    }
    /// One frame of springs. False once everything has settled, and the slow clock takes over again.
    func advance(_ dt: Double) -> Bool {
        guard stirred, !resting else { return false }
        elapsed += dt
        var busy = false
        for i in push.indices {
            let ax = (lean.x * Self.depth[i] - push[i].x) * 14 - pace[i].dx * 4.4, ay = (lean.y * Self.depth[i] * 0.75 - push[i].y) * 14 - pace[i].dy * 4.4
            pace[i].dx += ax * dt; pace[i].dy += ay * dt
            let v = hypot(pace[i].dx, pace[i].dy); if v > 900 { pace[i].dx *= 900 / v; pace[i].dy *= 900 / v }
            push[i].x += pace[i].dx * dt; push[i].y += pace[i].dy * dt
            if v > 1.5 || abs(ax) + abs(ay) > 6 { busy = true }
        }
        if let hand {
            dropSpeed.dx += ((hand.x - drop.x) * 60 - dropSpeed.dx * 13) * dt; dropSpeed.dy += ((hand.y - drop.y) * 60 - dropSpeed.dy * 13) * dt
            drop.x += dropSpeed.dx * dt; drop.y += dropSpeed.dy * dt
            if hypot(dropSpeed.dx, dropSpeed.dy) > 2 { busy = true }
        }
        let want = hand == nil ? 0 : 0.8
        if abs(want - shine) > 0.01 { shine += (want - shine) * min(1, dt * 3.5); busy = true }
        place()
        stirred = busy
        return busy
    }

    /// A drop of a class's ink that spreads out and fades, when something is finished.
    func drop(at p: CGPoint, color: CGColor) {
        guard !resting else { return }
        press(p)
        let g = CAGradientLayer()
        g.type = .radial; g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 1, y: 1)
        g.colors = [color.copy(alpha: 0.15)!, color.copy(alpha: 0.75)!, color.copy(alpha: 0)!]; g.locations = [0, 0.55, 1]
        g.bounds = CGRect(x: 0, y: 0, width: 900, height: 900); g.position = p; g.opacity = 0
        insertSublayer(g, below: grain)
        CATransaction.begin(); CATransaction.setCompletionBlock { g.removeFromSuperlayer() }
        let s = CABasicAnimation(keyPath: "transform.scale"); s.fromValue = 0.08; s.toValue = 1.15
        let o = CAKeyframeAnimation(keyPath: "opacity"); o.values = [0, 1, 0]; o.keyTimes = [0, 0.15, 1]
        let grp = CAAnimationGroup(); grp.animations = [s, o]; grp.duration = 1.9; grp.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.8, 0.3, 1)
        g.add(grp, forKey: nil)
        CATransaction.commit()
    }
}

extension Notification.Name { static let inkDrop = Notification.Name("inkDrop") }

final class InkView: NSView {
    let ink = InkLayer()
    private var watchers: [Any] = []
    override var isFlipped: Bool { true }
    override func makeBackingLayer() -> CALayer { ink }
    init() { super.init(frame: .zero); wantsLayer = true; layerContentsRedrawPolicy = .never }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
        guard let w = window, watchers.isEmpty else { return }
        w.acceptsMouseMovedEvents = true
        let c = NotificationCenter.default
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didChangeOcclusionStateNotification] {
            watchers.append(c.addObserver(forName: n, object: w, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } })
        }
        ink.stirring = { [weak self] in self?.run() }
        watchers.append(NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .leftMouseDown, .scrollWheel, .mouseExited]) { [weak self] e in
            if let self, e.window == self.window {
                let p = self.convert(e.locationInWindow, from: nil)
                switch e.type {
                case .leftMouseDown: self.ink.press(p)
                case .scrollWheel: self.ink.scrolled(e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 1 : 8))
                case .mouseExited: if !self.bounds.contains(p) { self.ink.pointer(nil) }
                default: self.ink.pointer(p)
                }
            }
            return e
        } as Any)
        watchers.append(c.addObserver(forName: .inkDrop, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, let w = self.window, w.isKeyWindow, let hex = n.object as? UInt32 else { return }
                self.ink.drop(at: self.convert(w.mouseLocationOutsideOfEventStream, from: nil), color: NSColor(hex: hex).cgColor)
            }
        })
        settle()
    }
    private var frames: CADisplayLink?
    private var last: CFTimeInterval = 0
    /// Every frame, but only while the background is answering you.
    private func run() {
        if frames == nil { frames = displayLink(target: self, selector: #selector(tick)); frames?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60); frames?.add(to: .main, forMode: .common) }
        last = 0; frames?.isPaused = false
    }
    @objc private func tick(_ l: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.04, l.timestamp - last); last = l.timestamp
        if !ink.advance(dt) { l.isPaused = true }
    }
    private func settle() {
        guard let w = window else { return }
        ink.rest(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !w.isKeyWindow || !w.occlusionState.contains(.visible))
    }
}
struct InkBackground: NSViewRepresentable {
    var inks: Inks
    func makeNSView(context: Context) -> InkView { let v = InkView(); v.ink.show(inks); return v }
    func updateNSView(_ v: InkView, context: Context) { v.ink.show(inks) }
}
