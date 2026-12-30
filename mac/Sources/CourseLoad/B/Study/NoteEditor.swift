import SwiftUI

/// Lets the buttons and menus reach the text.
@MainActor @Observable
final class NoteTools {
    @ObservationIgnored fileprivate weak var view: NoteTextView?
    fileprivate(set) var bold = false
    fileprivate(set) var italic = false
    fileprivate(set) var highlight: NoteText.Highlight?
    fileprivate(set) var code = false
    fileprivate(set) var math = false

    func apply(_ t: NoteMarkdown.Tool) {
        guard let v = view else { return }
        let r = NoteMarkdown.format(v.string, v.selectedRange(), t)
        v.replaceAll(with: r.text, selection: r.selection)
        v.window?.makeFirstResponder(v)
    }
    /// Turns the selected words into code or a formula and back, or starts an empty one.
    func mark(_ k: NoteText.Kind) {
        guard let v = view else { return }
        let r = NoteMarks.toggle(v.string, v.selectedRange(), k)
        v.window?.makeFirstResponder(v) // first, so the marks around the cursor show
        if r.text != v.string { v.replaceAll(with: r.text, selection: r.selection) }
    }
    func focus() { if let v = view { v.window?.makeFirstResponder(v) } }
    fileprivate func look(_ v: NSTextView) {
        let all = v.string as NSString, sel = v.selectedRange(), lines = all.lineRange(for: sel)
        let now = NoteText.active(all.substring(with: lines), NSRange(location: sel.location - lines.location, length: sel.length))
        let code = NoteMarks.around(v.string, sel, .code) != nil || NoteMarks.block(v.string, sel.location) != nil, math = NoteMarks.around(v.string, sel, .math) != nil
        DispatchQueue.main.async { if code != self.code { self.code = code }; if math != self.math { self.math = math }; if now != (self.bold, self.italic, self.highlight) { (self.bold, self.italic, self.highlight) = now } }
    }
}

/// A note's text. It's Markdown underneath, the same as in Obsidian, but shows bold as bold,
/// bullets as bullets and so on; the marks appear only where the cursor is.
struct NoteEditor: NSViewRepresentable {
    var id: String, text: String, tools: NoteTools
    var inset = NSSize(width: 40, height: 10)
    var change: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let store = NSTextStorage(), layout = NoteLayout(), box = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        box.widthTracksTextView = true
        store.addLayoutManager(layout); layout.addTextContainer(box)
        let v = NoteTextView(frame: .zero, textContainer: box), scroll = NSScrollView()
        v.delegate = context.coordinator
        v.isRichText = false; v.allowsUndo = true; v.drawsBackground = false; v.usesFindBar = true; v.isIncrementalSearchingEnabled = true
        // Curly quotes and long dashes would change what Markdown and Obsidian see.
        v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false; v.isAutomaticTextReplacementEnabled = false
        v.isContinuousSpellCheckingEnabled = true
        v.textContainerInset = inset; v.typingAttributes = NoteLook.base; v.insertionPointColor = NSColor(Ink.accent)
        v.minSize = .zero; v.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        v.isVerticallyResizable = true; v.autoresizingMask = .width
        v.setAccessibilityLabel("Note")
        scroll.documentView = v; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.scrollerStyle = .overlay
        scroll.contentInsets.bottom = 80; scroll.automaticallyAdjustsContentInsets = false
        context.coordinator.show(v, id, text)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let v = scroll.documentView as? NoteTextView else { return }
        let c = context.coordinator, dark = context.environment.colorScheme == .dark
        c.parent = self; tools.view = v
        if v.textContainerInset != inset { v.textContainerInset = inset }
        if c.id != id { c.show(v, id, text) }
        else if v.string != text, !v.hasMarkedText() {
            // Changed somewhere else, such as in Obsidian: keep the cursor by the same words.
            let sel = v.selectedRange(), old = v.string, a = NoteMarkdown.moveCursor(old, text, sel.location), b = NoteMarkdown.moveCursor(old, text, NSMaxRange(sel))
            v.string = text; v.setSelectedRange(NSRange(location: a, length: max(0, b - a))); c.undo.removeAllActions(); c.restyle(v, all: true)
        }
        if c.dark != dark { c.dark = dark; c.restyle(v, all: true) }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteEditor, id = "", dark: Bool?
        let undo = UndoManager()
        private var last = NSRange(location: 0, length: 0)
        init(_ p: NoteEditor) { parent = p }

