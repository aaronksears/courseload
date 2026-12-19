import SwiftUI
import UIKit

// "Explain it simpler" (ExplainSelection.jsx): select words in a lecture's
// summary or transcript and Claude explains them more simply, with an analogy or
// with an example. Answers are saved on the recording and listed on its page.

struct Explanation: Decodable, Identifiable {
    let id: String
    var passage: String
    var style: String
    var source: String?
    var answer_md: String
    var model: String?
    var cost_usd: Double?
}

private struct ExplanationsData: Decodable {
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
    }
    var items: [Explanation]
    var estimate: Estimate?
    var estimate_transcript: Estimate?
    var model: String?
}

private enum ExplainStyle {
    static let all: [(id: String, label: String, blurb: String)] = [
        ("simpler", "Simpler", "Plain words, step by step"),
        ("analogy", "Analogy", "Compare it to everyday life"),
        ("example", "Example", "A small worked example"),
    ]
    static func label(_ id: String) -> String { all.first { $0.id == id }?.label ?? id.capitalized }
}

/// A card on the recording page: start an explanation from the summary or the
/// transcript, and read the saved ones.
struct ExplanationsSection: View {
    var recording: FullRecording
    @State private var data: ExplanationsData?
    @State private var settings: ClaudeSettings?
    @State private var source: String?
    @State private var removing: Explanation?

    private var hasSummary: Bool { !(recording.summary_md ?? "").isEmpty }

    var body: some View {
        Group {
            if settings?.has_key == true || !(data?.items.isEmpty ?? true) {
                content
            } else {
                Color.clear.frame(height: 0).padding(.top, -Space.card)
            }
        }
        .task(id: recording.id) { await load() }
        .sheet(item: Binding(get: { source.map { SourcePick(id: $0) } }, set: { source = $0?.id })) { pick in
            ExplainSheet(recording: recording, source: pick.id, settings: settings,
                         estimate: pick.id == "transcript" ? data?.estimate_transcript : data?.estimate,
                         defaultModel: data?.model) {
                Task { await load() }
            }
            .presentationSizing(.page)
        }
        .confirmationDialog("Delete this explanation?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let e = removing { Task { await remove(e) } } }
        }
    }

    private struct SourcePick: Identifiable { let id: String }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Explain it simpler", symbol: "lightbulb")
            if settings?.has_key == true {
                Text("Select words you don't follow and Claude explains them more simply, with an analogy or with an example. Answers are saved here.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { buttons }
                    VStack(spacing: 10) { buttons }
                }
            }
            if let items = data?.items, !items.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    FieldLabel("Your explanations")
                    ForEach(items) { e in saved(e) }
                }
            }
        }
        .card(padding: Space.card)
    }

    @ViewBuilder private var buttons: some View {
        if hasSummary {
            Button { source = "summary" } label: { Label("From the summary", systemImage: "wand.and.sparkles").fixedSize() }
                .buttonStyle(.ghost(fullWidth: true))
        }
        if recording.hasLines {
            Button { source = "transcript" } label: { Label("From the transcript", systemImage: "text.quote").fixedSize() }
                .buttonStyle(.ghost(fullWidth: true))
        }
    }

    private func saved(_ e: Explanation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Text(e.passage).font(.caption).italic().foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(2)
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Rectangle().fill(Theme.accent.opacity(0.4)).frame(width: 2) }
                Spacer(minLength: 0)
                Text(ExplainStyle.label(e.style) + (e.source == "transcript" ? " · transcript" : ""))
                    .font(.caption2.weight(.semibold)).foregroundStyle(Theme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.accent.opacity(0.1), in: Capsule())
                Button { removing = e } label: {
                    Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(Theme.ink.opacity(0.45))
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel("Delete this explanation")
            }
            MarkdownText(text: e.answer_md)
        }
        .padding(14)
        .background(Theme.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        data = try? await api.get("/recordings/\(recording.id)/explanations", as: ExplanationsData.self)
        if settings == nil { settings = try? await api.get("/claude/settings", as: ClaudeSettings.self) }
    }

    private func remove(_ e: Explanation) async {
        _ = try? await APIClient.shared?.ok("DELETE", "/explanations/\(e.id)")
        await load()
    }
}

