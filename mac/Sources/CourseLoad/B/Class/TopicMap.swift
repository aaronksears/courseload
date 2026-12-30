import SwiftUI
import WebKit

/// The concept map's drawing and physics, which run in a web view of their own: however big a class gets, the map
/// can't hold up the rest of the app. The page is Resources/map/map.html, drawn with force-graph.
final class MapView: WKWebView, WKScriptMessageHandler, WKNavigationDelegate {
    /// A web view takes a moment to start, so a closed map's is kept for the next one.
    private static var spare: [MapView] = []
    static func take() -> MapView? { spare.popLast() ?? make() }
    static func giveBack(_ v: MapView) { v.said = nil; v.shown = nil; if spare.count < 2 { spare.append(v) } }

    private static let page: String? = {
        guard let d = Bundle.main.resourceURL?.appendingPathComponent("map"), let html = try? String(contentsOf: d.appendingPathComponent("map.html"), encoding: .utf8),
              let js = try? String(contentsOf: d.appendingPathComponent("force-graph.min.js"), encoding: .utf8) else { return nil }
        return html.replacingOccurrences(of: "<!--force-graph-->", with: "<script>" + js + "</script>")
    }()
    private static func make() -> MapView? {
        guard let page else { return nil }
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        let v = MapView(frame: .zero, configuration: c)
        c.userContentController.add(Relay(v), name: "map")
        v.setValue(false, forKey: "drawsBackground"); v.navigationDelegate = v
        v.loadHTMLString(page, baseURL: nil)
        return v
    }
    /// The page's messages, without keeping the view alive.
    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var to: MapView?
        init(_ v: MapView) { to = v }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) }
    }

    enum Said { case pick(String?), open(String) }
    var said: ((Said) -> Void)?
    /// Which map it's showing, so the same one isn't sent twice.
    var shown: String?
    private var ready = false
    private var waiting: [(String, [String: Any])] = []

    func call(_ js: String, _ args: [String: Any] = [:]) {
        guard ready else { waiting.append((js, args)); return }
        callAsyncJavaScript(js, arguments: args, in: nil, in: .page)
    }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if d["ready"] != nil { ready = true; let w = waiting; waiting = []; w.forEach { call($0.0, $0.1) } }
        else if let r = d["open"] as? String { said?(.open(r)) }
        else if d.keys.contains("pick") { said?(.pick(d["pick"] as? String)) }
    }
    // The page never goes anywhere, whatever is in it.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.navigationType == .other && a.request.url?.absoluteString == "about:blank" ? .allow : .cancel }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { ready = false; shown = nil; if let p = Self.page { loadHTMLString(p, baseURL: nil) }; lost?() }
    /// The map's process stopped, and it needs its topics again.
    var lost: (() -> Void)?

    private func at(_ e: NSEvent) -> CGPoint { let p = convert(e.locationInWindow, from: nil); return CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y) }
    /// Two fingers move the map. A mouse's wheel, or Command, zooms toward the pointer.
    override func scrollWheel(with e: NSEvent) {
        if e.modifierFlags.contains(.command) || !e.hasPreciseScrollingDeltas {
            zoom(exp(min(0.4, max(-0.4, e.scrollingDeltaY * (e.hasPreciseScrollingDeltas ? 0.01 : 0.12)))), e)
        } else { call("pan(x, y)", ["x": e.scrollingDeltaX, "y": e.scrollingDeltaY]) }
    }
    override func magnify(with e: NSEvent) { zoom(1 + e.magnification, e) }
    override func smartMagnify(with e: NSEvent) { call("fitAll()") }
    private func zoom(_ k: CGFloat, _ e: NSEvent) { let p = at(e); call("zoomAt(k, x, y)", ["k": k, "x": p.x, "y": p.y]) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The concept map: a dot for each topic, bigger the more it was stressed, joined where they connect.
/// Drag a topic and the rest follow. Drag anywhere else to move around.
struct TopicMap<M: View, C: View>: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.colorScheme) private var scheme
    var data: ClassTopicsData, color: String?, seed: String, withLectures: Bool
    @Binding var picked: String?
    var open: (String, Double?) -> Void
    @ViewBuilder var menu: M
    @ViewBuilder var card: C
    @State private var hands = Hands()
    final class Hands { weak var view: MapView? }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Web(hands: hands, version: version, data: data, withLectures: withLectures, still: still, look: look, picked: picked) { s in
                switch s { case .open(let r): open(r, nil); case .pick(let id): picked = picked == id ? nil : id }
            }
            VStack(alignment: .trailing, spacing: 12) {
                HStack(spacing: 8) {
                    RoundButton("Zoom Out", "minus") { hands.view?.call("zoomBy(1 / 1.4, 260)") }
                    RoundButton("Zoom In", "plus") { hands.view?.call("zoomBy(1.4, 260)") }
                    RoundMenu(name: "Topic options") { Button("Fit the Map") { hands.view?.call("fitAll()") }; menu }
                }
                card
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line).allowsHitTesting(false) }.clipShape(.rect(cornerRadius: 18))
        // The list beside it has every topic, by name and in order, for VoiceOver and the keyboard.
        .accessibilityElement(children: .contain).accessibilityLabel("Concept map")
    }
    /// What the map is drawn from, so it's only sent again when that changes.
    private var version: String { "\(seed)|\(data.topics.map { $0.id + "\($0.level)" + $0.name }.joined())|\(data.links.count)|\(withLectures)" }
    private var look: [String: String] {
        func hex(_ c: Color) -> String {
            var out = "#808080"
            (NSAppearance(named: scheme == .dark ? .darkAqua : .aqua) ?? NSApp.effectiveAppearance).performAsCurrentDrawingAppearance {
                if let n = NSColor(c).usingColorSpace(.sRGB) { func p(_ v: CGFloat) -> UInt32 { UInt32((min(1, max(0, v)) * 255).rounded()) }; out = Shade.hex(p(n.redComponent) << 16 | p(n.greenComponent) << 8 | p(n.blueComponent)) }
            }
            return out
        }
        return ["ink": hex(Ink.ink), "quiet": hex(Ink.quiet), "accent": hex(Ink.accent), "node": hex(Ink.tint(color)), "plate": scheme == .dark ? "rgba(31,34,51,0.82)" : "rgba(244,245,252,0.85)"]
    }

    private struct Web: NSViewRepresentable {
        var hands: Hands, version: String, data: ClassTopicsData, withLectures: Bool, still: Bool, look: [String: String], picked: String?, said: (MapView.Said) -> Void
        final class Keeper { var look: [String: String] = [:]; var picked: String??; var sent: String?; var box = NSView() }
        func makeCoordinator() -> Keeper { Keeper() }
        func makeNSView(context: Context) -> NSView {
            let box = context.coordinator.box
            guard let v = MapView.take() else { return box }
            v.frame = box.bounds; v.autoresizingMask = [.width, .height]; box.addSubview(v); hands.view = v
            return box
        }
        func updateNSView(_ box: NSView, context: Context) {
            guard let v = box.subviews.first as? MapView else { return }
            let k = context.coordinator
            v.said = said
            if k.look != look { k.look = look; v.call("paint(l)", ["l": look]) }
            if v.shown != version {
                let fresh = k.sent?.split(separator: "|").first != version.split(separator: "|").first; k.sent = version; v.shown = version
                let g = TopicGraph.build(data, withLectures: withLectures)
                let nodes: [[String: Any]] = g.nodes.map { n in ["id": n.id, "name": n.label, "level": n.level, "r": n.kind == .lecture ? 4 : Double(n.r) * 0.8, "lecture": n.kind == .lecture, "rec": n.recordingId ?? NSNull()] }
                let links: [[String: Any]] = g.edges.map { ["source": $0.source, "target": $0.target, "lecture": $0.lecture, "weight": $0.weight] }
                v.call("show(d, o)", ["d": ["nodes": nodes, "links": links], "o": ["still": still, "fresh": fresh, "side": 320]])
                k.picked = nil
            }
            if k.picked != .some(picked) { k.picked = .some(picked); v.call("pick(p)", ["p": picked ?? NSNull()]) }
            v.lost = { [weak v, weak k] in v?.shown = nil; k?.look = [:] }
        }
        static func dismantleNSView(_ box: NSView, coordinator: Keeper) { if let v = box.subviews.first as? MapView { v.removeFromSuperview(); MapView.giveBack(v) } }
    }
}
