import AppKit
import SwiftUI

/// The moving background in a Mac window. What it draws is in InkLayer.swift, shared with the iPhone and iPad.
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
