#if os(iOS)
import SwiftUI
import UIKit

/// The moving background on iPhone and iPad. It rests whenever nobody can see it move: with Reduce Motion or Low Power
/// Mode on, and while the app isn't in front.
final class InkView: UIView {
    let ink = InkLayer()
    private var watchers: [Any] = []
    private var frames: CADisplayLink?
    private var last: CFTimeInterval = 0

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false; layer.addSublayer(ink)
        ink.stirring = { [weak self] in self?.run() }
        let c = NotificationCenter.default
        for n in [UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification, UIAccessibility.reduceMotionStatusDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange] {
            watchers.append(c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } })
        }
        watchers.append(c.addObserver(forName: .inkDrop, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated {
                guard let self, self.window != nil, let hex = n.object as? UInt32 else { return }
                let at = (n.userInfo?["at"] as? CGPoint).map { self.convert($0, from: nil) } ?? CGPoint(x: self.bounds.midX, y: self.bounds.midY)
                self.ink.drop(at: at, color: UIColor(hex: hex).cgColor)
            }
        })
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { watchers.forEach(NotificationCenter.default.removeObserver) }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        ink.contentsScale = traitCollection.displayScale; ink.frame = bounds
        CATransaction.commit()
    }
    override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { frames?.invalidate(); frames = nil }; settle() }
    private func settle() {
        ink.rest(window == nil || UIApplication.shared.applicationState != .active || UIAccessibility.isReduceMotionEnabled || ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
    /// Thirty frames a second while something is stirred, then the slow clock takes over again.
    private func run() {
        if frames == nil { frames = CADisplayLink(target: self, selector: #selector(tick)); frames?.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 40, preferred: 30); frames?.add(to: .main, forMode: .common) }
        last = 0; frames?.isPaused = false
    }
    @objc private func tick(_ l: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 60 : min(0.06, l.timestamp - last); last = l.timestamp
        if !ink.advance(dt) { l.isPaused = true }
    }
}
struct InkBackground: UIViewRepresentable {
    var inks: Inks, scene = Backdrop.ink, tune = Tune()
    func makeUIView(context: Context) -> InkView { let v = InkView(); v.ink.show(inks, scene, tune); return v }
    func updateUIView(_ v: InkView, context: Context) { v.ink.show(inks, scene, tune) }
}
#endif
