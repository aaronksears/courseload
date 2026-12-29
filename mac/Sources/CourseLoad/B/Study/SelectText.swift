import SwiftUI

/// Finished text you can select across paragraphs, bullets and tables, which plain SwiftUI
/// text can't do. Summaries use it, so any of their words can be explained.
struct SelectText: NSViewRepresentable {
    var markdown: String, name = "Summary", seek: (Double) -> Void
    /// Opens a lecture a study guide points to, by its name in the guide ("L3") and the moment.
    var cite: ((String, Double?) -> Void)?
    var picked: (_ words: String?, _ at: CGRect) -> Void
    @Environment(\.colorScheme) private var scheme

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> PassageView {
        let v = PassageView.make { PassageView(frame: .zero, textContainer: $0) }; v.delegate = context.coordinator; v.setAccessibilityLabel(name)
        v.linkTextAttributes = [.foregroundColor: NSColor(Ink.accent), .cursor: NSCursor.pointingHand]
        v.picked = { [c = context.coordinator] v in let r = v.selectedRange(); c.parent.picked(r.length > 0 ? v.words(in: r) : nil, v.box(r)) }
        return v
    }
    func updateNSView(_ v: PassageView, context: Context) {
        let c = context.coordinator; c.parent = self
        if c.shown != markdown || c.dark != (scheme == .dark) { c.shown = markdown; c.dark = scheme == .dark; v.textStorage?.setAttributedString(PassageText.make(seekLinks(markdown))) }
    }
    func sizeThatFits(_ p: ProposedViewSize, nsView v: PassageView, context: Context) -> CGSize? {
        guard let w = p.width, w > 0, w.isFinite, let box = v.textContainer, let lm = v.layoutManager else { return nil }
        if box.size.width != w { box.size = NSSize(width: w, height: .greatestFiniteMagnitude) }
        lm.ensureLayout(for: box)
        return CGSize(width: w, height: ceil(lm.usedRect(for: box).height))
    }
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: SelectText, shown: String?, dark: Bool?
        init(_ p: SelectText) { parent = p }
        func textView(_ v: NSTextView, clickedOnLink link: Any, at i: Int) -> Bool {
            guard let u = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else { return true }
            if u.host == "seek.courseload.invalid", let t = Double(u.lastPathComponent) { parent.seek(t) }
            else if u.host == "lecture.courseload.invalid" { let p = u.pathComponents.filter { $0 != "/" }; if let l = p.first { parent.cite?(l, p.dropFirst().first.flatMap(Double.init)) } }
            else if ["http", "https", "mailto"].contains(u.scheme ?? "") { NSWorkspace.shared.open(u) }
            return true
        }
        func textViewDidChangeSelection(_ n: Notification) { (n.object as? PassageView)?.changed() }
    }
}

/// A text view that says what's selected once you let go of the mouse.
class PassageView: NSTextView {
    var picked: ((PassageView) -> Void)?
    private var pressing = false

    /// The storage has to stay alive until the view owns it, so the view is made in here.
    static func make<V: PassageView>(_ build: (NSTextContainer) -> V) -> V {
        let store = NSTextStorage(), layout = NSLayoutManager(), box = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        box.widthTracksTextView = true; box.lineFragmentPadding = 0
        store.addLayoutManager(layout); layout.addTextContainer(box)
        let v = withExtendedLifetime(store) { build(box) }
        v.isEditable = false; v.isSelectable = true; v.drawsBackground = false; v.textContainerInset = .zero
        v.isVerticallyResizable = true; v.minSize = .zero; v.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        v.selectedTextAttributes = [.backgroundColor: NSColor(Ink.accent).withAlphaComponent(0.28)]
        return v
    }
    /// Something floats over the text here, such as the Explain button, so the text's cursor doesn't belong.
    private func covered(_ e: NSEvent) -> Bool {
        guard let top = window?.contentView, let hit = top.hitTest(top.superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow) else { return false }
        return !(hit === self || hit.isDescendant(of: self))
    }
    override func mouseMoved(with e: NSEvent) { if covered(e) { NSCursor.arrow.set() } else { super.mouseMoved(with: e) } }
    override func cursorUpdate(with e: NSEvent) { if covered(e) { NSCursor.arrow.set() } else { super.cursorUpdate(with: e) } }
    override func mouseDown(with e: NSEvent) { pressing = true; super.mouseDown(with: e); pressing = false; changed() }
    func changed() { if !pressing { DispatchQueue.main.async { self.picked?(self) } } }

