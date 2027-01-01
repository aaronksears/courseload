import PaperKit
import PencilKit
import SwiftUI
import Vision

/// The paper a page is written on. 26 points between lines on the grid, like graph paper.
enum Paper: String, CaseIterable, Identifiable {
    case grid, plain, lined, dotted
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String { switch self { case .grid: "squareshape.split.3x3"; case .plain: "rectangle.portrait"; case .lined: "text.justify"; case .dotted: "circle.grid.3x3" } }
    static let step: CGFloat = 26
    var step: CGFloat { self == .lined ? 36 : Paper.step }

    /// The lines inside an area measured from the page's top left corner.
    func lines(_ r: CGRect) -> CGPath {
        let p = CGMutablePath(), step = step
        func from(_ a: CGFloat) -> CGFloat { max(1, (a / step).rounded(.up)) * step }
        let xs = stride(from: from(r.minX), through: r.maxX, by: step), ys = stride(from: from(r.minY), through: r.maxY, by: step)
        switch self {
        case .plain: break
        case .dotted: for x in xs { for y in ys { p.addEllipse(in: CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2)) } }
        case .grid, .lined:
            for y in ys { p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y)) }
            if self == .grid { for x in xs { p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY)) } }
        }
        return p
    }
    var strength: CGFloat { self == .dotted ? 0.42 : 0.2 }
}

/// Paper under the writing. Drawn in tiles, so a very long page costs no more than the part you see.
final class PaperView: UIView {
    final class Tiles: CATiledLayer { override class func fadeDuration() -> CFTimeInterval { 0 } }
    override class var layerClass: AnyClass { Tiles.self }
    private let lock = NSLock()
    nonisolated(unsafe) private var kind = Paper.grid, ink = UIColor.systemBlue.cgColor, sheet = UIColor.white.cgColor
    var paper = Paper.grid { didSet { if paper != oldValue { paint() } } }
    /// A page that's grown needs new tiles, or the old ones are stretched over it.
    override var frame: CGRect { didSet { if frame.size != oldValue.size { layer.contents = nil; setNeedsDisplay() } } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isUserInteractionEnabled = false; isOpaque = true
        let t = layer as! Tiles
        t.levelsOfDetail = 4; t.levelsOfDetailBias = 3; t.tileSize = CGSize(width: 1024, height: 1024)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: PaperView, _) in v.paint() }
        paint()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func paint() {
        let dark = traitCollection.userInterfaceStyle == .dark, line = UIColor.systemBlue.resolvedColor(with: traitCollection).withAlphaComponent(paper.strength * (dark ? 1.7 : 1)).cgColor
        lock.withLock { kind = paper; ink = line; sheet = dark ? UIColor(white: 0.11, alpha: 1).cgColor : UIColor.white.cgColor }
        backgroundColor = dark ? UIColor(white: 0.11, alpha: 1) : .white
        layer.contents = nil; setNeedsDisplay()
    }
    /// Called for one tile at a time, off the main thread.
    nonisolated override func draw(_ layer: CALayer, in c: CGContext) {
        let (kind, ink, sheet) = lock.withLock { (self.kind, self.ink, self.sheet) }, r = c.boundingBoxOfClipPath
        c.setFillColor(sheet); c.fill(r)
        c.addPath(kind.lines(r.insetBy(dx: -4, dy: -4)))
        if kind == .dotted { c.setFillColor(ink); c.fillPath() } else { c.setStrokeColor(ink); c.setLineWidth(0.75); c.strokePath() }
    }
}

/// What happens to a page's drawing away from the screen: its PDF, and reading what it says.
@available(iOS 26.0, *)
enum HandInk {
    /// What a page may hold. Kept to what iOS and macOS 26 can open.
    static var features: FeatureSet { .version1 }
    static func open(_ d: Data) throws -> PaperMarkup {
        var m = try PaperMarkup(dataRepresentation: d)
        m.removeContentUnsupported(by: features)
        return m
    }
    private static func content(_ m: PaperMarkup) -> CGRect { let r = m.contentsRenderFrame; return r.isNull || r.isInfinite ? .zero : r }

