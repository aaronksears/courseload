import SwiftUI

// The Claude parts of a recording page: the summary (SummaryCard.jsx) and the
// lecture's topics (LectureTopics.jsx). Nothing goes to Claude until you press
// a button, and each button shows what it should cost.

struct ClaudeSettings: Decodable {
    struct Model: Decodable, Identifiable {
        let id: String
        var name: String
        var blurb: String?
        var input: Double
        var output: Double
        var long_input: Double?
        var long_output: Double?
    }
    struct Mode: Decodable, Identifiable {
        let id: String
        var name: String
        var blurb: String?
    }
    var has_key: Bool
    var default_instructions: String?
    var model: String
    var mode: String
    var auto_topics: Bool?
    var models: [Model]
    var modes: [Mode]
    var guide_estimate: GuideEstimate?  // servers from Dec 2026 on

    struct GuideEstimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
        var chars_per_token: Double
    }

    /// Dollars for this many tokens (summaryCost in lib/usage.js). Batch is half price.
    /// The tokens are totals; count is how many requests they are split over.
    static func cost(_ m: Model?, mode: String, tokensIn: Int, tokensOut: Int, count: Int = 1) -> Double? {
        guard let m else { return nil }
        let long = tokensIn / max(1, count) > 100_000 && m.long_input != nil
        let rin = long ? m.long_input! : m.input
        let rout = long ? (m.long_output ?? m.output) : m.output
        return (Double(tokensIn) / 1e6 * rin + Double(tokensOut) / 1e6 * rout) * (mode == "standard" ? 1 : 0.5)
    }

    /// "$1.20", "35¢", "0.42¢" (formatEstimate).
    static func money(_ usd: Double?) -> String {
        guard let v = usd else { return "" }
        if v == 0 { return "$0" }
        if v < 0.01 { return String(format: "%.2f¢", v * 100).replacingOccurrences(of: "0¢", with: "¢") }
        if v < 1 { return "\(Int((v * 100).rounded()))¢" }
        return String(format: "$%.2f", v)
    }
}

private struct SummaryEstimate: Decodable {
    struct Topics: Decodable {
        var input_tokens: Int
        var output_tokens: Int
        var status: String
        var auto: Bool?
    }
    struct Source: Decodable {
        var from: String?
        var class_name: String?
    }
    var input_tokens: Int
    var output_tokens: Int
    var words: Int?
    var model: String
    var mode: String
    var topics: Topics?
    var instructions: String?
    var instructions_source: Source?
}

private struct SummaryJob: Decodable {
    var status: String?
    var mode: String?
    var error: String?
}

