import SwiftUI
import UIKit

extension NoteText.Highlight {
    private var rgb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .yellow: return (255, 235, 130)
        case .green: return (170, 240, 170)
        case .blue: return (165, 205, 255)
        case .pink: return (255, 175, 225)
        case .orange: return (255, 190, 120)
        case .purple: return (210, 180, 255)
        }
    }
    /// The color of its button.
    var swatch: Color { Color(uiColor: UIColor(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: 1)) }
    /// The color behind highlighted words; fainter in dark mode, where the words are light.
    var fill: UIColor {
        UIColor { UIColor(red: rgb.0 / 255, green: rgb.1 / 255, blue: rgb.2 / 255, alpha: $0.userInterfaceStyle == .dark ? 0.32 : 0.8) }
    }
}

/// A note laid out for reading (the website's components/NoteView.jsx). `onTask` ticks the checklist
/// item on a line of the note. `limit` shows about that many characters, for a preview.
struct NoteReader: View {
    var text: String
    var limit: Int?
    var onTask: ((Int) -> Void)?

    var body: some View {
        let (blocks, cut) = shown
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                NoteBlockView(block: b, first: i == 0, onTask: onTask)
            }
            if cut { Text("…").foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(Theme.accent)
    }

    private var shown: ([NoteText.Block], Bool) {
        let all = NoteText.blocks(text)
        guard let limit else { return (all, false) }
        var left = limit, out: [NoteText.Block] = []
        for b in all {
            if left <= 0 { return (out, true) }
            switch b {
            case .para(let s): left -= s.count
            case .list(let items):
                var fit: [NoteText.Item] = []
                for it in items where left > 0 { fit.append(it); left -= it.text.count + 20 }
                out.append(.list(fit))
                if fit.count < items.count { return (out, true) }
                continue
            default: left -= 80
            }
            out.append(b)
        }
        return (out, false)
    }
}

private struct NoteBlockView: View {
    var block: NoteText.Block
    var first = false
    var onTask: ((Int) -> Void)?

    var body: some View {
        switch block {
        case .heading(let level, let s):
            Self.drawn(s, scale: level == 1 ? 1.4 : level == 2 ? 1.18 : 1)
                .displayFont(level == 1 ? 24 : level == 2 ? 20 : 17, relativeTo: level == 1 ? .title2 : level == 2 ? .title3 : .headline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, first ? 0 : 10)
                .accessibilityAddTraits(.isHeader)
        case .para(let s): words(s)
        case .rule: Divider().overlay(Theme.line).padding(.vertical, 8)
        case .code(let s):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(s).font(.system(.footnote, design: .monospaced)).foregroundStyle(Theme.ink.opacity(0.85)).padding(12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.wash, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .list(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(items, id: \.line) { item($0) }
            }
        case .quote(let title, let inner):
            VStack(alignment: .leading, spacing: 8) {
                if let title {
                    Label { Text(Self.styled(title)) } icon: { Image(systemName: "info.circle") }
                        .labelStyle(TightLabel()).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                ForEach(Array(inner.enumerated()), id: \.offset) { NoteBlockView(block: $0.element, first: $0.offset == 0, onTask: onTask) }
            }
            .padding(.vertical, 12).padding(.leading, 16).padding(.trailing, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accent.opacity(0.07))
            .overlay(alignment: .leading) { Rectangle().fill(Theme.accent.opacity(0.5)).frame(width: 3) }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .table(let head, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 8) {
                    GridRow { ForEach(Array(head.enumerated()), id: \.offset) { Text(Self.styled($0.element)).fontWeight(.semibold).foregroundStyle(Theme.ink) } }
                    Divider().overlay(Theme.line)
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        GridRow { ForEach(Array(r.enumerated()), id: \.offset) { Text(Self.styled($0.element)).foregroundStyle(Theme.ink.opacity(0.85)) } }
                        Divider().overlay(Theme.line.opacity(0.6))
                    }
                }
                .font(.subheadline)
            }
        }
    }