/// Select a passage, pick how to explain it, and read the answer.
private struct ExplainSheet: View {
    var recording: FullRecording
    var source: String
    var settings: ClaudeSettings?
    var estimate: ExplanationsData.Estimate?
    var defaultModel: String?
    var onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selection = ""
    @State private var passage: String?
    @State private var style = "simpler"
    @State private var model: String?
    @State private var busy = false
    @State private var answer: Explanation?
    @State private var error: String?

    private var text: NSAttributedString {
        let body = UIFont.preferredFont(forTextStyle: .body)
        let ink = UIColor(Theme.ink)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 3
        para.paragraphSpacing = 10
        if source == "transcript" {
            let s = recording.flatLines.map(\.text).joined(separator: "\n")
            return NSAttributedString(string: s, attributes: [.font: body, .foregroundColor: ink, .paragraphStyle: para])
        }
        // The summary as readable text: headings bold, bullets kept, Markdown marks gone.
        let out = NSMutableAttributedString()
        for raw in (recording.summary_md ?? "").components(separatedBy: "\n") {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            var font = body
            if line.hasPrefix("#") {
                line = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                font = UIFont.preferredFont(forTextStyle: .headline)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "•  " + line.dropFirst(2)
            }
            let plain = (try? AttributedString(markdown: line)).map { String($0.characters) } ?? line
            out.append(NSAttributedString(string: plain + "\n", attributes: [.font: font, .foregroundColor: ink, .paragraphStyle: para]))
        }
        return out
    }

    private var chosen: ClaudeSettings.Model? {
        settings?.models.first { $0.id == (model ?? defaultModel ?? settings?.model) }
    }

    private func cost(_ m: ClaudeSettings.Model?) -> Double? {
        guard let e = estimate else { return nil }
        return ClaudeSettings.cost(m, mode: "standard", tokensIn: e.input_tokens + Int(Double((passage ?? selection).count) / 3.6), tokensOut: e.output_tokens)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let passage { ask(passage) } else { pick }
            }
            .background(Theme.paper)
            .navigationTitle(source == "transcript" ? "Explain from the transcript" : "Explain from the summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(answer == nil ? "Cancel" : "Done") { dismiss() } }
            }
        }
        .presentationBackground(Theme.paper)
        .tint(Theme.accent)
    }

    // Step 1: select the words.
    private var pick: some View {
        VStack(spacing: 0) {
            Text("Select the words you want explained. Touch and hold to start, then drag the handles.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.sheetSide).padding(.vertical, 12)
            SelectableText(text: text, selection: $selection) { passage = $0 }
                .padding(.horizontal, Space.sheetSide - 5)
            VStack(spacing: 8) {
                Button { passage = selection } label: { Label("Explain this", systemImage: "wand.and.sparkles") }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(selection.count < 3)
                if selection.count > 4000 {
                    Text("That's a lot of text. Select a paragraph or two.").font(.caption).foregroundStyle(Theme.danger)
                }
            }
            .padding(.horizontal, Space.sheetSide).padding(.vertical, 12)
            .background(Theme.surface)
            .overlay(alignment: .top) { Divider().overlay(Theme.line) }
        }
    }

    // Step 2: how to explain it, then the answer.
    private func ask(_ passage: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(passage).font(.subheadline).italic().foregroundStyle(Theme.ink.opacity(0.65)).lineLimit(6)
                    .padding(.leading, 12)
                    .overlay(alignment: .leading) { Rectangle().fill(Theme.accent.opacity(0.4)).frame(width: 2) }
                if let a = answer {
                    MarkdownText(text: a.answer_md, font: .body)
                    Text("\(ClaudeSettings.money(a.cost_usd ?? 0)) · saved on this lecture's page")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
                    Button { answer = nil } label: { Label("Try another way", systemImage: "arrow.triangle.2.circlepath") }
                        .buttonStyle(.ghost(fullWidth: true))
                } else {
                    PillSegmented(selection: $style, options: ExplainStyle.all.map { ($0.id, $0.label) })
                    Text(ExplainStyle.all.first { $0.id == style }?.blurb ?? "")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                    if let s = settings {
                        Menu {
                            ForEach(s.models) { m in
                                Button { model = m.id } label: {
                                    if m.id == chosen?.id { Label("\(m.name) · about \(ClaudeSettings.money(cost(m)))", systemImage: "checkmark") }
                                    else { Text("\(m.name) · about \(ClaudeSettings.money(cost(m)))") }
                                }
                            }
                        } label: {
                            HStack {
                                Text("\(chosen?.name ?? "Model") · about \(ClaudeSettings.money(cost(chosen)))")
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down").font(.caption)
                            }
                            .font(.subheadline).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14).frame(minHeight: 46)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                        }
                        .accessibilityLabel("Model, \(chosen?.name ?? "")")
                    }
                    Button { Task { await explain(passage) } } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Theme.accentInk) } else { Image(systemName: "lightbulb") }
                            Text("Explain")
                        }
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(busy)
                    Text("Sends \(source == "transcript" ? "the transcript around it" : "this summary") and your selection to \(chosen?.name ?? "Claude") (standard, so it answers in seconds).")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.45)).fixedSize(horizontal: false, vertical: true)
                    Button { self.passage = nil } label: { Text("Choose other words") }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
            }
            .padding(.horizontal, Space.sheetSide).padding(.top, 16).padding(.bottom, Space.sheetBottom)
        }
    }

    private func explain(_ passage: String) async {
        busy = true
        error = nil
        defer { busy = false }
        var body: [String: Any] = ["passage": passage, "style": style, "source": source]
        if let m = chosen?.id { body["model"] = m }
        do {
            answer = try await APIClient.shared?.ok("POST", "/recordings/\(recording.id)/explain", json: body).decode(Explanation.self)
            onSaved()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't get an explanation."
        }
    }
}