    /// The words in a range, with each drawn formula as it was typed.
    func words(in r: NSRange) -> String {
        guard let s = textStorage else { return "" }
        let out = NSMutableString(string: (s.string as NSString).substring(with: r))
        s.enumerateAttribute(.formulaSource, in: r, options: .reverse) { v, at, _ in if let v = v as? String { out.replaceCharacters(in: NSRange(location: at.location - r.location, length: at.length), with: "$" + v + "$") } }
        return out as String
    }
    override func copy(_ sender: Any?) {
        let r = selectedRange(), t = words(in: r)
        guard r.length > 0, t != (string as NSString).substring(with: r) else { super.copy(sender); return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string)
    }

    /// Where some characters are, in this view.
    func box(_ r: NSRange) -> CGRect {
        guard let lm = layoutManager, let c = textContainer, r.length > 0 else { return .zero }
        return lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: c).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}

/// Markdown as styled text (ReadText's look, in one piece).
@MainActor
enum PassageText {
    static func make(_ md: String) -> NSAttributedString {
        let out = NSMutableAttributedString()
        var quoted = false
        for b in NoteText.blocks(oneLine(md)) {
            let at = out.length; add(b, to: out, indent: 0, blocks: [])
            // The gap after a shaded box. A margin on the box itself would be shaded too.
            if quoted, out.length > at { let first = (out.string as NSString).paragraphRange(for: NSRange(location: at, length: 0)); if let p = (out.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle { p.paragraphSpacingBefore = max(p.paragraphSpacingBefore, 14); out.addAttribute(.paragraphStyle, value: p, range: first) } }
            if case .quote = b { quoted = true } else { quoted = false }
        }
        if out.string.hasSuffix("\n") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        return out
    }
    /// A formula between double dollar signs becomes a line of its own, drawn like the others.
    static func oneLine(_ md: String) -> String {
        md.components(separatedBy: "```").enumerated().map { i, t in
            i % 2 == 1 ? t : t.replacing(/\$\$\s*([^$]+?)\s*\$\$/) { "$" + $0.1.replacingOccurrences(of: "\n", with: " ") + "$" }
        }.joined(separator: "```")
    }
    private static func para(_ indent: CGFloat, before: CGFloat = 0, after: CGFloat = 12, hang: CGFloat = 0, _ blocks: [NSTextBlock]) -> NSMutableParagraphStyle {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 5; p.paragraphSpacingBefore = before; p.paragraphSpacing = after; p.firstLineHeadIndent = indent; p.headIndent = indent + hang; p.textBlocks = blocks
        if hang > 0 { p.tabStops = [NSTextTab(textAlignment: .left, location: indent + hang)] }
        return p
    }
    private static func add(_ block: NoteText.Block, to out: NSMutableAttributedString, indent: CGFloat, blocks: [NSTextBlock]) {
        func line(_ s: String, size: CGFloat = 15, weight: NSFont.Weight = .regular, _ p: NSParagraphStyle) {
            let t = NSMutableAttributedString(attributedString: words(s, size: size, weight: weight)); t.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size)]))
            t.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: t.length)); out.append(t)
        }
        switch block {
        case .heading(let n, let t): line(t, size: n == 1 ? 21 : n == 2 ? 18 : 16, weight: .bold, para(indent, before: out.length == 0 ? 0 : 8, after: 8, blocks))
        case .para(let t): line(t.replacingOccurrences(of: "\n", with: "\u{2028}"), para(indent, blocks))
        case .list(let items):
            for (i, it) in items.enumerated() {
                let mark = it.checked.map { $0 ? "☑" : "☐" } ?? it.number.map { "\($0)." } ?? "•", p = para(indent + CGFloat(it.depth) * 20, after: i == items.count - 1 ? 14 : 5, hang: mark == "•" ? 14 : 22, blocks)
                let at = out.length
                line(mark + "\t" + it.text.replacingOccurrences(of: "\n", with: "\u{2028}"), p)
                out.addAttribute(.foregroundColor, value: NSColor(it.checked == nil ? Ink.accent : Ink.quiet), range: NSRange(location: at, length: (mark as NSString).length))
            }
        case .code(let t):
            let b = NSTextBlock(); b.setContentWidth(100, type: .percentageValueType); b.backgroundColor = NSColor(Ink.ink).withAlphaComponent(0.06); b.setWidth(10, type: .absoluteValueType, for: .padding); b.setWidth(12, type: .absoluteValueType, for: .margin, edge: .maxY)
            out.append(NSAttributedString(string: t.replacingOccurrences(of: "\n", with: "\u{2028}") + "\n", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor(Ink.ink), .paragraphStyle: para(indent, after: 0, blocks + [b])]))
        case .rule: out.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 6), .paragraphStyle: para(indent, blocks)]))
        case .quote(let title, let inner):
            let b = NSTextBlock(); b.setContentWidth(100, type: .percentageValueType); b.backgroundColor = NSColor(Ink.accent).withAlphaComponent(0.09)
            b.setWidth(12, type: .absoluteValueType, for: .padding)
            if let title { line(title, weight: .semibold, para(indent, after: 6, blocks + [b])) }
            for (i, x) in inner.enumerated() {
                let at = out.length; add(x, to: out, indent: indent, blocks: blocks + [b])
                // No gap under the last line, or the box looks lopsided.
                if i == inner.count - 1, out.length > at { let last = (out.string as NSString).paragraphRange(for: NSRange(location: out.length - 1, length: 0)); if let p = (out.attribute(.paragraphStyle, at: last.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle { p.paragraphSpacing = 0; out.addAttribute(.paragraphStyle, value: p, range: last) } }
            }
        case .table(let head, let rows):
            let t = NSTextTable(); t.numberOfColumns = max(1, head.count); t.layoutAlgorithm = .automaticLayoutAlgorithm; t.collapsesBorders = true
            for (r, cells) in ([head] + rows).enumerated() {
                for c in 0..<t.numberOfColumns {
                    let b = NSTextTableBlock(table: t, startingRow: r, rowSpan: 1, startingColumn: c, columnSpan: 1)
                    b.setWidth(5, type: .absoluteValueType, for: .padding, edge: .minY); b.setWidth(5, type: .absoluteValueType, for: .padding, edge: .maxY); b.setWidth(18, type: .absoluteValueType, for: .padding, edge: .maxX)
                    if r == 0 { b.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY); b.setBorderColor(NSColor(Ink.quiet).withAlphaComponent(0.4), for: .maxY) }
                    if r == rows.count { b.setWidth(14, type: .absoluteValueType, for: .margin, edge: .maxY) }
                    line(c < cells.count ? cells[c] : "", weight: r == 0 ? .semibold : .regular, para(0, after: 0, blocks + [b]))
                }
            }
        }
    }

    static func words(_ s: String, size: CGFloat, weight: NSFont.Weight) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for (t, inside) in NoteText.runs(s) {
            if inside.contains(where: { $0.kind == .math }), let d = MathText.draw(t, size: size * 1.12, color: NSColor(Ink.ink), widest: 460) {
                let pic = NSTextAttachment(); pic.image = d.image; pic.bounds = CGRect(x: 0, y: -d.down, width: d.width, height: d.up + d.down)
                let f = NSMutableAttributedString(attachment: pic); f.addAttributes([.formulaSource: t, .font: NSFont.systemFont(ofSize: size)], range: NSRange(location: 0, length: f.length)); out.append(f); continue
            }
            var a: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(Ink.ink)], w = weight, italic = false, mono = false
            for x in inside {
                switch x.kind {
                case .bold: w = .bold
                case .italic: italic = true
                case .strike: a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                case .highlight: a[.backgroundColor] = (x.color ?? .yellow).fill
                case .code, .math: mono = true
                case .wiki: a[.foregroundColor] = NSColor(Ink.accent)
                case .link, .url, .image: if let h = x.href, let u = URL(string: h) { a[.link] = u }
                case .embed, .esc, .comment: break
                }
            }
            var f = mono ? NSFont.monospacedSystemFont(ofSize: size - 1.5, weight: w) : a[.link] == nil ? NSFont.systemFont(ofSize: size, weight: w) : NSFont.monospacedDigitSystemFont(ofSize: size, weight: w)
            if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
            a[.font] = f; out.append(NSAttributedString(string: t, attributes: a))
        }
        return out
    }
}

extension NSAttributedString.Key { static let formulaSource = NSAttributedString.Key("courseload.formula") }
