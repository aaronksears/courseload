import AppKit
import CoreImage
import QuartzCore
import SwiftUI

/// The moving background. Each shape is blurred once into a small picture, then moved by the
/// window server, so the app itself does almost nothing while they move.
final class InkLayer: CALayer {
    private let field = CALayer(), grain = CALayer()
    /// A shape on screen, with habits of its own, so no two move alike.
    private struct Blob {
        var layer = CALayer(), piece: Backdrop.Piece, home = CGPoint.zero
        /// Where in its drift it starts, and how it takes a nudge: how much of it, and turned which way.
        var start = (0..<4).map { _ in Double.random(in: 0..<(2 * .pi)) }, ease = CGFloat.random(in: 0.35...1), turn = CGFloat.random(in: -1.3...1.3), scroll = CGFloat.random(in: -1...1)
        var push = CGPoint.zero, pace = CGVector.zero
    }
    private var blobs: [Blob] = []
    /// A smaller drop that wanders after the pointer under the page.
    private let trail = CALayer()
    private var inks: Inks?, scene = Backdrop.ink, tune = Tune()
    /// The drawn backgrounds (Film.swift) take the shapes' place.
    private var film: FilmLayer?
    private static let ci = CIContext(options: [.workingFormat: CIFormat.RGBAh])
    static let base = Backdrop.base

    override init() {
        super.init()
        masksToBounds = true
        addSublayer(field)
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
        film?.fit(bounds, contentsScale, at: elapsed)
        CATransaction.commit()
    }

