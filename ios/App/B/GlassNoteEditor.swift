import SwiftUI
import UIKit

/// Lets the buttons over the keyboard reach the text.
@MainActor
final class GlassNoteTools: ObservableObject {
    fileprivate weak var view: GlassNoteText?
    @Published fileprivate(set) var bold = false
    @Published fileprivate(set) var italic = false
    @Published fileprivate(set) var highlight: NoteText.Highlight?
    @Published fileprivate(set) var code = false
    @Published fileprivate(set) var math = false
    /// The formula the cursor is in, shown as it will look. Empty for one just started.
    @Published fileprivate(set) var formula: String?

    func apply(_ t: NoteMarkdown.Tool) {
        guard let v = view else { return }
        let r = NoteMarkdown.format(v.text, v.selectedRange, t)
        v.replaceAll(with: r.text, selection: r.selection); v.becomeFirstResponder()
    }
    /// Turns the selected words into code or a formula and back, or starts an empty one.
    func mark(_ k: NoteText.Kind) {
        guard let v = view else { return }
        let r = NoteMarks.toggle(v.text, v.selectedRange, k)
        v.becomeFirstResponder()
        if r.text != v.text { v.replaceAll(with: r.text, selection: r.selection) }
    }
    func endEditing() { view?.resignFirstResponder() }
    /// Once the text is on screen.
    func focusSoon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.view?.becomeFirstResponder() } }

    fileprivate func look(_ v: UITextView) {
        let text = v.text ?? "", all = text as NSString, sel = v.selectedRange, lines = all.lineRange(for: sel)
        let now = NoteText.active(all.substring(with: lines), NSRange(location: sel.location - lines.location, length: sel.length))
        let c = NoteMarks.around(text, sel, .code) != nil || NoteMarks.block(text, sel.location) != nil
        let m = v.isFirstResponder ? NoteMarks.around(text, sel, .math) : nil, f = m.map { all.substring(with: NSRange(location: $0.a, length: $0.b - $0.a)) }
        DispatchQueue.main.async {
            if c != self.code { self.code = c }; if (m != nil) != self.math { self.math = m != nil }; if f != self.formula { self.formula = f }
            if now != (self.bold, self.italic, self.highlight) { (self.bold, self.italic, self.highlight) = now }
        }
    }
}

