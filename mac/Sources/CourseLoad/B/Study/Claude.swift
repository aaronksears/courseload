import SwiftUI

// Everything design B asks Claude for goes through here. Nothing is sent until you've
// seen the models and what each should cost, and pressed the button that says so.

struct ClaudeChoice: Equatable { var model: String, mode: String }

/// The settings and credit every Claude panel needs.
@MainActor
final class ClaudeDesk: ObservableObject {
    static let shared = ClaudeDesk()
    struct Usage: Decodable { var low: Bool?, remaining_usd: Double? }
    @Published var settings: ClaudeSettings?
    @Published var usage: Usage?
    func load() async {
        guard let api = APIClient.shared else { return }
        if let s = try? await api.get("/claude/settings", as: ClaudeSettings.self) { settings = s }
        if let u = try? await api.get("/claude/usage", as: Usage.self) { usage = u }
    }
    var usual: ClaudeChoice? { settings.map { .init(model: $0.model, mode: $0.mode) } }
    func price(_ c: ClaudeChoice?, _ tokensIn: Int, _ tokensOut: Int, count: Int = 1) -> String? {
        guard let c, let m = settings?.models.first(where: { $0.id == c.model }) else { return nil }
        return ClaudeSettings.cost(m, mode: c.mode, tokensIn: tokensIn, tokensOut: tokensOut, count: count).map { ClaudeSettings.money($0) }
    }
}