        func show(_ v: NoteTextView, _ id: String, _ text: String) {
            self.id = id; parent.tools.view = v
            v.string = text; v.setSelectedRange(NSRange(location: 0, length: 0)); v.scroll(.zero)
            undo.removeAllActions(); restyle(v, all: true)
        }
        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func restyle(_ v: NSTextView, all: Bool = false) {
            guard !v.hasMarkedText(), let store = v.textStorage else { return }
            let caret = v.window?.firstResponder === v ? v.selectedRange() : nil
            if all { NoteLook.apply(store, NSRange(location: 0, length: store.length), caret: caret) } else {
                NoteLook.apply(store, NSRange(location: min(last.location, store.length), length: 0), caret: caret)
                NoteLook.apply(store, v.selectedRange(), caret: caret)
            }
            last = v.selectedRange(); v.typingAttributes = NoteLook.base
            parent.tools.look(v)
            (v as? NoteTextView)?.preview(caret)
        }
        func textDidChange(_ n: Notification) {
            guard let v = n.object as? NSTextView else { return }
            parent.change(v.string)
            restyle(v, all: (v.textStorage?.length ?? 0) < 20_000) // so a code block opening or closing shows everywhere
        }
        func textDidBeginEditing(_ n: Notification) { if let v = n.object as? NSTextView { restyle(v) } }
        func textDidEndEditing(_ n: Notification) { if let v = n.object as? NSTextView { restyle(v) } }
        func textViewDidChangeSelection(_ n: Notification) {
            guard let v = n.object as? NoteTextView, !v.hasMarkedText(), !v.replacing else { return }
            // Never stop inside a highlight's hidden tag.
            let sel = v.selectedRange(), all = v.string as NSString, lines = all.lineRange(for: NSRange(location: sel.location, length: 0))
            if sel.length == 0, sel.location != last.location {
                let at = sel.location - lines.location, forward = sel.location > last.location
                for x in NoteText.spans(all.substring(with: lines)) where x.tag {
                    for (a, b) in [(x.from, x.a), (x.b, x.to)] where at > a && at < b { v.setSelectedRange(NSRange(location: lines.location + (forward ? b : a), length: 0)); return }
                }
            }
            // A block shows its ``` lines while the cursor is anywhere in it.
            restyle(v, all: (v.string.contains("```") || v.string.contains("~~~")) && (v.string as NSString).length < 20_000)
        }
        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString s: String?) -> Bool {
            guard let v = view as? NoteTextView, !v.replacing, !v.hasMarkedText(), !undo.isUndoing, !undo.isRedoing, let s else { return true }
            if s.isEmpty, range.length > 0, v.selectedRange().length == 0, NSMaxRange(range) == v.selectedRange().location, let r = NoteText.deleteNearTags(v.string, v.selectedRange().location) ?? (range.length == 1 ? NoteMarks.emptyPair(v.string, v.selectedRange().location) : nil) {
                v.replaceAll(with: (v.string as NSString).replacingCharacters(in: r, with: ""), selection: NSRange(location: r.location, length: 0)); return false
            }
            if range.length == 0, NoteMarks.stepsPast(v.string, range.location, s) { v.setSelectedRange(NSRange(location: range.location + 1, length: 0)); return false }
            if range.length == 0, let r = NoteMarks.closes(v.string, range.location, s) { v.replaceAll(with: r.text, selection: NSRange(location: r.at, length: 0)); return false }
            if s == "\n", range.length == 0, let r = NoteMarks.newLine(v.string, range.location) { v.replaceAll(with: r.text, selection: NSRange(location: r.at, length: 0)); return false }
            if s == "\n", range.length == 0, let r = NoteMarkdown.continueList(v.string, at: range.location) { v.replaceAll(with: r.text, selection: NSRange(location: r.at, length: 0)); return false }
            return true
        }
    }
}