/// A note's text. It's Markdown underneath, the same as in Obsidian, but shows bold as bold, bullets as bullets and formulas
/// as formulas; the marks appear only where the cursor is.
struct GlassNoteEditor: UIViewRepresentable {
    var text: String, tools: GlassNoteTools
    var change: (String) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var type

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> GlassNoteText {
        let store = NSTextStorage(), layout = GlassNoteLayout(), box = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        box.widthTracksTextView = true; store.addLayoutManager(layout); layout.addTextContainer(box)
        let v = GlassNoteText(frame: .zero, textContainer: box)
        v.delegate = context.coordinator; v.backgroundColor = .clear; v.tintColor = UIColor(Ink.accent); v.typingAttributes = GlassNoteLook.base
        v.textContainerInset = UIEdgeInsets(top: 16, left: 13, bottom: 20, right: 13); v.contentInset.bottom = 66 // so the line being typed stays above the buttons
        v.alwaysBounceVertical = true; v.keyboardDismissMode = .interactive; v.verticalScrollIndicatorInsets.bottom = 60
        // Curly quotes and long dashes would change what Markdown and Obsidian see.
        v.smartQuotesType = .no; v.smartDashesType = .no
        v.accessibilityLabel = "Note"
        v.text = text; v.selectedRange = NSRange(location: 0, length: 0)
        v.listenForTicks()
        tools.view = v; context.coordinator.restyle(v, all: true)
        return v
    }
    func updateUIView(_ v: GlassNoteText, context: Context) {
        let c = context.coordinator, look = "\(scheme)\(type)"
        c.parent = self; tools.view = v
        // Not in the middle of composing a character (Japanese, accents, dictation).
        if v.text != text, v.markedTextRange == nil {
            // Changed somewhere else, such as in Obsidian: keep the cursor by the same words.
            let sel = v.selectedRange, old = v.text ?? "", a = NoteMarkdown.moveCursor(old, text, sel.location), b = NoteMarkdown.moveCursor(old, text, NSMaxRange(sel))
            v.text = text; v.selectedRange = NSRange(location: a, length: max(0, b - a)); c.restyle(v, all: true)
        }
        if c.look != look { c.look = look; c.restyle(v, all: true) }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: GlassNoteEditor, look = ""
        private var last = NSRange(location: 0, length: 0)
        init(_ p: GlassNoteEditor) { parent = p }

        func restyle(_ v: UITextView, all: Bool = false) {
            guard v.markedTextRange == nil else { return }
            let store = v.textStorage, caret = v.isFirstResponder ? v.selectedRange : nil
            if all { GlassNoteLook.apply(store, NSRange(location: 0, length: store.length), caret: caret) } else {
                GlassNoteLook.apply(store, NSRange(location: min(last.location, store.length), length: 0), caret: caret)
                GlassNoteLook.apply(store, v.selectedRange, caret: caret)
            }
            last = v.selectedRange; v.typingAttributes = GlassNoteLook.base
            parent.tools.look(v)
        }
        func textViewDidChange(_ v: UITextView) {
            parent.change(v.text)
            restyle(v, all: v.textStorage.length < 20_000) // so a code block opening or closing shows everywhere
        }
        func textViewDidBeginEditing(_ v: UITextView) { restyle(v, all: v.textStorage.length < 20_000) }
        func textViewDidEndEditing(_ v: UITextView) { restyle(v, all: v.textStorage.length < 20_000) }
        func textViewDidChangeSelection(_ v: UITextView) {
            guard v.markedTextRange == nil, (v as? GlassNoteText)?.replacing != true else { return }
            // Never stop inside a highlight's hidden tag.
            let sel = v.selectedRange, all = v.text as NSString, lines = all.lineRange(for: NSRange(location: sel.location, length: 0))
            if sel.length == 0, sel.location != last.location {
                let at = sel.location - lines.location, forward = sel.location > last.location
                for x in NoteText.spans(all.substring(with: lines)) where x.tag {
                    for (a, b) in [(x.from, x.a), (x.b, x.to)] where at > a && at < b { v.selectedRange = NSRange(location: lines.location + (forward ? b : a), length: 0); return }
                }
            }
            // A block shows its ``` lines while the cursor is anywhere in it.
            restyle(v, all: (v.text.contains("```") || v.text.contains("~~~")) && all.length < 20_000)
        }
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText s: String) -> Bool {
            guard let v = view as? GlassNoteText, !v.replacing, v.markedTextRange == nil, v.undoManager?.isUndoing != true, v.undoManager?.isRedoing != true else { return true }
            let text = v.text ?? ""
            if s.isEmpty, range.length > 0, v.selectedRange.length == 0, NSMaxRange(range) == v.selectedRange.location,
               let r = NoteText.deleteNearTags(text, v.selectedRange.location) ?? (range.length == 1 ? NoteMarks.emptyPair(text, v.selectedRange.location) : nil) {
                v.replaceAll(with: (text as NSString).replacingCharacters(in: r, with: ""), selection: NSRange(location: r.location, length: 0)); return false
            }
            guard range.length == 0 else { return true }
            if NoteMarks.stepsPast(text, range.location, s) { v.selectedRange = NSRange(location: range.location + 1, length: 0); return false }
            if let r = NoteMarks.closes(text, range.location, s) ?? (s == "\n" ? NoteMarks.newLine(text, range.location) ?? NoteMarkdown.continueList(text, at: range.location) : nil) {
                v.replaceAll(with: r.text, selection: NSRange(location: r.at, length: 0)); return false
            }
            return true
        }
    }
}

final class GlassNoteText: UITextView, UIGestureRecognizerDelegate {
    fileprivate var replacing = false

