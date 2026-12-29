import SwiftUI

/// Lets the buttons and menus reach the text.
@MainActor @Observable
final class NoteTools {
    @ObservationIgnored fileprivate weak var view: NoteTextView?
    fileprivate(set) var bold = false
    fileprivate(set) var italic = false
    fileprivate(set) var highlight: NoteText.Highlight?

    func apply(_ t: NoteMarkdown.Tool) {
        guard let v = view else { return }
        let r = NoteMarkdown.format(v.string, v.selectedRange(), t)
        v.replaceAll(with: r.text, selection: r.selection)
        v.window?.makeFirstResponder(v)
    }
    /// Puts the selected words between dollar signs, or the cursor between a new pair.
    func formula() {
        guard let v = view else { return }
        let sel = v.selectedRange(), all = v.string as NSString, words = all.substring(with: sel)
        let on = sel.length > 2 && words.hasPrefix("$") && words.hasSuffix("$"), new = on ? String(words.dropFirst().dropLast()) : "$\(words)$"
        v.replaceAll(with: all.replacingCharacters(in: sel, with: new), selection: sel.length == 0 ? NSRange(location: sel.location + 1, length: 0) : NSRange(location: sel.location, length: (new as NSString).length))
        v.window?.makeFirstResponder(v)
    }
    func focus() { if let v = view { v.window?.makeFirstResponder(v) } }
    fileprivate func look(_ v: NSTextView) {
        let all = v.string as NSString, sel = v.selectedRange(), lines = all.lineRange(for: sel)
        let now = NoteText.active(all.substring(with: lines), NSRange(location: sel.location - lines.location, length: sel.length))
        DispatchQueue.main.async { if now != (self.bold, self.italic, self.highlight) { (self.bold, self.italic, self.highlight) = now } }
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
            restyle(v)
        }
        func textView(_ view: NSTextView, shouldChangeTextIn range: NSRange, replacementString s: String?) -> Bool {
            guard let v = view as? NoteTextView, !v.replacing, !v.hasMarkedText(), !undo.isUndoing, !undo.isRedoing, let s else { return true }
            if s.isEmpty, range.length > 0, v.selectedRange().length == 0, NSMaxRange(range) == v.selectedRange().location, let r = NoteText.deleteNearTags(v.string, v.selectedRange().location) {
                v.replaceAll(with: (v.string as NSString).replacingCharacters(in: r, with: ""), selection: NSRange(location: r.location, length: 0)); return false
            }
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

extension NSAttributedString.Key { static let listMark = NSAttributedString.Key("CourseLoadListMark") }

/// Draws bullets and checkboxes where the Markdown marks are hidden.
private final class NoteLayout: NSLayoutManager {
    override func drawGlyphs(forGlyphRange range: NSRange, at origin: NSPoint) {
        super.drawGlyphs(forGlyphRange: range, at: origin)
        guard let store = textStorage, let box = textContainers.first else { return }
        store.enumerateAttribute(.listMark, in: characterRange(forGlyphRange: range, actualGlyphRange: nil)) { v, r, _ in
            guard let mark = v as? String else { return }
            let f = boundingRect(forGlyphRange: glyphRange(forCharacterRange: r, actualCharacterRange: nil), in: box).offsetBy(dx: origin.x, dy: origin.y)
            if mark == "•" {
                NSColor(Ink.accent).setFill(); NSBezierPath(ovalIn: NSRect(x: f.minX + 1, y: f.minY + 7.5, width: 5, height: 5)).fill()
            } else {
                let c = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: mark == "x" ? [NSColor(Ink.onAccent), NSColor(Ink.accent)] : [NSColor(Ink.quiet)]))
                if let i = NSImage(systemSymbolName: mark == "x" ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?.withSymbolConfiguration(c) { i.draw(in: NSRect(x: f.minX, y: f.minY + 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil) }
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
        let lines = all.lineRange(for: range), code = all.range(of: "```").location != NSNotFound || all.range(of: "~~~").location != NSNotFound
        let fenced = code ? NoteText.fenced(all.components(separatedBy: "\n")) : []
        var number = code ? all.substring(to: lines.location).filter { $0 == "\n" }.count : 0, at = lines.location
        func touched(_ a: Int, _ b: Int) -> Bool { caret.map { $0.location <= b && NSMaxRange($0) >= a } ?? false }
        store.beginEditing(); store.setAttributes(base, range: lines)
        while at < NSMaxRange(lines) {
            let full = all.lineRange(for: NSRange(location: at, length: 0)), line = all.substring(with: full).trimmingCharacters(in: .newlines), n = (line as NSString).length, whole = NSRange(location: 0, length: n)
            defer { at = NSMaxRange(full); number += 1 }
            func set(_ a: [NSAttributedString.Key: Any], _ from: Int, _ to: Int) { if to > from { store.addAttributes(a, range: NSRange(location: at + from, length: to - from)) } }
            if fenced.contains(number) { set([.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .backgroundColor: NSColor(Ink.ink).withAlphaComponent(0.06)], 0, n); continue }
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
                case .code, .math: set([.backgroundColor: NSColor(Ink.ink).withAlphaComponent(0.07)], x.a, x.b)
                case .wiki, .link, .url, .image: set([.foregroundColor: NSColor(Ink.accent)], x.a, x.b)
                case .embed, .comment: set(dim, x.from, x.to); continue
                case .esc: break
                }
                let mark = x.tag || !touched(at + x.from, at + x.to) ? hidden : dim
                set(mark, x.from, x.a); set(mark, x.b, x.to)
            }
        }
        store.endEditing()
    }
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
            tool(.heading, "textformat.size", "Heading (Option-Command-1)", "1", [.command, .option])
            tool(.bold, "bold", "Bold (Command-B)", "b", .command, tools.bold)
            tool(.italic, "italic", "Italic (Command-I)", "i", .command, tools.italic)
            Button("Highlight", systemImage: "highlighter") { colors = true }.modifier(ToolLook(tight: tight, on: tools.highlight != nil)).help("Highlight")
                .popover(isPresented: $colors, arrowEdge: .top) {
                    HStack(spacing: 10) {
                        ForEach(NoteText.Highlight.allCases, id: \.self) { h in
                            Button { colors = false; tools.apply(.highlight(h)) } label: { Circle().fill(Color(nsColor: h.fill.withAlphaComponent(1))).overlay { Circle().strokeBorder(Ink.ink.opacity(tools.highlight == h ? 0.9 : 0.2), lineWidth: tools.highlight == h ? 2 : 1) }.frame(width: 24, height: 24) }
                                .buttonStyle(.plain).accessibilityLabel(h.rawValue.capitalized).help(h.rawValue.capitalized)
                        }
                    }.padding(14)
                }
            tool(.bullet, "list.bullet", "Bulleted list (Shift-Command-8)", "8", [.command, .shift])
            tool(.number, "list.number", "Numbered list (Shift-Command-7)", "7", [.command, .shift])
            tool(.task, "checklist", "Checklist (Shift-Command-L)", "l", [.command, .shift])
            Button("Formula", systemImage: "function") { tools.formula() }.modifier(ToolLook(tight: tight, on: false)).help("Formula (Shift-Command-E)").keyboardShortcut("e", modifiers: [.command, .shift])
        }
        .padding(.horizontal, tight ? 6 : 10).frame(height: 46).glassEffect(.regular, in: .capsule)
    }
    private func tool(_ t: NoteMarkdown.Tool, _ symbol: String, _ help: String, _ key: KeyEquivalent, _ mods: EventModifiers, _ on: Bool = false) -> some View {
        Button(help.components(separatedBy: " (")[0], systemImage: symbol) { tools.apply(t) }.modifier(ToolLook(tight: tight, on: on)).help(help).keyboardShortcut(key, modifiers: mods)
    }
    private struct ToolLook: ViewModifier {
        var tight: Bool, on: Bool
        func body(content: Content) -> some View {
            content.labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? Ink.accent : Ink.ink)
                .frame(width: tight ? 29 : 36, height: 34).background(on ? Ink.accent.opacity(0.16) : .clear, in: .capsule).contentShape(.capsule)
        }
    }
}
