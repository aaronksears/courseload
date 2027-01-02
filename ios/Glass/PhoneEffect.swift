#if os(iOS)
import SwiftUI
import UIKit

/// The clock of the home page's effect on iPhone and iPad. It stops whenever nobody can see it, and with Reduce Motion or Low Power Mode on.
final class EffectClockView: UIView {
    let stage: EffectStage
    private var watchers: [Any] = [], frames: CADisplayLink?, last: CFTimeInterval = 0
    init(_ s: EffectStage) {
        stage = s; super.init(frame: .zero); isUserInteractionEnabled = false
        for n in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            watchers.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } })
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { watchers.forEach(NotificationCenter.default.removeObserver) }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { frames?.invalidate(); frames = nil } else { stage.wake = { [weak self] in self?.run() } }
        settle()
    }
    private func settle() {
        stage.awake = window != nil && UIApplication.shared.applicationState == .active && !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    private func run() {
        guard window != nil else { return }
        if frames == nil { frames = CADisplayLink(target: self, selector: #selector(tick)); frames?.add(to: .main, forMode: .common) }
        pace(60); if frames?.isPaused == true || last == 0 { last = 0; frames?.isPaused = false }
    }
    private func pace(_ n: Int) { let f = Float(n); if frames?.preferredFrameRateRange.preferred != f { frames?.preferredFrameRateRange = CAFrameRateRange(minimum: f / 2, maximum: f, preferred: f) } }
    @objc private func tick(_ l: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.1, l.timestamp - last); last = l.timestamp
        let next = stage.tick(dt)
        if next == 0 { l.isPaused = true; last = 0 } else { pace(next) }
    }
}
private struct EffectClock: UIViewRepresentable {
    var stage: EffectStage
    func makeUIView(context: Context) -> EffectClockView { EffectClockView(stage) }
    func updateUIView(_ v: EffectClockView, context: Context) {}
}

/// Picks up snow. A finger that lands anywhere else, or that moves up or down off the snow, scrolls the page as always.
private final class Scoop: UIGestureRecognizer {
    weak var stage: EffectStage?
    private var start = CGPoint.zero, last = CGPoint.zero, loose = false
    private static let near = 14.0
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, touches.count == 1, event.allTouches?.count == 1, let t = touches.first, let stage, stage.awake else { if state == .possible { state = .failed }; return }
        start = t.location(in: nil); last = start
        guard let kind = stage.flurry.touch(start, near: Self.near) else { state = .failed; return }
        loose = kind == .ball
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touches.first, let f = stage?.flurry else { return }
        let p = t.location(in: nil), dx = p.x - start.x, dy = p.y - start.y
        if state == .possible {
            guard hypot(dx, dy) > (loose ? 4 : 8) else { return }
            guard loose || abs(dx) > abs(dy), f.grab(start, near: Self.near) else { state = .failed; return }
            state = .began; stage?.wake?()
        } else { state = .changed }
        f.move(p, dx: p.x - last.x, dy: p.y - last.y); last = p
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { if state == .possible { state = .failed } else { finish(.ended) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { if state == .possible { state = .failed } else { finish(.cancelled) } }
    private func finish(_ s: State) { stage?.flurry.drop(); stage?.flurry.look(nil); state = s }
}
private struct ScoopGesture: UIGestureRecognizerRepresentable {
    var stage: EffectStage
    final class Keeper: NSObject, UIGestureRecognizerDelegate {
        // Scrolling and the rows' own taps wait for it. Away from the snow it gives up at once, so they never notice.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy o: UIGestureRecognizer) -> Bool { !(o is Breeze) }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { o is Breeze }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Keeper { Keeper() }
    func makeUIGestureRecognizer(context: Context) -> Scoop { let g = Scoop(); g.stage = stage; g.delegate = context.coordinator; return g }
    func updateUIGestureRecognizer(_ g: Scoop, context: Context) { g.stage = stage }
}

/// Watches fingers go by, for the air they stir and for taps, and never takes one from the page.
private final class Breeze: UIGestureRecognizer {
    weak var stage: EffectStage?
    private var start = CGPoint.zero, last = CGPoint.zero, since = 0.0, far = false
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { guard let t = touches.first else { return }; start = t.location(in: nil); last = start; since = t.timestamp; far = false }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let t = touches.first, let stage, stage.awake else { return }
        let p = t.location(in: nil); if hypot(p.x - start.x, p.y - start.y) > 10 { far = true }
        if stage.flurry.held == nil { stage.flurry.move(p, dx: p.x - last.x, dy: p.y - last.y) }; last = p
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first, let stage, stage.awake, !far, t.timestamp - since < 0.4 { stage.flurry.tap(last); stage.wake?() }
        stage?.flurry.look(nil); state = .failed
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { stage?.flurry.look(nil); state = .failed }
    override func canPrevent(_ o: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by o: UIGestureRecognizer) -> Bool { false }
}
private struct BreezeGesture: UIGestureRecognizerRepresentable {
    var stage: EffectStage
    final class Keeper: NSObject, UIGestureRecognizerDelegate { func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true } }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Keeper { Keeper() }
    func makeUIGestureRecognizer(context: Context) -> Breeze { let g = Breeze(); g.stage = stage; g.cancelsTouchesInView = false; g.delaysTouchesEnded = false; g.delegate = context.coordinator; return g }
    func updateUIGestureRecognizer(_ g: Breeze, context: Context) { g.stage = stage }
}

/// Puts the effect you picked on the home page. What falls is drawn by the page's own background (GlassPage).
struct EffectPage: ViewModifier {
    @State private var stage = EffectStage()
    func body(content: Content) -> some View {
        content.gesture(ScoopGesture(stage: stage)).gesture(BreezeGesture(stage: stage))
            .onContinuousHover(coordinateSpace: .global) { h in
                guard stage.awake, stage.flurry.held == nil else { return }
                if case .active(let p) = h { let was = stage.flurry.eye ?? p; stage.flurry.move(p, dx: p.x - was.x, dy: p.y - was.y) } else { stage.flurry.look(nil) }
            }
            .overlay { EffectHands(stage: stage) }
            .background { EffectClock(stage: stage) }
            .environment(\.stage, stage)
            .modifier(EffectChoice(stage: stage))
    }
}
#endif