    /// Changes the text as one step you can undo, touching only the part that's different.
    fileprivate func replaceAll(with new: String, selection: NSRange) {
        let a = text as NSString, b = new as NSString
        var head = 0, tail = 0
        while head < min(a.length, b.length), a.character(at: head) == b.character(at: head) { head += 1 }
        while tail < min(a.length, b.length) - head, a.character(at: a.length - 1 - tail) == b.character(at: b.length - 1 - tail) { tail += 1 }
        // Never split an emoji's two halves.
        if head > 0, UTF16.isLeadSurrogate(a.character(at: head - 1)) { head -= 1 }
        if tail > 0, UTF16.isTrailSurrogate(a.character(at: a.length - tail)) { tail -= 1 }
        replacing = true
        if let from = position(from: beginningOfDocument, offset: head), let to = position(from: beginningOfDocument, offset: a.length - tail), let range = textRange(from: from, to: to) {
            replace(range, withText: b.substring(with: NSRange(location: head, length: b.length - tail - head)))
        }
        if text != new { text = new }
        selectedRange = selection; replacing = false
        delegate?.textViewDidChange?(self)
    }

    /// Tapping a checkbox ticks it instead of moving the cursor.
    fileprivate func listenForTicks() {
        let t = UITapGestureRecognizer(target: self, action: #selector(tick)); t.delegate = self; t.cancelsTouchesInView = true
        gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }.forEach { $0.require(toFail: t) }
        addGestureRecognizer(t); ticks = t
    }
    private weak var ticks: UITapGestureRecognizer?
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { g === ticks ? box(at: g.location(in: self)) != nil : super.gestureRecognizerShouldBegin(g) }
    /// The line of the checkbox under a finger.
    private func box(at p: CGPoint) -> Int? {
        let at = layoutManager.characterIndex(for: CGPoint(x: p.x - textContainerInset.left, y: p.y - textContainerInset.top), in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        let store = textStorage; guard store.length > 0 else { return nil }
        let line = (store.string as NSString).lineRange(for: NSRange(location: min(at, store.length - 1), length: 0))
        var found: Int?
        store.enumerateAttribute(.noteMark, in: line) { v, r, stop in
            guard let m = v as? String, m != "•" else { return }
            let f = layoutManager.boundingRect(forGlyphRange: layoutManager.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: textContainer).offsetBy(dx: textContainerInset.left, dy: textContainerInset.top)
            if f.insetBy(dx: -14, dy: -6).contains(p) { found = (store.string as NSString).substring(to: r.location).reduce(0) { $1 == "\n" ? $0 + 1 : $0 }; stop.pointee = true }
        }
        return found
    }
    @objc private func tick(_ g: UITapGestureRecognizer) {
        guard let line = box(at: g.location(in: self)) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        replaceAll(with: NoteText.toggleTask(text, line: line), selection: selectedRange)
    }

    /// Long formulas shrink to fit, so they're drawn again when the page changes width.
    private var wide: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width != wide else { return }
        wide = bounds.width
        if text.contains("$") { DispatchQueue.main.async { [weak self] in guard let self else { return }; (self.delegate as? GlassNoteEditor.Coordinator)?.restyle(self, all: true) } }
    }
}

extension NSAttributedString.Key {
    /// A bullet or checkbox drawn in place of its Markdown.
    fileprivate static let noteMark = NSAttributedString.Key("CourseLoadListMark")
    /// A formula drawn in place of its source.
    fileprivate static let noteFormula = NSAttributedString.Key("CourseLoadFormula")
    /// The rounded shade behind code, and behind a formula's source while you edit it.
    fileprivate static let noteChip = NSAttributedString.Key("CourseLoadChip")
    /// A block of code: which one, counted by its first line. Below zero while it has no end yet.
    fileprivate static let noteBlock = NSAttributedString.Key("CourseLoadBlock")
}
private final class Formula: NSObject { let d: MathText.Drawing; init(_ d: MathText.Drawing) { self.d = d } }

/// Draws bullets, checkboxes and formulas where the Markdown marks are hidden.
private final class GlassNoteLayout: NSLayoutManager, NSLayoutManagerDelegate {
    override init() { super.init(); delegate = self }
    required init?(coder: NSCoder) { fatalError() }