/// Turns "[12:34]" and "[1:02:03]" into links the summary can play from.
private func seekLinks(_ md: String) -> String {
    md.replacing(/\[(\d{1,2}(?::\d{2}){1,2})\](?!\()/) { m in
        let parts = m.1.split(separator: ":").compactMap { Int($0) }
        let sec = parts.reduce(0) { $0 * 60 + $1 }
        return "[\(m.1)](https://seek.courseload.invalid/\(sec))"
    }
}

struct SummarySection: View {
    var recording: FullRecording
    var onChange: (FullRecording) -> Void
    var onSeek: (Double) -> Void
    @EnvironmentObject var router: Router

    @State private var settings: ClaudeSettings?
    @State private var estimate: SummaryEstimate?
    @State private var lastJob: SummaryJob?
    @State private var model: String?
    @State private var mode: String?
    @State private var withTopics = false
    @State private var busy = false
    @State private var error: String?
    @State private var editingInstructions = false
    @State private var editingText = false

    private var status: String { recording.summary_status ?? "none" }
    private var noKey: Bool { settings.map { !$0.has_key } ?? false }
    private var chosen: ClaudeSettings.Model? { settings?.models.first { $0.id == model } }
    private var costLine: String {
        guard let e = estimate, let m = chosen, let mode else { return "" }
        let modeName = settings?.modes.first { $0.id == mode }?.name.lowercased() ?? ""
        return "\(m.name), \(modeName) · about \(ClaudeSettings.money(ClaudeSettings.cost(m, mode: mode, tokensIn: e.input_tokens, tokensOut: e.output_tokens)))"
    }
    private var topicsFree: Bool { estimate?.topics.map { $0.status != "queued" } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardTitle(text: "Summary", symbol: "sparkles")
                Spacer()
                if status == "done" {
                    Menu {
                        Button { editingText = true } label: { Label("Edit the text", systemImage: "pencil") }
                        Button { editingInstructions = true } label: { Label("Re-summarize…", systemImage: "arrow.clockwise") }
                            .disabled(noKey || busy)
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.65))
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Summary options")
                }
            }

            if status == "queued" {
                HStack(alignment: .top, spacing: 8) {
                    ProgressView()
                    Text(lastJob?.mode == "standard"
                         ? "Claude is writing the summary. It should be ready in about a minute; you can leave this page."
                         : "Claude is writing the summary. Batch summaries usually take a few minutes; you can leave this page.")
                }
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
            }

            if let md = recording.summary_md, !md.isEmpty, status != "queued" {
                MarkdownText(text: seekLinks(md))
                    .environment(\.openURL, OpenURLAction { url in
                        if url.host == "seek.courseload.invalid", let s = Double(url.lastPathComponent) {
                            onSeek(s)
                            return .handled
                        }
                        return InAppLinks.result(url)
                    })
                if recording.summary_edited == true {
                    Text("Edited by you.").font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
                }
            }

            if status == "failed", let e = lastJob?.error, !e.isEmpty {
                Text(e).font(.subheadline).foregroundStyle(Theme.danger)
            }
            if status == "done", lastJob?.status == "failed", let e = lastJob?.error {
                Text("The last re-summary didn't work: \(e)").font(.caption).foregroundStyle(Theme.danger)
            }

            if !recording.hasLines {
                Text("Once the transcript is ready, you can summarize it with Claude here.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
            } else if noKey, ["none", "failed", "empty"].contains(status) {
                Text("To summarize with Claude, add your Anthropic API key in Settings.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                Button("Open Settings") { router.sheet = .settings }.buttonStyle(.ghost)
            } else if settings != nil, ["none", "failed", "empty"].contains(status) {
                VStack(alignment: .leading, spacing: 10) {
                    Button { Task { await summarize(nil) } } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Theme.accentInk) } else { Image(systemName: "sparkles") }
                            Text(status == "failed" ? "Try again" : "Summarize with Claude")
                        }
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(busy)
                    if !costLine.isEmpty {
                        Text(costLine).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                    }
                    if topicsFree { topicsToggle }
                    HStack(spacing: 16) {
                        modelMenu
                        Button("Change instructions") { editingInstructions = true }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
            }

            if let error {
                Text(error).font(.subheadline).foregroundStyle(Theme.danger)
            }
        }
        .card(padding: 20)
        .task(id: "\(recording.id):\(status):\(recording.hasLines)") { await load() }
        .task(id: status == "queued") {
            // While Claude works, check every 30 seconds (the server also checks every minute).
            guard status == "queued" else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if let r = try? await APIClient.shared?.ok("POST", "/recordings/\(recording.id)/summary/check").decode(FullRecording.self),
                   r.summary_status != "queued" {
                    onChange(r)
                    return
                }
            }
        }
        .sheet(isPresented: $editingInstructions) {
            InstructionsSheet(initial: estimate?.instructions ?? settings?.default_instructions ?? "",
                              edited: recording.summary_edited == true,
                              source: estimate?.instructions_source,
                              costLine: costLine,
                              redo: status == "done") { text in
                Task { await summarize(text) }
            }
        }
        .sheet(isPresented: $editingText) {
            MarkdownEditSheet(text: recording.summary_md ?? "") { md in
                guard let api = APIClient.shared else { return false }
                do {
                    onChange(try await api.ok("PATCH", "/recordings/\(recording.id)", json: ["summary_md": md]).decode(FullRecording.self))
                    return true
                } catch {
                    self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't save your changes."
                    return false
                }
            }
        }
    }

    private var topicsToggle: some View {
        let topicsCost = estimate?.topics.flatMap { t in
            mode.map { ClaudeSettings.cost(chosen, mode: $0, tokensIn: t.input_tokens, tokensOut: t.output_tokens) } ?? nil
        }
        return Toggle(isOn: Binding(get: { withTopics }, set: { on in
            withTopics = on
            Task { _ = try? await APIClient.shared?.ok("PUT", "/claude/settings", json: ["auto_topics": on]) }
        })) {
            Text("Tag topics too\(topicsCost.map { " (about \(ClaudeSettings.money($0)) more)" } ?? "")")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.7))
        }
        .tint(Theme.accent)
    }

    private var modelMenu: some View {
        Menu {
            if let s = settings {
                ForEach(s.modes) { md in
                    Section(md.name + (md.blurb.map { ": \($0)" } ?? "")) {
                        ForEach(s.models) { m in
                            Button {
                                model = m.id
                                mode = md.id
                            } label: {
                                let c = estimate.map { ClaudeSettings.money(ClaudeSettings.cost(m, mode: md.id, tokensIn: $0.input_tokens, tokensOut: $0.output_tokens)) } ?? ""
                                if model == m.id && mode == md.id {
                                    Label("\(m.name)  \(c)", systemImage: "checkmark")
                                } else {
                                    Text("\(m.name)  \(c)")
                                }
                            }
                        }
                    }
                }
            }
        } label: {
            Text("Change model").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
        }
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        if let s = try? await api.get("/claude/settings", as: ClaudeSettings.self) { settings = s }
        guard recording.hasLines else { return }
        if let e = try? await api.get("/recordings/\(recording.id)/summary/estimate", as: SummaryEstimate.self) {
            estimate = e
            if model == nil { model = e.model; mode = e.mode }
            withTopics = e.topics?.auto ?? false
        }
        if let jobs = try? await api.get("/recordings/\(recording.id)/summary/jobs", as: [SummaryJob].self) {
            lastJob = jobs.first
        }
    }

    private func summarize(_ instructions: String?) async {
        guard let api = APIClient.shared else { return }
        busy = true
        error = nil
        defer { busy = false }
        var body: [String: Any] = ["with_topics": withTopics && topicsFree]
        body["instructions"] = instructions ?? NSNull()
        body["model"] = model ?? NSNull()
        body["mode"] = mode ?? NSNull()
        do {
            onChange(try await api.ok("POST", "/recordings/\(recording.id)/summarize", json: body).decode(FullRecording.self))
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't start the summary."
        }
    }
}