final class NoteTextView: NSTextView {
    fileprivate var replacing = false

    /// Changes the text as one step you can undo, touching only the part that's different.
    fileprivate func replaceAll(with new: String, selection: NSRange) {
        let a = string as NSString, b = new as NSString
        var head = 0, tail = 0
        while head < min(a.length, b.length), a.character(at: head) == b.character(at: head) { head += 1 }
        while tail < min(a.length, b.length) - head, a.character(at: a.length - 1 - tail) == b.character(at: b.length - 1 - tail) { tail += 1 }
        if head > 0, UTF16.isLeadSurrogate(a.character(at: head - 1)) { head -= 1 }
        if tail > 0, UTF16.isTrailSurrogate(a.character(at: a.length - tail)) { tail -= 1 }
        let range = NSRange(location: head, length: a.length - head - tail), words = b.substring(with: NSRange(location: head, length: b.length - head - tail))
        breakUndoCoalescing() // its own step, apart from the typing before it
        replacing = true
        if shouldChangeText(in: range, replacementString: words) { textStorage?.replaceCharacters(in: range, with: words) }
        setSelectedRange(selection); replacing = false
        didChangeText(); breakUndoCoalescing()
    }

    /// Code and formulas aren't words to check.
    override func setSpellingState(_ value: Int, range: NSRange) {
        if value != 0, let s = textStorage, NSMaxRange(range) <= s.length {
            var skip = false
            s.enumerateAttributes(in: range) { a, _, stop in if a[.chip] != nil || a[.block] != nil || a[.formula] != nil || (a[.font] as? NSFont)?.pointSize ?? 15 < 1 { skip = true; stop.pointee = true } }
            if skip { return }
        }
        super.setSpellingState(value, range: range)
    }
    private var bubble: NSHostingView<FormulaPreview>?
    /// Shows the formula the cursor is in as it will look, just under it.
    fileprivate func preview(_ caret: NSRange?) {
        guard let caret, let store = textStorage, let lm = layoutManager, let box = textContainer, let x = NoteMarks.around(string, caret, .math),
              x.a == x.b || store.attribute(.chip, at: x.a, effectiveRange: nil) as? String == "math" else { bubble?.removeFromSuperview(); bubble = nil; return }
        let b = bubble ?? NSHostingView(rootView: FormulaPreview(source: ""))
        b.rootView = FormulaPreview(source: (string as NSString).substring(with: NSRange(location: x.a, length: x.b - x.a)), widest: max(120, bounds.width - textContainerInset.width * 2 - 40))
        if bubble == nil { addSubview(b); bubble = b }
        let r = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: NSRange(location: x.from, length: x.to - x.from), actualCharacterRange: nil), in: box).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
        let size = b.fittingSize, clear = visibleRect.maxY - 84 // above the formatting buttons
        let y = r.maxY + 4 + size.height > clear && r.minY - size.height - 4 > visibleRect.minY ? r.minY - size.height - 4 : r.maxY + 4
        b.frame = NSRect(origin: NSPoint(x: min(max(8, r.minX - 12), max(8, bounds.width - size.width - 12)), y: y), size: size)
    }
    /// Long formulas shrink to fit, so they're drawn again when the page changes width.
    override func setFrameSize(_ s: NSSize) {
        let wider = s.width != frame.width; super.setFrameSize(s)
        guard wider, string.contains("$") else { return }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(refit), object: nil); perform(#selector(refit), with: nil, afterDelay: 0.15)
    }
    @objc private func refit() { (delegate as? NoteEditor.Coordinator)?.restyle(self, all: true) }

    /// Clicking a checkbox ticks it instead of moving the cursor.
    override func mouseDown(with e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil), at = characterIndexForInsertion(at: p), s = string as NSString
        if let store = textStorage, let lm = layoutManager, let box = textContainer {
            for i in [at, at - 1] where i >= 0 && i < store.length {
                var r = NSRange()
                guard let m = store.attribute(.listMark, at: i, longestEffectiveRange: &r, in: NSRange(location: 0, length: store.length)) as? String, m != "•" else { continue }
                let f = lm.boundingRect(forGlyphRange: lm.glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: box).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
                guard f.insetBy(dx: -3, dy: -2).contains(p) else { continue }
                let line = s.substring(to: r.location).reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
                replaceAll(with: NoteText.toggleTask(string, line: line), selection: selectedRange())
                return
            }
        }
        super.mouseDown(with: e)
    }
}