    /// Makes a line tall enough for its formulas.
    func layoutManager(_ lm: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<CGRect>, lineFragmentUsedRect used: UnsafeMutablePointer<CGRect>, baselineOffset base: UnsafeMutablePointer<CGFloat>, in box: NSTextContainer, forGlyphRange glyphs: NSRange) -> Bool {
        guard let store = textStorage else { return false }
        var up: CGFloat = 0, down: CGFloat = 0
        store.enumerateAttribute(.noteFormula, in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)) { v, _, _ in if let f = v as? Formula { up = max(up, f.d.up + 3); down = max(down, f.d.down + 4) } }
        let top = max(0, up - base.pointee), bottom = max(0, down - (rect.pointee.height - base.pointee))
        guard up > 0, top + bottom > 0 else { return false }
        base.pointee += top; rect.pointee.size.height += top + bottom; used.pointee.size.height += top + bottom
        return true
    }
    override func drawBackground(forGlyphRange range: NSRange, at origin: CGPoint) {
        if let store = textStorage, let box = textContainers.first {
            let all = NSRange(location: 0, length: store.length), shown = characterRange(forGlyphRange: range, actualGlyphRange: nil)
            var i = shown.location
            while i < NSMaxRange(shown) {
                var r = NSRange(); defer { i = max(i + 1, NSMaxRange(r)) }
                guard let id = store.attribute(.noteBlock, at: i, longestEffectiveRange: &r, in: all) as? Int else { continue }
                let b = boundingRect(forGlyphRange: glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: box), k = box.lineFragmentPadding, top: CGFloat = -6, bottom: CGFloat = id < 0 ? 0 : -5 // into the space above and below
                let path = UIBezierPath(roundedRect: CGRect(x: k, y: b.minY + top, width: box.size.width - k * 2, height: b.height - top - bottom).offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0.5, dy: 0.5), cornerRadius: 13)
                UIColor(Ink.ink).withAlphaComponent(0.06).setFill(); path.fill(); UIColor(Ink.ink).withAlphaComponent(0.1).setStroke(); path.stroke()
            }
            store.enumerateAttribute(.noteChip, in: shown) { v, r, _ in
                guard v != nil else { return }
                let g = glyphRange(forCharacterRange: r, actualCharacterRange: nil), size = GlassNoteLook.size(store, r.location)
                UIColor(Ink.ink).withAlphaComponent(0.09).setFill()
                enumerateLineFragments(forGlyphRange: g) { frag, _, _, line, _ in
                    let part = NSIntersectionRange(g, line); guard part.length > 0 else { return }
                    let b = self.boundingRect(forGlyphRange: part, in: box), y = frag.minY + self.location(forGlyphAt: part.location).y
                    UIBezierPath(roundedRect: CGRect(x: b.minX - 3, y: y - size * 1.02, width: b.width + 6, height: size * 1.38).offsetBy(dx: origin.x, dy: origin.y), cornerRadius: 6).fill()
                }
            }
        }
        super.drawBackground(forGlyphRange: range, at: origin)
    }
    override func drawGlyphs(forGlyphRange range: NSRange, at origin: CGPoint) {
        super.drawGlyphs(forGlyphRange: range, at: origin)
        guard let store = textStorage, let box = textContainers.first else { return }
        let shown = characterRange(forGlyphRange: range, actualGlyphRange: nil)
        store.enumerateAttribute(.noteFormula, in: shown) { v, r, _ in
            guard let d = (v as? Formula)?.d else { return }
            let g = glyphIndexForCharacter(at: r.location), frag = lineFragmentRect(forGlyphAt: g, effectiveRange: nil), p = location(forGlyphAt: g)
            d.image.withTintColor(UIColor(Ink.ink), renderingMode: .alwaysOriginal).draw(in: CGRect(x: origin.x + frag.minX + p.x + 1, y: origin.y + frag.minY + p.y - d.up, width: d.width, height: d.up + d.down))
        }
        store.enumerateAttribute(.noteMark, in: shown) { v, r, _ in
            guard let mark = v as? String else { return }
            let g = glyphRange(forCharacterRange: r, actualCharacterRange: nil), f = boundingRect(forGlyphRange: g, in: box).offsetBy(dx: origin.x, dy: origin.y), size = GlassNoteLook.body
            let base = origin.y + lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil).minY + location(forGlyphAt: g.location).y // a formula makes its line taller
            if mark == "•" {
                UIColor(Ink.accent).setFill(); UIBezierPath(ovalIn: CGRect(x: f.minX + 1, y: base - size * 0.48, width: size * 0.34, height: size * 0.34)).fill()
            } else {
                let c = UIImage.SymbolConfiguration(pointSize: size * 1.1, weight: .regular).applying(UIImage.SymbolConfiguration(paletteColors: mark == "x" ? [UIColor(Ink.onAccent), UIColor(Ink.accent)] : [UIColor(Ink.quiet)]))
                if let i = UIImage(systemName: mark == "x" ? "checkmark.square.fill" : "square", withConfiguration: c) { i.draw(at: CGPoint(x: f.minX, y: base - size * 0.36 - i.size.height / 2)) }
            }
        }
    }
}