/// Instructions for one summary (the web's "Change instructions for this one").
private struct InstructionsSheet: View {
    var initial: String
    var edited: Bool
    var source: SummaryEstimate.Source?
    var costLine: String
    var redo: Bool
    var onStart: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    FieldLabel("Instructions for this summary")
                    TextEditor(text: $text)
                        .font(.footnote.monospaced())
                        .focused($focused)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 220)
                        .padding(8)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(focused ? Theme.accent.opacity(0.6) : Theme.line))
                    if edited {
                        Label("You've edited this summary. Re-summarizing replaces your edits with Claude's new version.",
                              systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Theme.danger)
                            .padding(10)
                            .background(Theme.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    Text(sourceText + "Changes here are only for this recording. Set defaults for every class in Settings.")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                    if !costLine.isEmpty { Text(costLine).font(.caption).foregroundStyle(Theme.ink.opacity(0.55)) }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle(redo ? "Re-summarize" : "Summarize")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(redo ? "Re-summarize" : "Summarize") { onStart(text); dismiss() }
                        .fontWeight(.semibold)
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationBackground(Theme.surface)
        .onAppear { if text.isEmpty { text = initial } }
    }

    private var sourceText: String {
        switch source?.from {
        case "class": return "These start from \(source?.class_name ?? "the class")'s own instructions. "
        case "recording": return "These are the instructions last used for this recording. "
        default: return "These start from your default instructions. "
        }
    }
}

/// Edit a summary's or study guide's Markdown by hand (SummaryEditor.jsx).
struct MarkdownEditSheet: View {
    var title = "Edit summary"
    var text: String
    var onSave: (String) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var saving = false

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .font(.callout)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(Theme.surface)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(saving ? "Saving…" : "Save") {
                            Task {
                                saving = true
                                if await onSave(draft) { dismiss() }
                                saving = false
                            }
                        }
                        .fontWeight(.semibold)
                        .disabled(saving)
                    }
                }
        }
        .presentationBackground(Theme.surface)
        .onAppear { if draft.isEmpty { draft = text } }
    }
}

// MARK: topics

private struct TopicsData: Decodable {
    struct Moment: Decodable, Hashable {
        var t: Double
        var note: String?
    }
    struct Tag: Decodable, Identifiable {
        var topic_id: String
        var name: String
        var description: String?
        var emphasis: Int?
        var minutes: Double?
        var exam: Bool?
        var why: String?
        var moments: [Moment]
        var id: String { topic_id }
    }
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
    }
    var status: String
    var tags: [Tag]
    var estimate: Estimate?
    var error: String?
}

struct TopicsSection: View {
    var recording: FullRecording
    var onSeek: (Double) -> Void

    @State private var data: TopicsData?
    @State private var settings: ClaudeSettings?
    @State private var busy = false
    @State private var error: String?

    private static let emphasis = [1: "Mentioned in passing", 2: "Covered briefly", 3: "Taught properly", 4: "Stressed", 5: "Stressed hard"]