extension NSAttributedString.Key {
    static let listMark = NSAttributedString.Key("CourseLoadListMark")
    /// A formula drawn in place of its source.
    static let formula = NSAttributedString.Key("CourseLoadFormula")
    /// The rounded shade behind code, and behind a formula's source ("math") while you edit it.
    static let chip = NSAttributedString.Key("CourseLoadChip")
    /// A block of code: which one, counted by its first line. Below zero while it has no end yet.
    static let block = NSAttributedString.Key("CourseLoadBlock")
}
private final class Formula: NSObject { let d: MathText.Drawing; init(_ d: MathText.Drawing) { self.d = d } }

/// What the formula being typed looks like.
private struct FormulaPreview: View {
    var source: String, widest: CGFloat = 400
    var body: some View {
        Group {
            if let d = MathText.draw(source, size: 19, color: NSColor(Ink.ink), widest: widest) { Image(nsImage: d.image).accessibilityLabel("Formula: " + source) } else {
                HStack(spacing: 6) { Text("Type a formula, like"); Text(#"x^2"#).monospaced(); Text("or"); Text(#"\frac{a}{b}"#).monospaced() }.font(.system(size: 13)).foregroundStyle(Ink.quiet)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 7).background(Ink.under, in: .rect(cornerRadius: 13)).glassEffect(.regular, in: .rect(cornerRadius: 13)).padding(6).fixedSize().allowsHitTesting(false)
    }
}

/// Draws bullets, checkboxes and formulas where the Markdown marks are hidden.
private final class NoteLayout: NSLayoutManager, NSLayoutManagerDelegate {
    override init() { super.init(); delegate = self }
    required init?(coder: NSCoder) { fatalError() }

    /// Makes a line tall enough for its formulas.
    func layoutManager(_ lm: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>, lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>, baselineOffset base: UnsafeMutablePointer<CGFloat>, in box: NSTextContainer, forGlyphRange glyphs: NSRange) -> Bool {
        guard let store = textStorage else { return false }
        var up: CGFloat = 0, down: CGFloat = 0
        store.enumerateAttribute(.formula, in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)) { v, _, _ in if let f = v as? Formula { up = max(up, f.d.up + 3); down = max(down, f.d.down + 4) } }
        let top = max(0, up - base.pointee), bottom = max(0, down - (rect.pointee.height - base.pointee))
        guard up > 0, top + bottom > 0 else { return false }
        base.pointee += top; rect.pointee.size.height += top + bottom; used.pointee.size.height += top + bottom
        return true
    }
    override func drawBackground(forGlyphRange range: NSRange, at origin: NSPoint) {
        if let store = textStorage, let box = textContainers.first {
            let all = NSRange(location: 0, length: store.length), shown = characterRange(forGlyphRange: range, actualGlyphRange: nil)
            var i = shown.location
            while i < NSMaxRange(shown) {
                var r = NSRange(); defer { i = max(i + 1, NSMaxRange(r)) }
                guard let id = store.attribute(.block, at: i, longestEffectiveRange: &r, in: all) as? Int else { continue }
                let b = boundingRect(forGlyphRange: glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: box), k = box.lineFragmentPadding, top: CGFloat = -6, bottom: CGFloat = id < 0 ? 0 : -5 // into the space above and below
                let panel = NSRect(x: k, y: b.minY + top, width: box.size.width - k * 2, height: b.height - top - bottom).offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: 0.5, dy: 0.5), path = NSBezierPath(roundedRect: panel, xRadius: 11, yRadius: 11)
                NSColor(Ink.ink).withAlphaComponent(0.06).setFill(); path.fill(); NSColor(Ink.ink).withAlphaComponent(0.1).setStroke(); path.stroke()
            }
            store.enumerateAttribute(.chip, in: characterRange(forGlyphRange: range, actualGlyphRange: nil)) { v, r, _ in
                guard v != nil else { return }
                let g = glyphRange(forCharacterRange: r, actualCharacterRange: nil)
                NSColor(Ink.ink).withAlphaComponent(0.09).setFill()
                enumerateLineFragments(forGlyphRange: g) { frag, _, _, line, _ in
                    let part = NSIntersectionRange(g, line); guard part.length > 0 else { return }
                    let b = self.boundingRect(forGlyphRange: part, in: box), y = frag.minY + self.location(forGlyphAt: part.location).y
                    NSBezierPath(roundedRect: NSRect(x: b.minX - 3, y: y - 14, width: b.width + 6, height: 19).offsetBy(dx: origin.x, dy: origin.y), xRadius: 5, yRadius: 5).fill()
                }
            }
        }
        super.drawBackground(forGlyphRange: range, at: origin)
    }
    override func drawGlyphs(forGlyphRange range: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: range, at: origin)
        guard let store = textStorage, let box = textContainers.first else { return }
        store.enumerateAttribute(.formula, in: characterRange(forGlyphRange: range, actualGlyphRange: nil)) { v, r, _ in
            guard let d = (v as? Formula)?.d else { return }
            let g = glyphIndexForCharacter(at: r.location), frag = lineFragmentRect(forGlyphAt: g, effectiveRange: nil), p = location(forGlyphAt: g)
            d.image.draw(in: NSRect(x: origin.x + frag.minX + p.x + 1, y: origin.y + frag.minY + p.y - d.up, width: d.width, height: d.up + d.down), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        store.enumerateAttribute(.listMark, in: characterRange(forGlyphRange: range, actualGlyphRange: nil)) { v, r, _ in
            guard let mark = v as? String else { return }
            let g = glyphRange(forCharacterRange: r, actualCharacterRange: nil), f = boundingRect(forGlyphRange: g, in: box).offsetBy(dx: origin.x, dy: origin.y)
            let base = origin.y + lineFragmentRect(forGlyphAt: g.location, effectiveRange: nil).minY + location(forGlyphAt: g.location).y // a formula makes its line taller
            if mark == "•" {
                NSColor(Ink.accent).setFill(); NSBezierPath(ovalIn: NSRect(x: f.minX + 1, y: base - 7.5, width: 5, height: 5)).fill()
            } else {
                let c = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: mark == "x" ? [NSColor(Ink.onAccent), NSColor(Ink.accent)] : [NSColor(Ink.quiet)]))
                if let i = NSImage(systemSymbolName: mark == "x" ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?.withSymbolConfiguration(c) { i.draw(in: NSRect(x: f.minX, y: base - 13, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
            }
        }
    }
}

/// How each piece of Markdown looks while you write (the iPhone's NoteLook, with drawn bullets).
@MainActor
private enum NoteLook {
    private static let list = try! NSRegularExpression(pattern: #"^(\s*(?:>\s?)*)([-*+] \[([ xX])\] |[-*+] |\d+[.)] )"#)
    private static let heading = try! NSRegularExpression(pattern: #"^(#{1,6}) "#)
    private static let quote = try! NSRegularExpression(pattern: #"^\s*>[\s>]*(?:\[![\w-]+\][-+]?)?"#)
    static var base: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 5; p.paragraphSpacing = 3
        return [.font: NSFont.systemFont(ofSize: 15.5), .foregroundColor: NSColor(Ink.ink), .paragraphStyle: p]
    }
    private static let hidden: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 0.01), .foregroundColor: NSColor.clear]
    private static var dim: [NSAttributedString.Key: Any] { [.foregroundColor: NSColor(Ink.quiet)] }

    static func apply(_ store: NSTextStorage, _ range: NSRange, caret: NSRange?) {
        let all = store.string as NSString
        guard all.length > 0 else { return }
        let widest = store.layoutManagers.first?.textContainers.first?.size.width ?? 600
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
                let edge = number == f.from || number == f.to && f.closed, p = NSMutableParagraphStyle(); p.firstLineHeadIndent = 14; p.headIndent = 14; p.tailIndent = -14; p.lineSpacing = 3
                if number == f.from { p.paragraphSpacingBefore = 13 }; if number == f.to, f.closed { p.paragraphSpacing = 11 } // half is inside the panel, half around it
                store.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: edge ? 11 : 13.5, weight: .regular), .paragraphStyle: p, .block: f.closed ? f.from : -1 - f.from], range: full)
                if edge {
                    // The marks hide until the cursor is in the block; a language after them stays. The lines keep their height, so nothing jumps.
                    let marks = (line as NSString).length - (String(line.drop { $0 == " " || $0 == "`" || $0 == "~" }) as NSString).length
                    set(dim, 0, n); if !open(f.from, f.to) { set([.foregroundColor: NSColor.clear], 0, marks) }
                    if marks < n, !open(f.from, f.to) { set([.kern: -6.6], 0, marks) } // the language starts at the edge
                }
                continue
            }
            if let h = heading.firstMatch(in: line, range: whole) {
                let level = h.range(at: 1).length
                set([.font: NSFont.systemFont(ofSize: level == 1 ? 23 : level == 2 ? 20 : 17, weight: .bold)], 0, n)
                set(touched(at, at + n) ? dim : hidden, 0, h.range.length)
            } else if let l = list.firstMatch(in: line, range: whole) {
                let m = l.range(at: 2), p = NSMutableParagraphStyle(); p.lineSpacing = 5; p.paragraphSpacing = 3
                // Wrapped lines start under the words, not under the bullet.
                p.headIndent = ((line as NSString).substring(to: NSMaxRange(m)) as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 15.5)]).width
                set(dim, 0, NSMaxRange(m)); defer { set([.paragraphStyle: p], 0, n) }
                let mark = (line as NSString).substring(with: m), box = l.range(at: 3)
                if !(mark.first?.isNumber ?? true), caret?.length ?? 0 > 0 || !touched(at + m.location, at + NSMaxRange(m) - 1) {
                    let tick = box.location == NSNotFound ? "•" : (line as NSString).substring(with: box).lowercased() == "x" ? "x" : "o"
                    set([.listMark: tick, .foregroundColor: NSColor.clear], m.location, NSMaxRange(m) - 1)
                    if tick != "•" { set([.kern: -2.2], m.location, NSMaxRange(m)); p.headIndent -= 13 } // a drawn box is narrower than "- [ ]"
                    if tick == "x" { set([.foregroundColor: NSColor(Ink.quiet), .strikethroughStyle: NSUnderlineStyle.single.rawValue], NSMaxRange(m), n) }
                }
            } else if let q = quote.firstMatch(in: line, range: whole) { set(dim, 0, q.range.length) }
            for x in NoteText.spans(line) {
                let words = NSRange(location: at + x.a, length: x.b - x.a)
                switch x.kind {
                case .bold: trait(store, words, .boldFontMask)
                case .italic: trait(store, words, .italicFontMask)
                case .strike: set([.strikethroughStyle: NSUnderlineStyle.single.rawValue], x.a, x.b)
                case .highlight: set([.backgroundColor: (x.color ?? .yellow).fill], x.a, x.b)
                case .code:
                    let open = touched(at + x.from, at + x.to)
                    set([.font: NSFont.monospacedSystemFont(ofSize: size(store, at + x.a) - 1.5, weight: .regular), .chip: "code"], open ? x.from : x.a, open ? x.to : x.b)
                case .math:
                    let w = NoteMarks.whole(x, line as NSString), big = size(store, at + x.a)
                    if !touched(at + w.from, at + w.to), let d = MathText.draw((line as NSString).substring(with: NSRange(location: x.a, length: x.b - x.a)), size: big * 1.12, color: NSColor(Ink.ink), widest: max(80, widest - 60)) {
                        // The first mark is stretched to the drawing's width; the rest takes no room.
                        let f = NSFont.systemFont(ofSize: big); set(hidden, w.from + 1, w.to)
                        set([.font: f, .foregroundColor: NSColor.clear, .formula: Formula(d), .kern: d.width + 2 - ("$" as NSString).size(withAttributes: [.font: f]).width], w.from, w.from + 1)
                    } else {
                        set([.font: NSFont.monospacedSystemFont(ofSize: big - 1.5, weight: .regular), .chip: "math"], w.from, w.to); set(dim, w.from, x.a); set(dim, x.b, w.to)
                    }
                    continue
                case .wiki, .link, .url, .image: set([.foregroundColor: NSColor(Ink.accent)], x.a, x.b)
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
    private static func size(_ store: NSTextStorage, _ at: Int) -> CGFloat { let s = (store.attribute(.font, at: at, effectiveRange: nil) as? NSFont)?.pointSize ?? 15.5; return s > 1 ? s : 15.5 }
    private static func trait(_ store: NSTextStorage, _ r: NSRange, _ t: NSFontTraitMask) {
        guard r.length > 0 else { return }
        store.enumerateAttribute(.font, in: r) { v, part, _ in if let f = v as? NSFont, f.pointSize > 1 { store.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: t), range: part) } }
    }
}