/// Every model with its price for this much text. Click a price to choose it.
struct ModelTable: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    @Binding var choice: ClaudeChoice?
    var tokensIn: Int, tokensOut: Int, count = 1
    /// Leave out the slower, half-price way when an answer is wanted right away.
    var rightAway = false

    var body: some View {
        if let s = desk.settings {
            let modes = s.modes.filter { !rightAway || $0.id == "standard" }
            VStack(alignment: .leading, spacing: 10) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 4) {
                    if !rightAway {
                        GridRow {
                            Text("Model").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10)
                            ForEach(modes) { Text($0.name).frame(width: 78) }
                        }
                        .font(.callout).foregroundStyle(Ink.quiet)
                    }
                    ForEach(s.models) { m in
                        GridRow {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.name).fontWeight(.semibold).foregroundStyle(Ink.ink)
                                if let b = m.blurb { Text(b).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                            }
                            .padding(.vertical, 7).padding(.leading, 10).frame(maxWidth: .infinity, alignment: .leading)
                            ForEach(modes) { cell(m, $0) }
                        }
                    }
                }
                if !rightAway, let b = s.modes.first(where: { $0.id == choice?.mode }) { Text("\(b.name): \(b.blurb ?? "")").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
            }
        } else { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(20) }
    }
    private func cell(_ m: ClaudeSettings.Model, _ mode: ClaudeSettings.Mode) -> some View {
        let c = ClaudeChoice(model: m.id, mode: mode.id), on = choice == c, price = desk.price(c, tokensIn, tokensOut, count: count) ?? ""
        return Button { choice = c } label: {
            Text(price).font(.body.weight(on ? .semibold : .regular).monospacedDigit()).foregroundStyle(on ? Ink.onAccent : Ink.ink)
                .frame(width: 70, height: 30).background(on ? Ink.accent : Ink.ink.opacity(0.06), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).padding(.trailing, 6).accessibilityLabel("\(m.name), \(mode.name), about \(price)").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Shown when there's no key yet, or the credit is running out.
struct ClaudeNotice: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var body: some View {
        if desk.settings?.has_key == false {
            VStack(alignment: .leading, spacing: 10) {
                Text("To use Claude, add your Anthropic API key in Settings.").foregroundStyle(Ink.quiet)
                Button("Open Settings") { DesignSwitch.openInA("/settings#claude") }
            }
        } else if desk.usage?.low == true, let left = desk.usage?.remaining_usd {
            Label("Your Claude credit is low: about \(ClaudeSettings.money(max(0, left))) left.", systemImage: "exclamationmark.triangle").foregroundStyle(Ink.late)
        }
    }
}

/// Models, instructions and price for a summary, then the button that sends it.
struct SummaryAsk: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var rec: FullRecording, estimate: SummaryEstimate
    var cancel: (() -> Void)?
    var send: (_ json: [String: Any]) async -> Void
    @State private var choice: ClaudeChoice?
    @State private var words = ""
    @State private var showWords = false
    @State private var topics = false
    @State private var busy = false

    private var start: String { estimate.instructions ?? desk.settings?.default_instructions ?? "" }
    private var again: Bool { !(rec.summary_md ?? "").isEmpty }

    var body: some View {
        let e = estimate, extra = e.topics.flatMap { $0.status == "queued" ? nil : $0 }
        let price = desk.price(choice, e.input_tokens + (topics ? extra?.input_tokens ?? 0 : 0), e.output_tokens + (topics ? extra?.output_tokens ?? 0 : 0))
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(again ? "Summarize again?" : "Summarize with Claude").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
                Text(again ? (rec.summary_edited == true ? "This replaces the summary you have, including your own edits." : "This replaces the summary you have.") : "You get a summary with links to the moments it came from.")
                    .foregroundStyle(again && rec.summary_edited == true ? Ink.late : Ink.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ClaudeNotice()
            ModelTable(choice: $choice, tokensIn: e.input_tokens, tokensOut: e.output_tokens)
            if let t = extra {
                Toggle("Find topics too\(desk.price(choice, t.input_tokens, t.output_tokens).map { ", about \($0) more" } ?? "")", isOn: Binding(get: { topics }, set: { on in
                    topics = on
                    Task { _ = try? await APIClient.shared?.ok("PUT", "/claude/settings", json: ["auto_topics": on]) }
                })).toggleStyle(.checkbox).foregroundStyle(Ink.ink)
            }
            VStack(alignment: .leading, spacing: 8) {
                Button { withAnimation(.snappy(duration: 0.2)) { showWords.toggle() } } label: {
                    HStack(spacing: 6) { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(showWords ? 90 : 0)); Text("Change the instructions") }.foregroundStyle(Ink.accent).contentShape(.rect)
                }
                .buttonStyle(.plain)
                if showWords {
                    TextEditor(text: $words).font(.system(size: 13)).scrollContentBackground(.hidden).foregroundStyle(Ink.ink).frame(height: 150).padding(8).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 10)).accessibilityLabel("Instructions")
                    Text(e.instructions_source?.from == "class" ? "These are \(e.instructions_source?.class_name ?? "this class")'s own instructions. Changes here are only for this recording." : e.instructions_source?.from == "recording" ? "These were used last time for this recording." : "These are your usual instructions. Changes here are only for this recording.")
                        .font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Text("Prices are estimates.").font(.callout).foregroundStyle(Ink.quiet)
                Spacer()
                if let cancel { Button("Cancel", action: cancel).controlSize(.large).keyboardShortcut(.cancelAction) }
                Button { go() } label: { MainLabel(busy ? "Sending" : "Summarize\(price.map { ", about \($0)" } ?? "")") }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(busy || choice == nil || desk.settings?.has_key != true || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear { choice = .init(model: e.model, mode: e.mode); topics = extra != nil && e.topics?.auto == true; words = start }
    }
    private func go() {
        guard let c = choice, !busy else { return }
        busy = true
        Task { await send(["model": c.model, "mode": c.mode, "with_topics": topics, "instructions": words == start ? NSNull() as Any : words]); busy = false }
    }
}

/// The same for finding a lecture's topics.
struct TopicsAsk: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var estimate: LectureTopics.Estimate, again: Bool
    var cancel: (() -> Void)?
    var send: (ClaudeChoice) async -> Void
    @State private var choice: ClaudeChoice?
    @State private var busy = false

    var body: some View {
        let price = desk.price(choice, estimate.input_tokens, estimate.output_tokens)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(again ? "Find topics again?" : "Find this lecture's topics").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
                Text(again ? "This replaces the topics found for this lecture." : "Claude lists what the lecture taught, how much each thing was stressed, and the moments that cover it.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ClaudeNotice()
            ModelTable(choice: $choice, tokensIn: estimate.input_tokens, tokensOut: estimate.output_tokens)
            Text("Haiku is plenty for finding topics. Sonnet is better at judging what was stressed.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Prices are estimates.").font(.callout).foregroundStyle(Ink.quiet)
                Spacer()
                if let cancel { Button("Cancel", action: cancel).controlSize(.large).keyboardShortcut(.cancelAction) }
                Button { guard let c = choice, !busy else { return }; busy = true; Task { await send(c); busy = false } } label: { MainLabel(busy ? "Sending" : "Find Topics\(price.map { ", about \($0)" } ?? "")") }
                    .buttonStyle(.borderedProminent).controlSize(.large).disabled(busy || choice == nil || desk.settings?.has_key != true)
            }
        }
        .onChange(of: desk.usual, initial: true) { if choice == nil { choice = $1 } }
    }
}

