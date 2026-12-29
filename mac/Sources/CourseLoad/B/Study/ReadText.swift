import SwiftUI

/// Markdown to read: summaries and topic notes. "[12:34]" plays from there.
struct ReadText: View {
    var text: String
    var seek: ((Double) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { ForEach(Array(NoteText.blocks(seek == nil ? text : seekLinks(text)).enumerated()), id: \.offset) { BlockView(block: $0.element) } }
            .font(.system(size: 15)).lineSpacing(5).foregroundStyle(Ink.ink).tint(Ink.accent).textSelection(.enabled)
            .environment(\.openURL, OpenURLAction { u in
                if u.host == "seek.courseload.invalid", let t = Double(u.lastPathComponent) { seek?(t); return .handled }
                return ["http", "https", "mailto"].contains(u.scheme ?? "") ? .systemAction : .discarded
            })
    }

    static func styled(_ s: String) -> AttributedString {
        var out = AttributedString()
        for (i, line) in s.components(separatedBy: "\n").enumerated() {
            if i > 0 { out += AttributedString("\n") }
            for (t, inside) in NoteText.runs(line) {
                var a = AttributedString(t), look: InlinePresentationIntent = []
                for x in inside {
                    switch x.kind {
                    case .bold: look.insert(.stronglyEmphasized)
                    case .italic: look.insert(.emphasized)
                    case .strike: a.strikethroughStyle = .single
                    case .highlight: a.backgroundColor = Color(nsColor: (x.color ?? .yellow).fill)
                    case .code, .math: look.insert(.code)
                    case .wiki: a.foregroundColor = Ink.accent
                    case .link, .url, .image: if let h = x.href, let u = URL(string: h) { a.link = u; a.foregroundColor = Ink.accent }
                    case .embed, .esc, .comment: break
                    }
                }
                if !look.isEmpty { a.inlinePresentationIntent = look }
                out += a
            }
        }
        return out
    }
}

private struct BlockView: View {
    var block: NoteText.Block
    var body: some View {
        switch block {
        case .heading(let n, let t): Text(ReadText.styled(t)).font(.system(size: n == 1 ? 21 : n == 2 ? 18 : 16, weight: .bold)).padding(.top, 6).accessibilityAddTraits(.isHeader)
        case .para(let t): Text(ReadText.styled(t)).fixedSize(horizontal: false, vertical: true)
        case .list(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        if let done = it.checked { Image(systemName: done ? "checkmark.square.fill" : "square").foregroundStyle(Ink.quiet) } else { Text(it.number.map { "\($0)." } ?? "•").foregroundStyle(Ink.accent).monospacedDigit() }
                        Text(ReadText.styled(it.text)).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(it.depth) * 20)
                }
            }
        case .code(let t): Text(t).font(.system(size: 13, design: .monospaced)).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Ink.ink.opacity(0.06), in: .rect(cornerRadius: 9))
        case .rule: Divider()
        case .quote(let title, let inner):
            HStack(alignment: .top, spacing: 12) {
                Capsule().fill(Ink.accent.opacity(0.5)).frame(width: 3)
                VStack(alignment: .leading, spacing: 8) { if let title { Text(title).fontWeight(.semibold) }; ForEach(Array(inner.enumerated()), id: \.offset) { BlockView(block: $0.element) } }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .table(let head, let rows):
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 8) {
                GridRow { ForEach(Array(head.enumerated()), id: \.offset) { Text(ReadText.styled($0.element)).fontWeight(.semibold) } }
                Divider()
                ForEach(Array(rows.enumerated()), id: \.offset) { _, r in GridRow { ForEach(Array(r.enumerated()), id: \.offset) { Text(ReadText.styled($0.element)) } } }
            }
        }
    }
}

extension NoteText.Highlight {
    /// The saved color, a little calmer on dark paper.
    var fill: NSColor {
        let v = UInt32(hex.dropFirst().prefix(6), radix: 16) ?? 0xFFF3A3
        return NSColor(name: nil) { look in
            let dark = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: dark ? 0.3 : 0.65)
        }
    }
}