/// Read-only text you can select, with "Explain" in the edit menu.
private struct SelectableText: UIViewRepresentable {
    var text: NSAttributedString
    @Binding var selection: String
    var onExplain: (String) -> Void

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isSelectable = true
        v.backgroundColor = .clear
        v.adjustsFontForContentSizeCategory = true
        v.textContainerInset = UIEdgeInsets(top: 4, left: 0, bottom: 16, right: 0)
        v.delegate = context.coordinator
        v.attributedText = text
        v.tintColor = UIColor(Theme.accent)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.parent = self
        if v.attributedText.string != text.string { v.attributedText = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: SelectableText
        init(_ p: SelectableText) { parent = p }

        /// The selection, widened to whole words, with its spacing tidied.
        private func selected(_ tv: UITextView) -> String {
            let ns = tv.text as NSString
            var start = tv.selectedRange.location, end = start + tv.selectedRange.length
            guard tv.selectedRange.length > 0, end <= ns.length else { return "" }
            let word = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'’-"))
            func isWord(_ i: Int) -> Bool {
                guard i >= 0, i < ns.length, let u = UnicodeScalar(ns.character(at: i)) else { return false }
                return word.contains(u)
            }
            while isWord(start - 1) && isWord(start) { start -= 1 }
            while isWord(end) && isWord(end - 1) { end += 1 }
            return ns.substring(with: NSRange(location: start, length: end - start))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }

        func textViewDidChangeSelection(_ tv: UITextView) {
            parent.selection = selected(tv)
        }

        func textView(_ tv: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let text = selected(tv)
            guard text.count >= 3 else { return UIMenu(children: suggestedActions) }
            let explain = UIAction(title: "Explain", image: UIImage(systemName: "wand.and.sparkles")) { [weak self] _ in
                self?.parent.onExplain(text)
            }
            return UIMenu(children: [explain] + suggestedActions)
        }
    }
}