// MARK: explaining a passage

struct Explanation: Decodable, Identifiable {
    let id: String
    var passage: String, style: String, source: String?, answer_md: String, cost_usd: Double?
}
struct Explanations: Decodable {
    struct Estimate: Decodable { var input_tokens: Int, output_tokens: Int }
    var items: [Explanation], estimate: Estimate?, estimate_transcript: Estimate?, model: String?
}
enum ExplainStyle: String, CaseIterable {
    case simpler, analogy, example
    var label: String { switch self { case .simpler: "Simpler"; case .analogy: "Analogy"; case .example: "Example" } }
    var blurb: String { switch self { case .simpler: "Plain words, step by step."; case .analogy: "Compared to everyday life."; case .example: "A small worked example." } }
}

/// A passage you selected and where it is, for the button and the pop-up beside it.
struct Passage: Equatable { var text: String, rect: CGRect, source: String }

struct ExplainPanel: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var rec: FullRecording, passage: Passage, seek: (Double) -> Void
    @State private var style = ExplainStyle.simpler
    @State private var choice: ClaudeChoice?
    @State private var saved: Explanations?
    @State private var answer: Explanation?
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        let e = passage.source == "transcript" ? saved?.estimate_transcript : saved?.estimate, extra = Int((Double(passage.text.count) / 3.6).rounded())
        VStack(alignment: .leading, spacing: 14) {
            Text(passage.text).italic().foregroundStyle(Ink.quiet).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            if let a = answer {
                ScrollView { ReadText(text: a.answer_md, seek: seek).frame(maxWidth: .infinity, alignment: .leading) }.scrollIndicators(.never).modifier(EdgeFade()).frame(maxHeight: 340).fixedSize(horizontal: false, vertical: true)
                HStack { Text("\(ClaudeSettings.money(a.cost_usd)). Saved under Explanations.").font(.callout).foregroundStyle(Ink.quiet); Spacer(); Button("Explain Another Way") { answer = nil } }
            } else {
                Segments(items: ExplainStyle.allCases.map { ($0.rawValue, $0.label) }, choice: style.rawValue, name: "How to explain it") { style = ExplainStyle(rawValue: $0) ?? .simpler }
                Text(style.blurb).font(.callout).foregroundStyle(Ink.quiet)
                ClaudeNotice()
                if let e {
                    ModelTable(choice: $choice, tokensIn: e.input_tokens + extra, tokensOut: e.output_tokens, rightAway: true)
                    HStack {
                        Text("Answers in seconds.").font(.callout).foregroundStyle(Ink.quiet)
                        Spacer()
                        if busy { ProgressView().controlSize(.small) }
                        Button(action: ask) { MainLabel("Explain\(desk.price(choice, e.input_tokens + extra, e.output_tokens).map { ", about \($0)" } ?? "")") }
                            .buttonStyle(.borderedProminent).controlSize(.large).disabled(busy || choice == nil || desk.settings?.has_key != true)
                    }
                } else if problem == nil { ProgressView().controlSize(.small) }
                if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .padding(20).frame(width: 400).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .task {
            if desk.settings == nil { await desk.load() }
            do { saved = try await APIClient.shared?.get("/recordings/\(rec.id)/explanations", as: Explanations.self) } catch { problem = error.localizedDescription }
            if let m = saved?.model ?? desk.settings?.model { choice = .init(model: m, mode: "standard") }
        }
    }
    private func ask() {
        guard let c = choice, !busy else { return }
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do {
                answer = try await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/explain", json: ["passage": passage.text, "style": style.rawValue, "model": c.model, "source": passage.source]).decode(Explanation.self)
                NotificationCenter.default.post(name: .explained, object: rec.id)
            } catch { problem = error.localizedDescription }
        }
    }
}
extension Notification.Name { static let explained = Notification.Name("explained") }

