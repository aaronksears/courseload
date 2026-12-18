import SwiftUI

/// The small Markdown the web stores in descriptions (frontend/src/lib/markdown.jsx):
/// # and ## headings, **bold**, *italic*, ~~strike~~, `code`, [text](url), bare
/// links, - or * bullets, 1. numbered lists and paragraphs. Only http(s) and
/// mailto links become links.
struct MarkdownText: View {
    var text: String
    var font: Font = .subheadline

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownBlock.parse(text).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .tint(Theme.accent)
    }

    @ViewBuilder private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let s):
            Text(MarkdownBlock.inline(s))
                .displayFont(level == 1 ? 20 : 17, relativeTo: level == 1 ? .title3 : .headline)
                .foregroundStyle(Theme.ink)
                .padding(.top, 2)
        case .paragraph(let s):
            Text(MarkdownBlock.inline(s)).font(font).foregroundStyle(Theme.ink.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(ordered ? "\(i + 1)." : "•").font(font).foregroundStyle(Theme.muted).monospacedDigit()
                        Text(MarkdownBlock.inline(item)).font(font).foregroundStyle(Theme.ink.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

enum MarkdownBlock {
    case heading(Int, String)
    case paragraph(String)
    case list(ordered: Bool, items: [String])

    static func parse(_ text: String) -> [MarkdownBlock] {
        var out: [MarkdownBlock] = []
        var para: [String] = []
        var list: (ordered: Bool, items: [String])?

        func flush() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: "\n"))); para = [] }
            if let l = list { out.append(.list(ordered: l.ordered, items: l.items)); list = nil }
        }

        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(raw)
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { flush(); continue }
            if let m = t.firstMatch(of: /^(#{1,3})\s+(.*)$/) {
                flush(); out.append(.heading(m.1.count, String(m.2))); continue
            }
            if let m = t.firstMatch(of: /^[-*]\s+(.*)$/) {
                if !para.isEmpty || list?.ordered == true { flush() }
                list = (false, (list?.items ?? []) + [String(m.1)]); continue
            }
            if let m = t.firstMatch(of: /^\d+[.)]\s+(.*)$/) {
                if !para.isEmpty || list?.ordered == false { flush() }
                list = (true, (list?.items ?? []) + [String(m.1)]); continue
            }
            if list != nil { flush() }
            para.append(t)
        }
        flush()
        return out
    }

    private static let looseBold = try! NSRegularExpression(pattern: #"()(\*\*)(\s*)([^*\n]*?[^*\s])(\s*)\*\*"#)
    private static let looseStrike = try! NSRegularExpression(pattern: #"()(~~)(\s*)([^~\n]*?[^~\s])(\s*)~~"#)
    private static let bareLink = try! NSRegularExpression(pattern: #"(?<![(\[])(https?://[^\s<)\]]+[^\s<).,;:!?\]])"#)

    /// Inline formatting through Foundation's Markdown, after turning bare links
    /// into [url](url) and dropping links that aren't http(s) or mailto.
    static func inline(_ s: String) -> AttributedString {
        // Bare links (not already inside a [..](..)) become [url](url).
        var text = bareLink.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "[$1]($1)")
        // The web bolds "**words **" too; Foundation wants the marks against the words.
        for re in [looseBold, looseStrike] {
            text = re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$3$2$4$2$5")
        }
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace,
                                                          failurePolicy: .returnPartiallyParsedIfPossible)
        guard var a = try? AttributedString(markdown: text, options: opts) else { return AttributedString(s) }
        for run in a.runs {
            if let url = run.link {
                let scheme = url.scheme?.lowercased() ?? ""
                if ["http", "https", "mailto"].contains(scheme) {
                    a[run.range].foregroundColor = Theme.accent
                    a[run.range].underlineStyle = .single
                } else {
                    a[run.range].link = nil
                }
            }
            if run.inlinePresentationIntent?.contains(.code) == true {
                a[run.range].font = .system(.subheadline, design: .monospaced)
                a[run.range].backgroundColor = Theme.wash
            }
        }
        return a
    }
}

/// A course-site address made safe to open (lib/links.js siteHref):
/// "canvas.school.edu/x" becomes "https://canvas.school.edu/x"; other schemes are refused.
func siteHref(_ raw: String?) -> URL? {
    let v = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !v.isEmpty else { return nil }
    let withScheme = v.firstMatch(of: /^[a-zA-Z][a-zA-Z0-9+.-]*:/) != nil ? v : "https://\(v)"
    guard let url = URL(string: withScheme), let s = url.scheme?.lowercased(), s == "http" || s == "https", url.host != nil else { return nil }
    return url
}