/// How each piece of Markdown looks while you write.
@MainActor
private enum GlassNoteLook {
    private static let list = try! NSRegularExpression(pattern: #"^(\s*(?:>\s?)*)([-*+] \[([ xX])\] |[-*+] |\d+[.)] )"#)
    private static let heading = try! NSRegularExpression(pattern: #"^(#{1,6}) "#)
    private static let quote = try! NSRegularExpression(pattern: #"^\s*>[\s>]*(?:\[![\w-]+\][-+]?)?"#)
    nonisolated static var body: CGFloat { UIFont.preferredFont(forTextStyle: .body).pointSize }
    private static func lines(_ more: (NSMutableParagraphStyle) -> Void = { _ in }) -> NSMutableParagraphStyle { let p = NSMutableParagraphStyle(); p.lineSpacing = 4; p.paragraphSpacing = 4; more(p); return p }
    static var base: [NSAttributedString.Key: Any] { [.font: UIFont.systemFont(ofSize: body), .foregroundColor: UIColor(Ink.ink), .paragraphStyle: lines()] }
    private static let hidden: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 0.01), .foregroundColor: UIColor.clear]
    private static var dim: [NSAttributedString.Key: Any] { [.foregroundColor: UIColor(Ink.quiet)] }

    /// Restyles the lines that touch `range`. `caret` nil: nothing is being typed.
    static func apply(_ store: NSTextStorage, _ range: NSRange, caret: NSRange?) {
        let all = store.string as NSString
        guard all.length > 0 else { return }
        let body = body, wide = store.layoutManagers.first?.textContainers.first?.size.width ?? 0, widest = wide > 100 ? wide : 320
        let lines = all.lineRange(for: range), code = all.range(of: "```").location != NSNotFound || all.range(of: "~~~").location != NSNotFound
        let fences = code ? NoteText.fences(all.components(separatedBy: "\n")) : []
        var number = code ? all.substring(to: lines.location).filter { $0 == "\n" }.count : 0, at = lines.location
        func touched(_ a: Int, _ b: Int) -> Bool { caret.map { $0.location <= b && NSMaxRange($0) >= a } ?? false }
        let here = caret.map { c in (from: all.substring(to: c.location).filter { $0 == "\n" }.count, to: all.substring(to: NSMaxRange(c)).filter { $0 == "\n" }.count) }
        func open(_ a: Int, _ b: Int) -> Bool { here.map { $0.from <= b && $0.to >= a } ?? false }
        store.beginEditing(); store.setAttributes(base, range: lines)
        while at < NSMaxRange(lines) {
            let full = all.lineRange(for: NSRange(location: at, length: 0)), line = all.substring(with: full).trimmingCharacters(in: .newlines), n = (line as NSString).length, whole = NSRange(location: 0, length: n)
            defer { at = NSMaxRange(full); number += 1 }
            func set(_ a: [NSAttributedString.Key: Any], _ from: Int, _ to: Int) { if to > from { store.addAttributes(a, range: NSRange(location: at + from, length: to - from)) } }
            if let f = fences.first(where: { $0.from <= number && number <= $0.to }) {
                let edge = number == f.from || number == f.to && f.closed
                let p = Self.lines { p in
                    p.firstLineHeadIndent = 13; p.headIndent = 13; p.tailIndent = -13; p.lineSpacing = 3; p.paragraphSpacing = 0
                    if number == f.from { p.paragraphSpacingBefore = 13 }; if number == f.to, f.closed { p.paragraphSpacing = 11 } // half is inside the panel, half around it
                }
                store.addAttributes([.font: UIFont.monospacedSystemFont(ofSize: body * (edge ? 0.7 : 0.85), weight: .regular), .paragraphStyle: p, .noteBlock: f.closed ? f.from : -1 - f.from], range: full)
                if edge {
                    // The marks hide until the cursor is in the block; a language after them stays. The lines keep their height, so nothing jumps.
                    let marks = n - (String(line.drop { $0 == " " || $0 == "`" || $0 == "~" }) as NSString).length
                    set(dim, 0, n)
                    if !open(f.from, f.to) { set([.foregroundColor: UIColor.clear], 0, marks); if marks < n { set([.kern: -body * 0.42], 0, marks) } } // the language starts at the edge
                }
                continue
            }
            if let h = heading.firstMatch(in: line, range: whole) {
                let level = h.range(at: 1).length
                set([.font: UIFont.systemFont(ofSize: body * (level == 1 ? 1.45 : level == 2 ? 1.25 : 1.1), weight: .bold)], 0, n)
                set(touched(at, at + n) ? dim : hidden, 0, h.range.length)
            } else if let l = list.firstMatch(in: line, range: whole) {
                let m = l.range(at: 2), p = Self.lines()
                // Wrapped lines start under the words, not under the bullet.
                p.headIndent = ((line as NSString).substring(to: NSMaxRange(m)) as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: body)]).width
                set(dim, 0, NSMaxRange(m)); defer { set([.paragraphStyle: p], 0, n) }
                let mark = (line as NSString).substring(with: m), box = l.range(at: 3)
                if !(mark.first?.isNumber ?? true), caret?.length ?? 0 > 0 || !touched(at + m.location, at + NSMaxRange(m) - 1) {
                    let tick = box.location == NSNotFound ? "•" : (line as NSString).substring(with: box).lowercased() == "x" ? "x" : "o"
                    set([.noteMark: tick, .foregroundColor: UIColor.clear], m.location, NSMaxRange(m) - 1)
                    if tick == "•" { set([.kern: body * 0.12], m.location, NSMaxRange(m)); p.headIndent += body * 0.24 }
                    if tick == "x" { set([.foregroundColor: UIColor(Ink.quiet), .strikethroughStyle: NSUnderlineStyle.single.rawValue], NSMaxRange(m), n) }
                }
            } else if let q = quote.firstMatch(in: line, range: whole) { set(dim, 0, q.range.length) }
            for x in NoteText.spans(line) {
                let words = NSRange(location: at + x.a, length: x.b - x.a)
                switch x.kind {
                case .bold: trait(store, words, .traitBold)
                case .italic: trait(store, words, .traitItalic)
                case .strike: set([.strikethroughStyle: NSUnderlineStyle.single.rawValue], x.a, x.b)
                case .highlight: set([.backgroundColor: (x.color ?? .yellow).fill], x.a, x.b)
                case .code:
                    let open = touched(at + x.from, at + x.to)
                    set([.font: UIFont.monospacedSystemFont(ofSize: size(store, at + x.a) * 0.9, weight: .regular), .noteChip: "code"], open ? x.from : x.a, open ? x.to : x.b)
                case .math:
                    let w = NoteMarks.whole(x, line as NSString), big = size(store, at + x.a)
                    if !touched(at + w.from, at + w.to), let d = MathText.draw((line as NSString).substring(with: NSRange(location: x.a, length: x.b - x.a)), size: big * 1.12, color: .black, widest: max(80, widest - 50)) {
                        // The first mark is stretched to the drawing's width; the rest takes no room.
                        let f = UIFont.systemFont(ofSize: big); set(hidden, w.from + 1, w.to)
                        set([.font: f, .foregroundColor: UIColor.clear, .noteFormula: Formula(d), .kern: d.width + 2 - ("$" as NSString).size(withAttributes: [.font: f]).width], w.from, w.from + 1)
                    } else {
                        set([.font: UIFont.monospacedSystemFont(ofSize: big * 0.9, weight: .regular), .noteChip: "math"], w.from, w.to); set(dim, w.from, x.a); set(dim, x.b, w.to)
                    }
                    continue
                case .wiki, .link, .url, .image: set([.foregroundColor: UIColor(Ink.accent)], x.a, x.b)
                case .embed, .comment: set(dim, x.from, x.to); continue
                case .esc: break
                }
                let mark = x.tag || !touched(at + x.from, at + x.to) ? hidden : dim
                set(mark, x.from, x.a); set(mark, x.b, x.to)
                if x.kind == .code, !touched(at + x.from, at + x.to) { set([.kern: 3], x.a - 1, x.a); set([.kern: 3], x.b, x.b + 1) } // room for the shade's ends
            }
        }
        store.endEditing()
    }
    nonisolated static func size(_ store: NSTextStorage, _ at: Int) -> CGFloat { let s = (store.attribute(.font, at: at, effectiveRange: nil) as? UIFont)?.pointSize ?? body; return s > 1 ? s : body }
    private static func trait(_ store: NSTextStorage, _ r: NSRange, _ t: UIFontDescriptor.SymbolicTraits) {
        guard r.length > 0 else { return }
        store.enumerateAttribute(.font, in: r) { v, part, _ in
            guard let f = v as? UIFont, f.pointSize > 1, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(t)) else { return }
            store.addAttribute(.font, value: UIFont(descriptor: d, size: f.pointSize), range: part)
        }
    }
}