/// The Explain button beside selected words, and its pop-up.
struct ExplainsSelection: ViewModifier {
    var rec: FullRecording, seek: (Double) -> Void
    @Binding var picked: Passage?
    @Binding var asking: Passage?
    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                GeometryReader { g in
                    if let p = picked, asking == nil {
                        Button("Explain", systemImage: "lightbulb") { asking = p }.buttonStyle(.plain).font(.callout.weight(.semibold)).foregroundStyle(Ink.ink)
                            .padding(.horizontal, 14).frame(height: 32).background(Ink.under, in: .capsule).glassEffect(.regular.interactive(), in: .capsule)
                            .position(x: min(max(p.rect.midX, 60), g.size.width - 60), y: p.rect.maxY + 26 > g.size.height ? max(20, p.rect.minY - 24) : p.rect.maxY + 24)
                            .help("Have Claude explain these words. You see the price first.")
                    }
                }
            }
            .popover(isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil; picked = nil } }), attachmentAnchor: .rect(.rect(asking?.rect ?? .zero)), arrowEdge: .bottom) {
                if let p = asking { ExplainPanel(rec: rec, passage: p, seek: seek) }
            }
    }
}

/// Every explanation asked for in this lecture.
struct ExplanationsSide: View {
    var rec: FullRecording, seek: (Double) -> Void
    @State private var saved: Explanations?
    @State private var removing: Explanation?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let items = saved?.items {
                    if items.isEmpty { Text("Select words in the transcript or summary, then press Explain. The answers are kept here.").foregroundStyle(Ink.quiet) }
                    ForEach(items) { e in
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(alignment: .top) {
                                Text("“\(e.passage)”").italic().foregroundStyle(Ink.quiet).lineLimit(3).textSelection(.enabled)
                                Spacer(minLength: 12)
                                Button("Delete", systemImage: "trash") { removing = e }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.quiet).help("Delete this explanation")
                            }
                            ReadText(text: e.answer_md, seek: seek)
                            Text([ExplainStyle(rawValue: e.style)?.label ?? e.style, e.source == "transcript" ? "from the transcript" : "from the summary"].joined(separator: ", ")).font(.callout).foregroundStyle(Ink.quiet)
                        }
                        if e.id != items.last?.id { Divider() }
                    }
                } else { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 8)
        }
        .modifier(EdgeFade())
        .task(id: rec.id) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .explained)) { _ in Task { await load() } }
        .confirmationDialog("Delete this explanation?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { e in
            Button("Delete", role: .destructive) { Task { do { try await APIClient.shared?.ok("DELETE", "/explanations/\(e.id)"); await load() } catch { Store.shared.say(error.localizedDescription, error: true) } } }
        }
    }
    private func load() async { if let s = try? await APIClient.shared?.get("/recordings/\(rec.id)/explanations", as: Explanations.self) { saved = s } }
}

/// A row of choices with the chosen one filled in.
struct Segments: View {
    @Namespace private var space
    var items: [(id: String, title: String)], choice: String, name: String, pick: (String) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.id) { i in
                let on = i.id == choice
                Button { pick(i.id) } label: {
                    Text(i.title).font(.callout.weight(on ? .semibold : .regular)).foregroundStyle(on ? Ink.onAccent : Ink.ink).frame(maxWidth: .infinity).frame(height: 28)
                        .background { if on { Capsule().fill(Ink.accent).matchedGeometryEffect(id: "on", in: space) } }.contentShape(.capsule)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(Ink.ink.opacity(0.08), in: .capsule).animation(.snappy(duration: 0.22), value: choice)
        .accessibilityElement(children: .contain).accessibilityLabel(name)
    }
}
