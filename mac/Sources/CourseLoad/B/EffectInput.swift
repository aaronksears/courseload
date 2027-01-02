import AppKit
import SwiftUI

/// Runs the home page's effect in a Mac window: its clock, and the pointer. It takes a click only when there's snow under it, so the cards work as always.
final class EffectInputView: NSView {
    var stage: EffectStage
    /// The page is on screen, and nothing lies over this spot of it.
    var shown = true { didSet { if shown != oldValue { settle() } } }
    var clear: (CGPoint) -> Bool = { _ in true }
    private var watchers: [(NotificationCenter, Any)] = [], keys: Any?, frames: CADisplayLink?, last: CFTimeInterval = 0, over = false
    /// Where the pointer was before, to tell how fast it's going.
    private var was: CGPoint?

    init(_ s: EffectStage) { stage = s; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for (c, w) in watchers { c.removeObserver(w) }; watchers = []
        if let keys { NSEvent.removeMonitor(keys) }; keys = nil
        frames?.invalidate(); frames = nil
        guard let w = window else { stage.awake = false; if over { NSCursor.arrow.set(); over = false }; return }
        w.acceptsMouseMovedEvents = true
        func watch(_ c: NotificationCenter, _ n: Notification.Name, _ o: Any? = nil) { watchers.append((c, c.addObserver(forName: n, object: o, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } })) }
        watch(.default, NSApplication.didBecomeActiveNotification); watch(.default, NSApplication.didResignActiveNotification); watch(.default, NSWindow.didChangeOcclusionStateNotification, w)
        watch(.default, .NSProcessInfoPowerStateDidChange); watch(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
        keys = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in MainActor.assumeIsolated { self?.take(e) ?? true } ? e : nil }
        stage.wake = { [weak self] in self?.run() }
        settle()
    }
    private func settle() {
        guard let w = window else { return }
        stage.awake = shown && NSApp.isActive && w.occlusionState.contains(.visible) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    private func run() {
        guard window != nil else { return }
        if frames == nil { frames = displayLink(target: self, selector: #selector(tick)); frames?.add(to: .main, forMode: .common) }
        pace(60); if frames?.isPaused == true || last == 0 { last = 0; frames?.isPaused = false }
    }
    private func pace(_ n: Int) { let f = Float(n); if frames?.preferredFrameRateRange.preferred != f { frames?.preferredFrameRateRange = CAFrameRateRange(minimum: f / 2, maximum: f, preferred: f) } }
    @objc private func tick(_ l: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.1, l.timestamp - last); last = l.timestamp
        let next = stage.tick(dt)
        if next == 0 { l.isPaused = true; last = 0 } else { pace(next) }
    }

    /// False when it used the event itself.
    private func take(_ e: NSEvent) -> Bool {
        guard let w = window, e.window === w, let v = w.contentView, stage.awake, Look.shared.effect != .none else { return true }
        let p = CGPoint(x: e.locationInWindow.x, y: v.bounds.height - e.locationInWindow.y), f = stage.flurry
        let free = f.held != nil || w.attachedSheet == nil && stage.page.contains(p) && clear(p)
        let dx = was.map { p.x - $0.x } ?? 0, dy = was.map { p.y - $0.y } ?? 0; was = p
        switch e.type {
        case .leftMouseDown:
            guard free else { return true }
            if f.grab(p) { NSCursor.closedHand.set(); over = true; return false }
            f.tap(p); stage.wake?()
        case .leftMouseUp:
            guard f.held != nil else { return true }
            f.drop(); hand(p); return false
        case .leftMouseDragged where f.held != nil: f.move(p, dx: dx, dy: dy); NSCursor.closedHand.set(); return false
        default: if free, hypot(dx, dy) < 200 { f.move(p, dx: dx, dy: dy) }; if e.type == .mouseMoved { hand(free ? p : nil) }
        }
        return true
    }
    /// An open hand over snow you can pick up. Set once the page has had its own say about the pointer.
    private func hand(_ p: CGPoint?) {
        let on = p.map { stage.flurry.touch($0) != nil } ?? false
        guard on || over else { return }
        let left = over && !on; over = on
        DispatchQueue.main.async { if on { NSCursor.openHand.set() } else if left { NSCursor.arrow.set() } }
    }
}
private struct EffectInput: NSViewRepresentable {
    var stage: EffectStage, shown: Bool, clear: (CGPoint) -> Bool
    func makeNSView(context: Context) -> EffectInputView { let v = EffectInputView(stage); v.shown = shown; v.clear = clear; return v }
    func updateNSView(_ v: EffectInputView, context: Context) { v.shown = shown; v.clear = clear }
}

/// Puts the effect you picked on the page: what falls goes behind it, snowballs in front.
struct EffectPage: ViewModifier {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    func body(content: Content) -> some View {
        let stage = nav.stage, bar = store.notice != nil || recorder.state != .idle
        content.environment(\.stage, stage)
            .background { EffectSky(stage: stage).ignoresSafeArea() }
            .overlay { EffectHands(stage: stage) }
            .overlay { EffectInput(stage: stage, shown: nav.shown) { [weak nav] p in
                guard let nav, !nav.jumping else { return false }
                // The side view and the bar at the bottom can lie over the page.
                return !(nav.side != nil && p.x > (NSApp.keyWindow?.contentView?.bounds.width ?? .infinity) - 384) && !(bar && p.y > stage.page.maxY - 90)
            } }
            .modifier(EffectChoice(stage: stage))
    }
}