    func show(_ new: Inks, _ next: Backdrop, _ set: Tune) {
        let first = inks == nil, changed = first || next != scene, colors = changed || new != inks, tuned = set != tune
        guard colors || tuned else { return }
        inks = new; scene = next; tune = set
        CATransaction.begin(); CATransaction.setAnimationDuration(first || !colors ? 0 : changed ? 0.6 : 2.4)
        defer { CATransaction.commit(); if changed || tuned { run() } }
        backgroundColor = NSColor(hex: next.film ? new.film[0] : new.paper).cgColor
        grain.isHidden = next.drawn != nil; field.opacity = Float(set.opacity)
        show(film: next, new, fade: first || !colors ? 0 : changed ? 0.6 : 2.4)
        if changed {
            // The old shapes fade out while the new ones fade in.
            for b in blobs { let l = b.layer; l.opacity = 0; DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { l.removeFromSuperlayer() } }
            blobs = next.pieces.map { Blob(piece: $0) }
            for b in blobs { b.layer.contentsGravity = .resize; field.insertSublayer(b.layer, below: trail) }
        }
        for i in blobs.indices {
            let b = blobs[i], (img, frame) = Self.render(b.piece, NSColor(hex: new.shown(b.piece.color, set)).cgColor, set)
            if !first, colors { let t = CATransition(); t.type = .fade; t.duration = changed ? 0.6 : 2.4; b.layer.add(t, forKey: "ink") }
            b.layer.contents = img
            if changed { CATransaction.begin(); CATransaction.setDisableActions(true); b.layer.frame = frame; blobs[i].home = b.layer.position; CATransaction.commit() } else { b.layer.bounds.size = frame.size }
        }
        // One of the background's own colors, so words stay as easy to read over it.
        let (drop, frame) = Self.render(.init(path: CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 330, height: 330), transform: nil), color: 1, blur: 60, sway: .zero, period: 1), NSColor(hex: new.shown(1, set)).cgColor, Tune())
        trail.contents = drop; if first { trail.bounds.size = frame.size }
        if changed { place(); if !answers { stirred = false; hand = nil } }
    }
    /// A new picture fades in over the old one. Moving a slider only redraws the one that's there.
    private func show(film next: Backdrop, _ inks: Inks, fade: Double) {
        guard next.drawn != nil else { if let old = film { film = nil; old.leave(fade) }; return }
        if let film, fade == 0 { film.look = .init(scene: next, inks: inks, tune: tune); film.draw(at: elapsed); return }
        guard let new = FilmLayer(.init(scene: next, inks: inks, tune: tune)) else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let old = film; film = new
        if let old { insertSublayer(new, above: old) } else { insertSublayer(new, above: field) }
        new.fit(bounds, contentsScale, at: elapsed)
        CATransaction.commit()
        if fade > 0 { let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = fade; new.add(a, forKey: "in") }
        // The old one stays whole underneath until it's covered.
        if let old { DispatchQueue.main.asyncAfter(deadline: .now() + fade) { old.removeFromSuperlayer() } }
    }
    /// The slow clock runs only when there is something to move.
    private func run() { if !resting, scene.moves, tune.speed > 0 { if clock == nil { start() } } else { clock?.invalidate(); clock = nil } }

    private static func render(_ p: Backdrop.Piece, _ color: CGColor, _ tune: Tune) -> (CGImage?, CGRect) {
        var p = p; p.blur *= 0.55 + tune.softness
        // Shapes this soft need little detail, but smooth steps of color.
        let s: CGFloat = 0.3, space = CGColorSpace(name: CGColorSpace.sRGB)!
        let frame = p.path.boundingBoxOfPath.insetBy(dx: -p.blur * 3, dy: -p.blur * 3)
        let w = Int(frame.width * s), h = Int(frame.height * s)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -frame.minX, y: -frame.minY)
        // The layer is flipped to match the paths, so draw the picture upside down.
        ctx.translateBy(x: 0, y: frame.minY + frame.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(color.copy(alpha: p.alpha)!); ctx.addPath(p.path); ctx.fillPath()
        let out = CIImage(cgImage: ctx.makeImage()!).applyingGaussianBlur(sigma: p.blur * s)
        return (ci.createCGImage(out, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA16, colorSpace: space), frame)
    }

    /// Ten small steps a second while nothing is stirred. The drift is so slow and soft that it looks
    /// continuous, and the screen is redrawn far less often, which matters for the battery.
    private var clock: Timer?
    private var elapsed = 40.0
    private func start() {
        clock?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in guard let self, !self.stirred else { return }; self.elapsed += 0.1 * self.pace; self.place() }
        t.tolerance = 0.02; RunLoop.main.add(t, forMode: .common); clock = t
    }
    /// The film backgrounds have less to them, so they drift a little faster.
    private var pace: Double { tune.speed / 0.4 * (scene.film ? 1.7 : 1) }
    private func place() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        film?.draw(at: elapsed)
        for b in blobs {
            // Two slow waves that never line up again, so it wanders instead of going back and forth.
            let t = elapsed * 2 * .pi / b.piece.period, s = b.start
            let x = sin(t + s[0]) * 0.65 + sin(t * 0.618 + s[1]) * 0.35, y = sin(t * 0.83 + s[2]) * 0.65 + sin(t * 0.531 + s[3]) * 0.35
            b.layer.position = CGPoint(x: b.home.x + b.piece.sway.width * x + b.push.x, y: b.home.y + b.piece.sway.height * y + b.push.y)
        }
        trail.position = drop; trail.opacity = Float(shine)
        CATransaction.commit()
    }
    private(set) var resting = false
    func rest(_ on: Bool) {
        guard on != resting else { return }
        resting = on
        if on { stirred = false }
        run()
    }

    // MARK: answering the pointer

    private var hand: CGPoint?
    private var drop = CGPoint.zero, dropSpeed = CGVector.zero, shine = 0.0
    /// Something is still moving because of you.
    private(set) var stirred = false
    var stirring: (() -> Void)?

    private func inField(_ p: CGPoint) -> CGPoint { let k = max(0.01, field.affineTransform().a); return CGPoint(x: (p.x - bounds.midX) / k + Self.base.width / 2, y: (p.y - bounds.midY) / k + Self.base.height / 2) }
    private func wake() { if !stirred { stirred = true; stirring?() } }
    /// Only Soft Shapes answers you. The others just drift.
    private var answers: Bool { scene == .ink }
    private var asleep: Bool { resting || !answers }

    /// The pointer moved. Only shapes near it are nudged, each a different amount and off to its own side.
    func pointer(_ p: CGPoint?) {
        guard !asleep else { return }
        guard let p else { hand = nil; wake(); return }
        let new = inField(p)
        if let old = hand { let dx = new.x - old.x, dy = new.y - old.y; if hypot(dx, dy) < 400 { nudge(at: new, reach: 260) { _ in CGVector(dx: dx * 0.3, dy: dy * 0.3) } } } else if shine < 0.05 { drop = new }
        hand = new; wake()
    }
    /// A click eases the shapes around it outward.
    func press(_ p: CGPoint) {
        guard !asleep else { return }
        nudge(at: inField(p), reach: 340) { away in CGVector(dx: away.dx * 46, dy: away.dy * 46) }
        wake()
    }
    /// Scrolling stirs them a little: some up, some down.
    func scrolled(_ dy: CGFloat) {
        guard !asleep else { return }
        for i in blobs.indices { blobs[i].pace.dy += max(-40, min(40, dy)) * blobs[i].scroll * 0.16 }
        wake()
    }
    private func nudge(at p: CGPoint, reach: CGFloat, _ by: (CGVector) -> CGVector) {
        for i in blobs.indices {
            // Measured from the shape's edge: they're so big that their middles are often outside the window.
            let b = blobs[i], at = b.layer.position, dx = at.x - p.x, dy = at.y - p.y, d = max(1, hypot(dx, dy)), gap = max(0, d - min(b.layer.bounds.width, b.layer.bounds.height) * 0.28)
            let near = exp(-(gap * gap) / (2 * reach * reach)) * b.ease, v = by(CGVector(dx: dx / d, dy: dy / d)), c = cos(b.turn), s = sin(b.turn)
            blobs[i].pace.dx += (v.dx * c - v.dy * s) * near; blobs[i].pace.dy += (v.dx * s + v.dy * c) * near
        }
    }
    /// One frame. Every shape glides back on a slack, heavy spring. False once everything has settled, and the slow clock takes over again.
    func advance(_ dt: Double) -> Bool {
        guard stirred, !asleep else { return false }
        elapsed += dt * pace
        var busy = false
        for i in blobs.indices {
            var v = blobs[i].pace, p = blobs[i].push
            v.dx += (-p.x * 0.9 - v.dx * 1.9) * dt; v.dy += (-p.y * 0.9 - v.dy * 1.9) * dt
            let fast = hypot(v.dx, v.dy); if fast > 90 { v.dx *= 90 / fast; v.dy *= 90 / fast }
            p.x += v.dx * dt; p.y += v.dy * dt
            blobs[i].pace = v; blobs[i].push = p
            if fast > 1.2 || hypot(p.x, p.y) > 1.5 { busy = true }
        }
        if let hand {
            dropSpeed.dx += ((hand.x - drop.x) * 7 - dropSpeed.dx * 5) * dt; dropSpeed.dy += ((hand.y - drop.y) * 7 - dropSpeed.dy * 5) * dt
            drop.x += dropSpeed.dx * dt; drop.y += dropSpeed.dy * dt
            if hypot(dropSpeed.dx, dropSpeed.dy) > 2 { busy = true }
        }
        let want = hand == nil ? 0 : 0.5
        if abs(want - shine) > 0.01 { shine += (want - shine) * min(1, dt * 1.6); busy = true }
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
    /// Thirty frames a second is plenty for something this slow, and leaves the rest of the time to the page.
    private func run() {
        if frames == nil { frames = displayLink(target: self, selector: #selector(tick)); frames?.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 40, preferred: 30); frames?.add(to: .main, forMode: .common) }
        last = 0; frames?.isPaused = false
    }
    @objc private func tick(_ l: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.06, l.timestamp - last); last = l.timestamp
        if !ink.advance(dt) { l.isPaused = true }
    }
    private func settle() {
        guard let w = window else { return }
        ink.rest(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !w.isKeyWindow || !w.occlusionState.contains(.visible))
    }
}
struct InkBackground: NSViewRepresentable {
    var inks: Inks, scene = Backdrop.ink, tune = Tune()
    func makeNSView(context: Context) -> InkView { let v = InkView(); v.ink.show(inks, scene, tune); return v }
    func updateNSView(_ v: InkView, context: Context) { v.ink.show(inks, scene, tune) }
}