/// The formatting buttons, on glass just above the keyboard. While the cursor is in a formula, how it will look sits over them.
@available(iOS 26.0, *)
struct GlassNoteBar: View {
    @ObservedObject var tools: GlassNoteTools
    @State private var colors = false
    var body: some View {
        VStack(spacing: 8) {
            if let f = tools.formula {
                Group {
                    if let d = MathText.draw(f, size: 22, color: .black, widest: 300) { Image(uiImage: d.image).foregroundStyle(Ink.ink).accessibilityLabel("Formula: " + f) }
                    else { Text("Type a formula, like \(Text("x^2").monospaced()) or \(Text(#"\frac{a}{b}"#).monospaced())").font(.subheadline).foregroundStyle(Ink.quiet) }
                }.padding(.horizontal, 16).padding(.vertical, 9).background(Ink.under, in: .rect(cornerRadius: 18)).glassEffect(.regular, in: .rect(cornerRadius: 18)).transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            if colors {
                HStack(spacing: 4) {
                    ForEach(NoteText.Highlight.allCases, id: \.self) { h in
                        Button { tools.apply(.highlight(h)); colors = false } label: { Circle().fill(h.swatch).overlay { Circle().strokeBorder(Ink.ink.opacity(tools.highlight == h ? 0.9 : 0.2), lineWidth: tools.highlight == h ? 2.5 : 1) }.frame(width: 28, height: 28).frame(width: 46, height: 46).contentShape(.rect) }
                            .buttonStyle(.plain).accessibilityLabel("\(h.rawValue.capitalized) highlight").accessibilityAddTraits(tools.highlight == h ? .isSelected : [])
                    }
                }.padding(.horizontal, 8).glassEffect(.regular, in: .capsule).transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            HStack(spacing: 0) {
                tool("Heading", "textformat.size") { tools.apply(.heading) }
                tool("Bold", "bold", tools.bold) { tools.apply(.bold) }
                tool("Italic", "italic", tools.italic) { tools.apply(.italic) }
                tool("Highlight", "highlighter", colors || tools.highlight != nil) { colors.toggle() }
                tool("Bulleted list", "list.bullet") { tools.apply(.bullet) }
                tool("Numbered list", "list.number") { tools.apply(.number) }
                tool("Checklist", "checklist") { tools.apply(.task) }
                tool("Code", "chevron.left.forwardslash.chevron.right", tools.code) { tools.mark(.code) }
                tool("Formula", "function", tools.math) { tools.mark(.math) }
            }.padding(.horizontal, 8).frame(height: 50).glassEffect(.regular.interactive(), in: .capsule)
        }
        .padding(.horizontal, 12).padding(.bottom, 8).animation(.snappy(duration: 0.25), value: colors).animation(.snappy(duration: 0.25), value: tools.formula == nil).dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
    private func tool(_ name: String, _ symbol: String, _ on: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).foregroundStyle(on ? Ink.accent : Ink.ink).frame(maxWidth: .infinity).frame(height: 36).background(on ? Ink.accent.opacity(0.17) : .clear, in: .capsule).frame(height: 50).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