/// The floating formatting buttons.
struct FormatBar: View {
    var tools: NoteTools
    var tight = false
    @State private var colors = false
    var body: some View {
        HStack(spacing: tight ? 0 : 4) {
            tool(.heading, "textformat.size", "Heading (Option-Command-1)")
            tool(.bold, "bold", "Bold (Command-B)", tools.bold)
            tool(.italic, "italic", "Italic (Command-I)", tools.italic)
            Button("Highlight", systemImage: "highlighter") { colors = true }.buttonStyle(ToolLook(tight: tight, on: tools.highlight != nil)).help("Highlight")
                .popover(isPresented: $colors, arrowEdge: .top) {
                    HStack(spacing: 10) {
                        ForEach(NoteText.Highlight.allCases, id: \.self) { h in
                            Button { colors = false; tools.apply(.highlight(h)) } label: { Circle().fill(Color(nsColor: h.fill.withAlphaComponent(1))).overlay { Circle().strokeBorder(Ink.ink.opacity(tools.highlight == h ? 0.9 : 0.2), lineWidth: tools.highlight == h ? 2 : 1) }.frame(width: 24, height: 24).contentShape(.circle) }
                                .buttonStyle(.plain).accessibilityLabel(h.rawValue.capitalized).help(h.rawValue.capitalized)
                        }
                    }.padding(14)
                }
            tool(.bullet, "list.bullet", "Bulleted list (Shift-Command-8)")
            tool(.number, "list.number", "Numbered list (Shift-Command-7)")
            tool(.task, "checklist", "Checklist (Shift-Command-L)")
            Button("Code", systemImage: "chevron.left.forwardslash.chevron.right") { tools.mark(.code) }.buttonStyle(ToolLook(tight: tight, on: tools.code)).help("Code (Command-E)")
            Button("Formula", systemImage: "function") { tools.mark(.math) }.buttonStyle(ToolLook(tight: tight, on: tools.math)).help("Formula (Shift-Command-E)")
        }
        .padding(.horizontal, tight ? 6 : 10).frame(height: 46).glassEffect(.regular, in: .capsule)
    }
    private func tool(_ t: NoteMarkdown.Tool, _ symbol: String, _ help: String, _ on: Bool = false) -> some View {
        Button(help.components(separatedBy: " (")[0], systemImage: symbol) { tools.apply(t) }.buttonStyle(ToolLook(tight: tight, on: on)).help(help)
    }
    private struct ToolLook: ButtonStyle {
        var tight: Bool, on: Bool
        @State private var hover = false
        func makeBody(configuration c: Configuration) -> some View {
            c.label.labelStyle(.iconOnly).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? Ink.accent : Ink.ink)
                .frame(width: tight ? 29 : 36, height: 34).background(on ? Ink.accent.opacity(hover ? 0.26 : 0.16) : Ink.ink.opacity(c.isPressed ? 0.2 : hover ? 0.12 : 0), in: .capsule).contentShape(.capsule).pointerStyle(.default)
                .pointer { let on = $0 != nil; if hover != on { hover = on } }
        }
    }
}