    /// One long page as wide and tall as the writing. PDF pages can't pass 14,400 points, so a longer one goes on to the next.
    static func pdf(_ d: Data, _ paper: String) async throws -> (pdf: Data, blank: Bool) {
        let m = try open(d), r = content(m), paper = Paper(rawValue: paper) ?? .grid, step = Paper.step, most = step * 540
        func up(_ v: CGFloat, _ least: CGFloat) -> CGFloat { max(least, ((v + 2 * step) / step).rounded(.up)) * step }
        let width = up(r.maxX, 32), height = up(r.maxY, 40)
        let out = NSMutableData(); var box = CGRect(x: 0, y: 0, width: width, height: min(height, most))
        guard let to = CGDataConsumer(data: out), let c = CGContext(consumer: to, mediaBox: &box, nil) else { throw NoteFailure(message: "No room to make the PDF.") }
        for top in stride(from: 0, to: height, by: most) {
            let tall = min(most, height - top); var page = CGRect(x: 0, y: 0, width: width, height: tall)
            c.beginPDFPage([kCGPDFContextMediaBox as String: Data(bytes: &page, count: MemoryLayout<CGRect>.size)] as CFDictionary)
            c.translateBy(x: 0, y: tall); c.scaleBy(x: 1, y: -1); c.translateBy(x: 0, y: -top)
            let part = CGRect(x: 0, y: top, width: width, height: tall)
            c.setFillColor(gray: 1, alpha: 1); c.fill(part)
            c.saveGState(); c.addPath(paper.lines(part)); let line = UIColor(red: 0, green: 0.48, blue: 1, alpha: paper.strength).cgColor
            if paper == .dotted { c.setFillColor(line); c.fillPath() } else { c.setStrokeColor(line); c.setLineWidth(0.75); c.strokePath() }
            c.restoreGState()
            await m.draw(in: c, frame: m.bounds, options: RenderingOptions(darkUserInterfaceStyle: false))
            c.endPDFPage()
        }
        c.closePDF()
        return (out as Data, r.isEmpty)
    }

    /// What the page says, read on this iPad.
    static func read(_ d: Data) async -> String? {
        guard let m = try? open(d) else { return nil }
        let r = content(m)
        guard !r.isEmpty else { return "" }
        if #available(iOS 27.0, *), let s = await m.indexableContent {
            return tidy(s.split(separator: "\n").map(String.init))
        }
        guard let found = await lines(m) else { return nil }
        return tidy(found.map(\.text.string))
    }

    /// Without what a drawn line or an arrow gets read as, or the same words again with other spaces.
    static func tidy(_ lines: [String]) -> String {
        var out: [String] = []
        for l in lines.map({ $0.trimmingCharacters(in: .whitespaces) }) where l.filter({ $0.isLetter || $0.isNumber }).count > 1 {
            if let last = out.last, last.filter({ $0 != " " }) == l.filter({ $0 != " " }) { continue }
            out.append(l)
        }
        return out.joined(separator: "\n")
    }

    /// Where these words are on the page, top to bottom.
    static func find(_ words: String, in m: PaperMarkup) async -> [CGRect] {
        var out: [CGRect] = []
        for l in await lines(m) ?? [] {
            guard let r = l.text.string.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]), let b = l.text.boundingBox(for: r)?.boundingBox else { continue }
            let box = CGRect(x: l.part.minX + b.origin.x * l.part.width, y: l.part.minY + (1 - b.origin.y - b.height) * l.part.height, width: b.width * l.part.width, height: b.height * l.part.height)
            if !out.contains(where: { $0.intersects(box) }) { out.append(box) }
        }
        return out
    }

    /// The handwriting read from pictures of it, one screenful at a time: before 27, and to find where words are.
    private static func lines(_ m: PaperMarkup) async -> [(text: RecognizedText, part: CGRect)]? {
        let r = content(m)
        guard !r.isEmpty else { return [] }
        var lines: [(text: RecognizedText, part: CGRect)] = [], ask = RecognizeTextRequest()
        ask.recognitionLevel = .accurate
        for y in stride(from: max(0, r.minY - 20), to: r.maxY, by: 1100) {
            let part = CGRect(x: max(0, r.minX - 20), y: y, width: min(r.width + 40, 2600), height: 1200)
            guard let c = CGContext(data: nil, width: Int(part.width * 1.5), height: Int(part.height * 1.5), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
            c.translateBy(x: 0, y: CGFloat(c.height)); c.scaleBy(x: 1.5, y: -1.5); c.translateBy(x: -part.minX, y: -part.minY)
            await m.draw(in: c, frame: m.bounds, options: RenderingOptions(darkUserInterfaceStyle: false))
            guard let picture = c.makeImage(), let found = try? await ask.perform(on: picture) else { return nil }
            // The strips overlap, so a line on the edge is read twice. Once is enough.
            for t in found.compactMap({ $0.topCandidates(1).first }) where !lines.suffix(4).contains(where: { $0.text.string == t.string && $0.part != part }) { lines.append((t, part)) }
        }
        return lines
    }

    /// iPads make and read the pages; everything else shows them.
    @MainActor static func start() {
        guard Device.isPad else { return }
        HandStore.shared.render = { try await pdf($0, $1) }
        HandStore.shared.read = { await read($0) }
        HandStore.shared.keepsInk = true
    }
}

extension HandStore {
    /// The app is going to the background: send what's written, with the little time iOS gives.
    func flushInBackground() {
        guard !drafts.isEmpty else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        let end = { if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid } }
        task = UIApplication.shared.beginBackgroundTask(withName: "handwriting") { end() }
        Task { await flush(); await readAll(); end() }
    }
}