    private func words(_ s: String) -> some View {
        Self.drawn(s).font(.body).lineSpacing(4).foregroundStyle(Theme.ink.opacity(0.87))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func item(_ it: NoteText.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if let done = it.checked {
                Button { onTask?(it.line) } label: {
                    Image(systemName: done ? "checkmark.square.fill" : "square").font(.system(size: 19))
                        .foregroundStyle(done ? Theme.accent : Theme.ink.opacity(0.4))
                        .padding(8).contentShape(Rectangle()).padding(-8)
                }
                .buttonStyle(.plain)
                .disabled(onTask == nil)
                .accessibilityLabel(it.text).accessibilityValue(done ? "Done" : "Not done")
            } else {
                Text(it.number.map { "\($0)." } ?? (it.depth % 2 == 0 ? "•" : "◦"))
                    .font(.body).monospacedDigit().foregroundStyle(Theme.muted)
            }
            words(it.text).strikethrough(it.checked == true, color: Theme.ink.opacity(0.3)).opacity(it.checked == true ? 0.55 : 1)
        }
        .padding(.leading, CGFloat(it.depth) * 22)
    }

    /// The same words, with formulas drawn the way you'd write them. Classic shows them as typed.
    static func drawn(_ s: String, scale: CGFloat = 1) -> Text {
        guard PaletteStore.isGlass, s.contains("$") else { return Text(styled(s)) }
        let size = UIFont.preferredFont(forTextStyle: .body).pointSize * 1.1 * scale
        var out = Text(verbatim: "")
        for (i, line) in s.components(separatedBy: "\n").enumerated() {
            if i > 0 { out = Text("\(out)\n") }
            let l = line as NSString; var at = 0
            for x in NoteText.spans(line) where x.kind == .math {
                let w = NoteMarks.whole(x, l); guard w.from >= at else { continue }
                let source = l.substring(with: NSRange(location: x.a, length: x.b - x.a))
                guard let d = MathText.draw(source, size: size, color: .black, widest: 300) else { continue }
                out = Text("\(out)\(Text(styled(l.substring(with: NSRange(location: at, length: w.from - at)))))\(Text(Image(uiImage: d.image)).baselineOffset(-d.down).accessibilityLabel(source))")
                at = w.to
            }
            out = Text("\(out)\(Text(styled(l.substring(from: at))))")
        }
        return out
    }

    /// Words with their bold, italic, highlights and links.
    static func styled(_ s: String) -> AttributedString {
        var out = AttributedString()
        for (i, line) in s.components(separatedBy: "\n").enumerated() {
            if i > 0 { out += AttributedString("\n") }
            for (text, inside) in NoteText.runs(line) {
                var a = AttributedString(text), intent: InlinePresentationIntent = []
                for x in inside {
                    switch x.kind {
                    case .bold: intent.insert(.stronglyEmphasized)
                    case .italic: intent.insert(.emphasized)
                    case .strike: a.strikethroughStyle = .single
                    case .highlight: a.backgroundColor = Color(uiColor: (x.color ?? .yellow).fill)
                    case .code, .math: intent.insert(.code); a.backgroundColor = Theme.wash
                    case .wiki: a.foregroundColor = Theme.accent
                    case .embed: a.foregroundColor = Theme.muted
                    case .link, .url, .image:
                        if let h = x.href, let u = URL(string: h) { a.link = u; a.foregroundColor = Theme.accent; a.underlineStyle = .single }
                    case .esc, .comment: break
                    }
                }
                if !intent.isEmpty { a.inlinePresentationIntent = intent }
                out += a
            }
        }
        return out
    }
}

// MARK: the look of the text being typed

/// Shows bold as bold, a highlight in its color and so on, in the text view (the website's NoteText.jsx).
/// The Markdown marks around them are hidden until the cursor is there; a colored highlight's tags stay hidden.
@MainActor
enum NoteLook {
    private static let list = try! NSRegularExpression(pattern: #"^\s*(?:>\s?)*(?:[-*+] \[[ xX]\] |[-*+] |\d+[.)] )"#)
    private static let heading = try! NSRegularExpression(pattern: #"^(#{1,6}) "#)
    private static let quote = try! NSRegularExpression(pattern: #"^\s*>[\s>]*(?:\[![\w-]+\][-+]?)?"#)

    static var base: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        return [.font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: Theme.uiColor(\.ink), .paragraphStyle: p]
    }
    private static let hidden: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 0.01), .foregroundColor: UIColor.clear]
    private static var dim: [NSAttributedString.Key: Any] { [.foregroundColor: Theme.uiColor(\.ink).withAlphaComponent(0.35)] }