    var body: some View {
        Group {
            if let data {
                content(data)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task(id: "\(recording.id):\(recording.topics_status ?? "")") { await load() }
        .task(id: data?.status == "queued") {
            guard data?.status == "queued" else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if let r = try? await APIClient.shared?.ok("POST", "/recordings/\(recording.id)/topics/check").decode(TopicsData.self) {
                    data = r
                    if r.status != "queued" { return }
                }
            }
        }
    }

    private func content(_ data: TopicsData) -> some View {
        let s = settings
        let cost = data.estimate.flatMap { e in
            s.flatMap { s in ClaudeSettings.cost(s.models.first { $0.id == s.model }, mode: s.mode, tokensIn: e.input_tokens, tokensOut: e.output_tokens) }
        }
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Topics", symbol: "tag")
            if data.status == "queued" {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Claude is finding this lecture's topics. You can leave this page.")
                }
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
            }
            if data.tags.isEmpty && data.status != "queued" {
                Text("Claude can list the concepts this lecture taught, how long each took and how much the professor stressed it, so you can browse the class by concept.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                if s?.has_key == false {
                    Text("Add your Anthropic API key in Settings to tag topics.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                } else {
                    Button { Task { await tag() } } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView() } else { Image(systemName: "tag") }
                            Text("Tag topics\(cost.map { " · about \(ClaudeSettings.money($0))" } ?? "")")
                        }
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                    .disabled(busy || s == nil)
                }
            }
            if data.status == "failed", let e = data.error, !e.isEmpty {
                Text(e).font(.subheadline).foregroundStyle(Theme.danger)
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
            if !data.tags.isEmpty && data.status != "queued" {
                VStack(spacing: 0) {
                    ForEach(Array(data.tags.enumerated()), id: \.element.id) { i, t in
                        if i > 0 { Divider().overlay(Theme.line.opacity(0.7)) }
                        row(t)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    if let cid = recording.class_id {
                        NavigationLink(value: NativeRoute.klass(cid)) {
                            Label("All of this class's topics", systemImage: "point.3.connected.trianglepath.dotted")
                        }
                    }
                    if s?.has_key == true {
                        Button { Task { await tag() } } label: {
                            Label("Tag again\(cost.map { " · about \(ClaudeSettings.money($0))" } ?? "")", systemImage: "arrow.clockwise")
                        }
                        .disabled(busy)
                    }
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
        }
        .card(padding: 20)
    }

    private func row(_ t: TopicsData.Tag) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 8, lineSpacing: 4) {
                Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { i in
                        Circle().fill(i <= (t.emphasis ?? 1) ? Theme.accent : Theme.ink.opacity(0.15)).frame(width: 6, height: 6)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(Self.emphasis[max(1, min(5, t.emphasis ?? 1))] ?? "")
                if t.exam == true {
                    Text("On a test").font(.caption2.weight(.semibold)).foregroundStyle(Theme.danger)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Theme.danger.opacity(0.1), in: Capsule())
                }
                if let m = t.minutes, m > 0 {
                    Text("about \(max(1, Int(m.rounded()))) min").font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
                }
            }
            let why = (t.why ?? "").isEmpty ? "" : (t.why!.prefix(1).uppercased() + t.why!.dropFirst() + ". ")
            if !why.isEmpty || !(t.description ?? "").isEmpty {
                Text(why + (t.description ?? "")).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            FlowRow(spacing: 6, lineSpacing: 6) {
                ForEach(t.moments, id: \.self) { m in
                    Button { onSeek(m.t) } label: {
                        Text(timestamp(m.t)).font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.ink.opacity(0.75))
                            .padding(.horizontal, 10).frame(minHeight: 30)
                            .background(Theme.wash.opacity(0.6), in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.line))
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))
                    .accessibilityLabel("Play \(t.name) from \(timestamp(m.t))")
                }
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contextMenu {
            Button(role: .destructive) { Task { await untag(t) } } label: { Label("Remove from this lecture", systemImage: "xmark") }
        }
        .accessibilityAction(named: "Remove from this lecture") { Task { await untag(t) } }
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        data = try? await api.get("/recordings/\(recording.id)/topics", as: TopicsData.self)
        if settings == nil { settings = try? await api.get("/claude/settings", as: ClaudeSettings.self) }
    }

    private func tag() async {
        guard let api = APIClient.shared, let s = settings else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            data = try await api.ok("POST", "/recordings/\(recording.id)/topics", json: ["model": s.model, "mode": s.mode]).decode(TopicsData.self)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't start tagging."
        }
    }

    private func untag(_ t: TopicsData.Tag) async {
        if let r = try? await APIClient.shared?.ok("DELETE", "/recordings/\(recording.id)/topics/\(t.topic_id)").decode(TopicsData.self) {
            data = r
        }
    }
}