    /// Restyles the lines that touch `range`. `caret` nil = nothing is being typed.
    static func apply(_ store: NSTextStorage, _ range: NSRange, caret: NSRange?) {
        let all = store.string as NSString
        guard all.length > 0 else { return }
        let lines = all.lineRange(for: range)
        let fences = all.range(of: "```").location != NSNotFound || all.range(of: "~~~").location != NSNotFound
        let fenced = fences ? NoteText.fenced(all.components(separatedBy: "\n")) : []
        var number = fences ? all.substring(to: lines.location).filter { $0 == "\n" }.count : 0
        func touched(_ a: Int, _ b: Int) -> Bool { caret.map { $0.location <= b && NSMaxRange($0) >= a } ?? false }
        store.beginEditing()
        store.setAttributes(base, range: lines)
        var at = lines.location
        while at < NSMaxRange(lines) {
            let full = all.lineRange(for: NSRange(location: at, length: 0))
            defer { at = NSMaxRange(full); number += 1 }
            let line = all.substring(with: full).trimmingCharacters(in: .newlines), length = (line as NSString).length
            let whole = NSRange(location: 0, length: length)
            func set(_ a: [NSAttributedString.Key: Any], _ from: Int, _ to: Int) {
                if to > from { store.addAttributes(a, range: NSRange(location: at + from, length: to - from)) }
            }
            if fenced.contains(number) {
                set([.font: UIFont.monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .regular),
                     .backgroundColor: Theme.uiColor(\.wash)], 0, length)
                continue
            }
            if let h = heading.firstMatch(in: line, range: whole) {
                let level = h.range(at: 1).length
                let size: CGFloat = level == 1 ? 24 : level == 2 ? 20 : 17
                let font = DisplayFont.current == .fraunces ? UIFont(name: "Fraunces-SemiBold", size: size) : nil
                set([.font: UIFontMetrics(forTextStyle: .title3).scaledFont(for: font ?? .systemFont(ofSize: size, weight: .bold))], 0, length)
                set(touched(at, at + length) ? dim : hidden, 0, h.range.length)
            } else if let l = list.firstMatch(in: line, range: whole) { set(dim, 0, l.range.length) }
            else if let q = quote.firstMatch(in: line, range: whole) { set(dim, 0, q.range.length) }
            for x in NoteText.spans(line) {
                let words = NSRange(location: at + x.a, length: x.b - x.a)
                switch x.kind {
                case .bold: trait(store, words, .traitBold)
                case .italic: trait(store, words, .traitItalic)
                case .strike: set([.strikethroughStyle: NSUnderlineStyle.single.rawValue], x.a, x.b)
                case .highlight: set([.backgroundColor: (x.color ?? .yellow).fill], x.a, x.b)
                case .code, .math: set([.backgroundColor: Theme.uiColor(\.wash)], x.a, x.b)
                case .wiki, .link, .url, .image: set([.foregroundColor: Theme.uiColor(\.accent)], x.a, x.b)
                case .embed, .comment: set(dim, x.from, x.to); continue
                case .esc: break
                }
                let mark = x.tag || !touched(at + x.from, at + x.to) ? hidden : dim
                set(mark, x.from, x.a)
                set(mark, x.b, x.to)
            }
        }
        store.endEditing()
    }

    private static func trait(_ store: NSTextStorage, _ r: NSRange, _ t: UIFontDescriptor.SymbolicTraits) {
        guard r.length > 0 else { return }
        store.enumerateAttribute(.font, in: r) { v, part, _ in
            guard let f = v as? UIFont, f.pointSize > 1, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(t)) else { return }
            store.addAttribute(.font, value: UIFont(descriptor: d, size: f.pointSize), range: part)
        }
    }
}
