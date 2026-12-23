import SwiftUI

// Lecture topics across a class, as on the web: the class page's Topics tab
// (ClassTopics.jsx, with TopicDetail and TagTopicsPanel), the concept map
// (ConceptMap.jsx, lib/topics.js) and an assignment's "From your lectures"
// card (LectureLinks.jsx). The recording page's own topics are TopicsSection in
// RecordingClaude.swift.

// MARK: data

struct TopicMoment: Decodable, Hashable {
    var t: Double
    var note: String?
}

struct ClassTopicsData: Decodable {
    struct Lecture: Decodable, Identifiable {
        var recording_id: String
        var title: String?
        var date: String
        var emphasis: Int?
        var exam: Bool?
        var why: String?
        var moments: [TopicMoment]
        var id: String { recording_id }
    }
    struct Topic: Decodable, Identifiable {
        let id: String
        var name: String
        var description: String?
        var score: Double
        var lectures: [Lecture]
        var minutes: Double
        var exam: Bool
        var level: Int
        var first: String
    }
    struct Link: Decodable {
        var a: String
        var b: String
        var count: Int
        var how: String?
    }
    struct LectureNode: Decodable, Identifiable {
        let id: String
        var title: String?
        var date: String
        var topic_ids: [String]
    }
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
        var count: Int?
    }
    var topics: [Topic]
    var links: [Link]
    var lectures: [LectureNode]
    var transcribed: Int
    var untagged: Int
    var queued: Int
    var estimate_new: Estimate?
    var estimate_all: Estimate?
    var error: String?
}

enum TopicWords {
    static let emphasis = [1: "Mentioned in passing", 2: "Covered briefly", 3: "Taught properly", 4: "Stressed", 5: "Stressed hard"]
    static func emphasisLabel(_ level: Int?) -> String { emphasis[max(1, min(5, level ?? 1))] ?? "" }

    /// The meter's words for a topic's level (0–100, the most stressed is 100).
    static func levelLabel(_ level: Int) -> String {
        level >= 75 ? "Study first" : level >= 45 ? "Important" : level >= 20 ? "Good to know" : "Minor"
    }

    /// "2026-12-04" → "Dec 4" (formatShortDate).
    static func shortDate(_ iso: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: String(iso.prefix(10))) else { return iso }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }

    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
}

/// Five dots for how much the professor stressed something.
struct EmphasisDots: View {
    var level: Int?
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Circle().fill(i <= (level ?? 1) ? Theme.accent : Theme.ink.opacity(0.15)).frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(TopicWords.emphasisLabel(level))
    }
}

/// "On a test" in red.
struct ExamBadge: View {
    var body: some View {
        Text("On a test").font(.caption2.weight(.semibold)).foregroundStyle(Theme.danger)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(Theme.danger.opacity(0.1), in: Capsule())
    }
}

/// A lecture moment: the time, and what was said there. Opens the lecture at it.
struct MomentChip: View {
    var recordingId: String
    var moment: TopicMoment
    var body: some View {
        NavigationLink(value: LectureRoute(id: recordingId, at: moment.t)) {
            HStack(spacing: 6) {
                Text(timestamp(moment.t)).font(.caption.weight(.semibold)).monospacedDigit()
                if let n = moment.note, !n.isEmpty { Text(n).font(.caption).lineLimit(1) }
            }
            .foregroundStyle(Theme.ink.opacity(0.75))
            .padding(.horizontal, 10).frame(minHeight: 30)
            .background(Theme.wash.opacity(0.6), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line))
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityLabel("Play from \(timestamp(moment.t))\(moment.note.map { ", \($0)" } ?? "")")
    }
}

// MARK: tagging

/// Pick a model for tagging topics, see what it should cost, and start (TagTopicsPanel.jsx).
struct TagTopicsPanel: View {
    var settings: ClaudeSettings?
    var estimate: ClassTopicsData.Estimate?
    var label: String
    var busy: Bool
    var onStart: (String, String) -> Void
    @State private var model: String?
    @State private var mode: String?

    var body: some View {
        if let s = settings {
            if !s.has_key {
                Text("To tag topics with Claude, add your Anthropic API key in Settings > Claude.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
            } else {
                let m = s.models.first { $0.id == (model ?? s.model) }
                let md = mode ?? s.mode
                let count = estimate?.count ?? 1
                VStack(alignment: .leading, spacing: 10) {
                    Button { onStart(m?.id ?? s.model, md) } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Theme.accentInk) } else { Image(systemName: "tag") }
                            Text(label)
                        }
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(busy || count == 0)
                    HStack(spacing: 8) {
                        if let e = estimate, let m {
                            let cost = ClaudeSettings.cost(m, mode: md, tokensIn: e.input_tokens, tokensOut: e.output_tokens, count: count)
                            let modeName = s.modes.first { $0.id == md }?.name.lowercased() ?? md
                            Text("\(m.name), \(modeName) · about \(ClaudeSettings.money(cost))\(count > 1 ? " for \(count) lectures" : "")")
                                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                        }
                        Spacer(minLength: 0)
                        Menu {
                            Section("Model") {
                                ForEach(s.models) { x in
                                    Button { model = x.id } label: {
                                        let c = estimate.flatMap { ClaudeSettings.cost(x, mode: md, tokensIn: $0.input_tokens, tokensOut: $0.output_tokens, count: count) }
                                        if x.id == (model ?? s.model) {
                                            Label("\(x.name) · \(ClaudeSettings.money(c))", systemImage: "checkmark")
                                        } else {
                                            Text("\(x.name) · \(ClaudeSettings.money(c))")
                                        }
                                    }
                                }
                            }
                            Section("Speed") {
                                ForEach(s.modes) { x in
                                    Button { mode = x.id } label: {
                                        if x.id == md { Label(x.name, systemImage: "checkmark") } else { Text(x.name) }
                                    }
                                }
                            }
                        } label: {
                            Text("Change model").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                                .frame(minHeight: 32)
                        }
                    }
                }
            }
        }
    }
}

// MARK: one topic

/// What a topic is, what it connects to, and every lecture moment that covers it.
struct TopicDetail: View {
    var topic: ClassTopicsData.Topic
    var overview: ClassTopicsData
    var onSelect: (String) -> Void
    var onRenamed: (String) -> Void
    var onClose: (() -> Void)? = nil
    @State private var renaming = false
    @State private var name = ""
    @State private var error: String?

    private var related: [(other: ClassTopicsData.Topic, how: String)] {
        let byId = Dictionary(overview.topics.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return overview.links.compactMap { l in
            guard l.a == topic.id || l.b == topic.id, let o = byId[l.a == topic.id ? l.b : l.a] else { return nil }
            return (o, l.how ?? "")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top) {
                    Text(topic.name).displayFont(20, relativeTo: .title3).foregroundStyle(Theme.ink)
                    Spacer()
                    Button { name = topic.name; renaming = true } label: {
                        Image(systemName: "pencil").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityLabel("Rename or merge \(topic.name)")
                    if let onClose {
                        Button(action: onClose) {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink.opacity(0.55))
                                .frame(width: 36, height: 36)
                        }
                        .accessibilityLabel("Close")
                    }
                }
                if let d = topic.description, !d.isEmpty {
                    Text(d).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65)).fixedSize(horizontal: false, vertical: true)
                }
                Text("\(TopicWords.levelLabel(topic.level)) · about \(max(1, Int(topic.minutes.rounded()))) min over \(TopicWords.plural(topic.lectures.count, "lecture"))\(topic.exam ? " · came up for a test" : "")")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                if let error { Text(error).font(.caption).foregroundStyle(Theme.danger) }
            }

            if !related.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel("Connected to")
                    // Names with how they connect, which often runs to two lines: a
                    // roomy rounded box, the name above the reason, not a tight pill.
                    FlowRow(spacing: 8, lineSpacing: 8) {
                        ForEach(related, id: \.other.id) { r in
                            Button { onSelect(r.other.id) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(r.other.name).font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.ink.opacity(0.85))
                                    if !r.how.isEmpty {
                                        Text(r.how).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Theme.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                            }
                            .buttonStyle(PressableStyle(scale: 0.97))
                            .accessibilityLabel(r.how.isEmpty ? r.other.name : "\(r.other.name), \(r.how)")
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                FieldLabel("In lectures")
                ForEach(topic.lectures) { l in
                    VStack(alignment: .leading, spacing: 4) {
                        FlowRow(spacing: 8, lineSpacing: 4) {
                            NavigationLink(value: LectureRoute(id: l.recording_id)) {
                                Text("\(TopicWords.shortDate(l.date)) · \(l.title ?? "Lecture")")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            }
                            EmphasisDots(level: l.emphasis)
                            if l.exam == true { ExamBadge() }
                        }
                        if let w = l.why, !w.isEmpty {
                            Text(w.prefix(1).uppercased() + w.dropFirst()).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                        }
                        if !l.moments.isEmpty {
                            FlowRow(spacing: 6, lineSpacing: 6) {
                                ForEach(l.moments, id: \.self) { MomentChip(recordingId: l.recording_id, moment: $0) }
                            }
                        }
                    }
                }
            }
        }
        .alert("Rename topic", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Save") { Task { await rename() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Use another topic's name to merge the two.")
        }
    }

    private func rename() async {
        error = nil
        do {
            let r = try await APIClient.shared?.ok("PATCH", "/topics/\(topic.id)", json: ["name": name])
            onRenamed((r?.dict["id"] as? String) ?? topic.id)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't rename it."
        }
    }
}

// MARK: the class page's Topics section

/// Browse a class's lectures by concept: the emphasis meter, the concept map,
/// tagging and the Obsidian export (ClassTopics.jsx).
struct ClassTopicsSection: View {
    var klass: ClassInfo
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var data: ClassTopicsData?
    @State private var settings: ClaudeSettings?
    @State private var view = "list"
    @State private var sort = "emphasis"
    @State private var query = ""
    @State private var open: String?
    @State private var selected: String?
    @State private var withLectures = false
    @State private var tagging = false
    @State private var busy = false
    @State private var error: String?
    @State private var shareFile: SharedFile?

    private var color: Color { (klass.color ?? "").isEmpty ? Theme.accent : Color(hex: klass.color) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.card) {
            Text("Topics").displayFont(24, relativeTo: .title2).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Space.section - Space.card)
                .padding(.bottom, Space.heading - Space.card)
            if let data {
                header(data)
                if !data.topics.isEmpty {
                    PillSegmented(selection: $view, options: [("list", "By topic"), ("map", "Concept map")])
                    if view == "list" { list(data) } else { map(data) }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(20)
            }
        }
        .task(id: klass.id) { await load() }
        .task(id: (data?.queued ?? 0) > 0) {
            guard (data?.queued ?? 0) > 0 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if let r = try? await APIClient.shared?.ok("POST", "/classes/\(klass.id)/topics/check").decode(ClassTopicsData.self) {
                    data = r
                    if r.queued == 0 { return }
                }
            }
        }
        .sheet(item: $shareFile) { ActivitySheet(items: [$0.url]) }
    }

    private func header(_ data: ClassTopicsData) -> some View {
        let tagged = data.transcribed - data.untagged - data.queued
        return VStack(alignment: .leading, spacing: 12) {
            Text(data.topics.isEmpty
                 ? (data.transcribed > 0
                    ? "Have Claude tag your lectures to browse this class by concept and see what was stressed most."
                    : "Once lectures are transcribed, Claude can tag them with the concepts they taught.")
                 : "\(TopicWords.plural(data.topics.count, "topic")) from \(TopicWords.plural(tagged, "lecture")), ranked by how much the professor stressed them.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
            if data.queued > 0 {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Claude is tagging \(TopicWords.plural(data.queued, "lecture")). Batches usually take a few minutes; you can leave this page.")
                }
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
            }
            HStack(spacing: 10) {
                if data.transcribed > 0 && data.queued == 0 {
                    Button { withAnimation { tagging.toggle() } } label: {
                        Label(data.untagged > 0 ? "Tag \(TopicWords.plural(data.untagged, "lecture"))" : "Tag again", systemImage: "tag")
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                }
                if !data.topics.isEmpty {
                    Button { Task { await exportObsidian() } } label: { Label("Obsidian", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.ghost(fullWidth: true))
                        .accessibilityHint("Linked Markdown notes, one per lecture and one per topic")
                }
            }
            if tagging {
                Divider().overlay(Theme.line)
                if data.untagged > 0 {
                    TagTopicsPanel(settings: settings, estimate: data.estimate_new,
                                   label: "Tag \(TopicWords.plural(data.untagged, "new lecture"))", busy: busy) { m, md in
                        Task { await start(m, md, retag: false) }
                    }
                } else {
                    TagTopicsPanel(settings: settings, estimate: data.estimate_all,
                                   label: "Tag all \(data.estimate_all?.count ?? 0) again", busy: busy) { m, md in
                        Task { await start(m, md, retag: true) }
                    }
                }
                Text("Topics keep their names from lecture to lecture, so later lectures add to the same topics.\(settings?.auto_topics == true ? " New summaries tag their lecture's topics automatically." : "")")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.5)).fixedSize(horizontal: false, vertical: true)
            }
            if let e = data.error, !e.isEmpty, data.queued == 0 { Text(e).font(.subheadline).foregroundStyle(Theme.danger) }
            if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
        }
        .card(padding: Space.card)
    }

    // MARK: by topic

    private func shown(_ data: ClassTopicsData) -> [ClassTopicsData.Topic] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = q.isEmpty ? data.topics : data.topics.filter {
            $0.name.lowercased().contains(q) || ($0.description ?? "").lowercased().contains(q)
        }
        switch sort {
        case "az": return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case "first": return list.sorted { $0.first != $1.first ? $0.first < $1.first : $0.score > $1.score }
        default: return list.sorted { $0.score != $1.score ? $0.score > $1.score : $0.name.lowercased() < $1.name.lowercased() }
        }
    }

    private func list(_ data: ClassTopicsData) -> some View {
        let rows = shown(data)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.footnote).foregroundStyle(Theme.ink.opacity(0.4))
                    TextField("Find a topic", text: $query).font(.subheadline).submitLabel(.search)
                }
                .padding(.horizontal, 12).frame(minHeight: 40)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line))
                Menu {
                    Picker("Sort", selection: $sort) {
                        Text("Most stressed").tag("emphasis")
                        Text("Order taught").tag("first")
                        Text("A to Z").tag("az")
                    }
                } label: {
                    Label(sort == "az" ? "A to Z" : sort == "first" ? "Order taught" : "Most stressed", systemImage: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                        .padding(.horizontal, 12).frame(minHeight: 40)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.line))
                }
                .accessibilityLabel("Sort topics")
            }
            VStack(alignment: .leading, spacing: 0) {
                Label("Emphasis meter: how strongly and how long the professor covered each topic, across every lecture.", systemImage: "gauge.with.dots.needle.50percent")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                    .padding(.bottom, 8)
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Divider().overlay(Theme.line.opacity(0.7)) }
                    topicRow(t, data)
                }
                if rows.isEmpty {
                    Text("No topics match “\(query)”.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5))
                        .frame(maxWidth: .infinity).padding(.vertical, 24)
                }
            }
            .card(padding: Space.card)
        }
    }

    private func topicRow(_ t: ClassTopicsData.Topic, _ data: ClassTopicsData) -> some View {
        let isOpen = open == t.id
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { open = isOpen ? nil : t.id } } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            if t.exam { ExamBadge() }
                        }
                        Text("\(TopicWords.plural(t.lectures.count, "lecture")) · about \(max(1, Int(t.minutes.rounded()))) min\((t.description ?? "").isEmpty ? "" : " · \(t.description!)")")
                            .font(.caption).foregroundStyle(Theme.ink.opacity(0.5)).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 5) {
                        Text(TopicWords.levelLabel(t.level)).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.55))
                        Capsule().fill(Theme.ink.opacity(0.1)).frame(width: 72, height: 6)
                            .overlay(alignment: .leading) {
                                Capsule().fill(color).frame(width: 72 * CGFloat(max(4, t.level)) / 100, height: 6)
                            }
                    }
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.4))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(t.name), \(TopicWords.levelLabel(t.level)), \(t.level) of 100\(t.exam ? ", on a test" : "")")
            .accessibilityHint(isOpen ? "Hides the lectures" : "Shows where it was taught")
            if isOpen {
                TopicDetail(topic: t, overview: data, onSelect: { id in open = id; query = "" },
                            onRenamed: { id in Task { await load(); open = id } })
                    .padding(.bottom, 14)
            }
        }
    }

    // MARK: concept map

    private func map(_ data: ClassTopicsData) -> some View {
        let wide = sizeClass == .regular
        let detail = Group {
            if let t = data.topics.first(where: { $0.id == selected }) {
                TopicDetail(topic: t, overview: data, onSelect: { selected = $0 },
                            onRenamed: { id in Task { await load(); selected = id } },
                            onClose: { selected = nil })
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tap a topic to see where it was taught.").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("Lines are connections a lecture made between two topics. Drag to move the map, pinch to zoom.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
                    Text("Want this in Obsidian? Export the notes above and open the folder as a vault; its graph view shows the same web.")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.45)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Space.card)

        return VStack(alignment: .leading, spacing: 12) {
            Toggle("Show lectures", isOn: $withLectures)
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.75)).tint(Theme.accent)
            if wide {
                HStack(alignment: .top, spacing: Space.card) {
                    ConceptMapView(overview: data, color: color, selected: $selected, withLectures: withLectures, seed: klass.id)
                        .frame(height: 560)
                    ScrollView { detail }.frame(width: 340, height: 560)
                }
            } else {
                ConceptMapView(overview: data, color: color, selected: $selected, withLectures: withLectures, seed: klass.id)
                    .frame(height: 420)
                detail
            }
        }
    }

    // MARK: loading

    private func load() async {
        guard let api = APIClient.shared else { return }
        if let d = try? await api.get("/classes/\(klass.id)/topics", as: ClassTopicsData.self) { data = d }
        if settings == nil { settings = try? await api.get("/claude/settings", as: ClaudeSettings.self) }
    }

    private func start(_ model: String, _ mode: String, retag: Bool) async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            data = try await APIClient.shared?.ok("POST", "/classes/\(klass.id)/topics",
                                                  json: ["model": model, "mode": mode, "retag": retag]).decode(ClassTopicsData.self)
            tagging = false
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't start tagging."
        }
    }

    private func exportObsidian() async {
        error = nil
        do {
            guard let r = try await APIClient.shared?.ok("GET", "/classes/\(klass.id)/obsidian.zip") else { return }
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(klass.name) notes.zip".replacingOccurrences(of: "/", with: "-"))
            try r.data.write(to: url)
            shareFile = SharedFile(url: url)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't export the notes."
        }
    }
}

// MARK: concept map

/// The graph of a class's topics, like Obsidian's graph view (ConceptMap.jsx):
/// bigger, darker dots were stressed more, lines are connections a lecture made,
/// red rings came up for a test. Drag to pan, pinch to zoom, tap a topic to read
/// about it (and light up its neighbors), tap a lecture dot to open it.
struct ConceptMapView: View {
    var overview: ClassTopicsData
    var color: Color
    @Binding var selected: String?
    var withLectures: Bool
    var seed: String
    @EnvironmentObject var router: Router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var graph = TopicGraph(nodes: [], edges: [])
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var pinchStart: CGFloat?
    @State private var dragStart: CGSize?
    @State private var fittedFor: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .topLeading) {
                Canvas { ctx, sz in draw(&ctx, sz) }
                    .contentShape(Rectangle())
                    .gesture(
                        SimultaneousGesture(
                            DragGesture(minimumDistance: 4)
                                .onChanged { v in
                                    if dragStart == nil { dragStart = offset }
                                    offset = CGSize(width: dragStart!.width + v.translation.width, height: dragStart!.height + v.translation.height)
                                }
                                .onEnded { _ in dragStart = nil },
                            MagnifyGesture()
                                .onChanged { v in
                                    if pinchStart == nil { pinchStart = scale }
                                    scale = min(6, max(0.25, pinchStart! * v.magnification))
                                }
                                .onEnded { _ in pinchStart = nil }
                        )
                    )
                    .simultaneousGesture(SpatialTapGesture().onEnded { v in tap(at: v.location, size) })
                    .accessibilityElement()
                    .accessibilityLabel("Concept map of this class's topics. \(overview.topics.prefix(5).map(\.name).joined(separator: ", ")). Use By topic for the full list.")

                Text("Bigger, darker dots were stressed more\(graph.nodes.contains { $0.exam } ? "; red rings came up for a test" : "").\(withLectures ? " Small gray dots are lectures." : "")")
                    .font(.caption2).foregroundStyle(Theme.ink.opacity(0.55))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.surface.opacity(0.88), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(10)
                    .allowsHitTesting(false)

                VStack(spacing: 0) {
                    zoomButton("plus", "Zoom in") { scale = min(6, scale * 1.33) }
                    Divider().overlay(Theme.line)
                    zoomButton("minus", "Zoom out") { scale = max(0.25, scale / 1.33) }
                    Divider().overlay(Theme.line)
                    zoomButton("arrow.up.left.and.arrow.down.right", "Fit everything") { fit(size) }
                }
                .frame(width: 40)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(10)
            }
            .onAppear { rebuild(size) }
            .onChange(of: withLectures) { _, _ in rebuild(size) }
            .onChange(of: overview.topics.map(\.id)) { _, _ in rebuild(size) }
            .onChange(of: size) { _, s in if s != fittedFor { fit(s) } }
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line))
    }

    private func zoomButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button {
            if reduceMotion { action() } else { withAnimation(.snappy) { action() } }
        } label: {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.65))
                .frame(width: 40, height: 40)
        }
        .accessibilityLabel(label)
    }

    private func rebuild(_ size: CGSize) {
        graph = TopicGraph.layout(TopicGraph.build(overview, withLectures: withLectures), seed: seed)
        fit(size)
    }

    /// Scale and center so every dot and every topic's name shows, with room for
    /// the note at the top and the zoom buttons.
    private func fit(_ size: CGSize) {
        guard !graph.nodes.isEmpty, size.width > 0 else { return }
        fittedFor = size
        let side: CGFloat = 12, right: CGFloat = 20, top: CGFloat = 56, bottom: CGFloat = 30
        // Half of each name's width at 11.5 pt (about 6.3 pt a character), or the dot.
        let half = graph.nodes.map { n -> CGFloat in
            n.kind == .topic ? max(n.r + 4, CGFloat(min(n.label.count, 33)) * 3.15) : n.r + 4
        }
        func bounds(_ s: CGFloat) -> (minX: CGFloat, maxX: CGFloat, minY: CGFloat, maxY: CGFloat) {
            var b = (minX: CGFloat.infinity, maxX: -CGFloat.infinity, minY: CGFloat.infinity, maxY: -CGFloat.infinity)
            for (i, n) in graph.nodes.enumerated() {
                b.minX = min(b.minX, n.x * s - half[i]); b.maxX = max(b.maxX, n.x * s + half[i])
                b.minY = min(b.minY, n.y * s - n.r); b.maxY = max(b.maxY, n.y * s + n.r + 18)
            }
            return b
        }
        let availW = max(80, size.width - side * 2 - right), availH = max(80, size.height - top - bottom)
        // The biggest scale (up to 2.2) at which everything fits.
        var lo: CGFloat = 0.05, hi: CGFloat = 2.2
        for _ in 0..<30 {
            let mid = (lo + hi) / 2, b = bounds(mid)
            if b.maxX - b.minX <= availW && b.maxY - b.minY <= availH { lo = mid } else { hi = mid }
        }
        scale = lo
        let b = bounds(lo)
        offset = CGSize(width: side + availW / 2 - size.width / 2 - (b.minX + b.maxX) / 2,
                        height: top + availH / 2 - size.height / 2 - (b.minY + b.maxY) / 2)
    }

    private func screen(_ n: TopicGraph.Node, _ size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2 + offset.width + n.x * scale, y: size.height / 2 + offset.height + n.y * scale)
    }

    private func radius(_ n: TopicGraph.Node) -> CGFloat { n.r * max(0.8, min(1.6, sqrt(scale))) }

    private func tap(at p: CGPoint, _ size: CGSize) {
        let hit = graph.nodes.min { a, b in
            hypot(screen(a, size).x - p.x, screen(a, size).y - p.y) < hypot(screen(b, size).x - p.x, screen(b, size).y - p.y)
        }
        guard let n = hit, hypot(screen(n, size).x - p.x, screen(n, size).y - p.y) < max(22, radius(n) + 8) else {
            selected = nil
            return
        }
        if n.kind == .lecture, let rid = n.recordingId {
            router.push(LectureRoute(id: rid))
        } else {
            selected = n.id
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let lit = selected.map { graph.neighborhood($0) }
        let byId = Dictionary(graph.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for e in graph.edges {
            guard let a = byId[e.source], let b = byId[e.target] else { continue }
            var path = Path()
            path.move(to: screen(a, size))
            path.addLine(to: screen(b, size))
            let on = lit != nil && (e.source == selected || e.target == selected)
            let opacity = on ? 0.85 : lit != nil ? 0.05 : e.lecture ? 0.12 : 0.25
            let width = (on ? 1.6 : 1) * (e.lecture ? 0.8 : min(2.4, 0.9 + Double(e.weight - 1) * 0.5))
            ctx.stroke(path, with: .color(on ? color : Theme.ink.opacity(opacity)),
                       style: StrokeStyle(lineWidth: width, dash: e.lecture ? [3, 3] : []))
        }
        let showAllLabels = scale > 1.25 || graph.nodes.count < 14
        for n in graph.nodes {
            let p = screen(n, size)
            let r = radius(n)
            let dim = lit != nil && !(lit!.contains(n.id))
            var c = ctx
            c.opacity = dim ? 0.18 : 1
            let circle = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            if n.kind == .topic {
                if n.exam {
                    let ring = Path(ellipseIn: CGRect(x: p.x - r - 3.5, y: p.y - r - 3.5, width: (r + 3.5) * 2, height: (r + 3.5) * 2))
                    c.stroke(ring, with: .color(Theme.danger.opacity(0.6)), lineWidth: 1.3)
                }
                c.fill(circle, with: .color(color.opacity(0.35 + Double(n.level) / 100 * 0.65)))
                c.stroke(circle, with: .color(n.id == selected ? Theme.ink : Theme.surface), lineWidth: n.id == selected ? 2 : 1)
            } else {
                c.fill(circle, with: .color(Theme.ink.opacity(0.35)))
            }
            let show = lit.map { $0.contains(n.id) } ?? (n.kind == .topic && (n.level >= 30 || showAllLabels))
            if show {
                let label = n.label.count > 34 ? String(n.label.prefix(32)) + "…" : n.label
                let bold = n.kind == .topic && (n.level >= 60 || n.id == selected)
                let text = Text(label)
                    .font(.system(size: n.kind == .topic ? 11.5 : 9.5, weight: bold ? .semibold : .regular))
                    .foregroundColor(Theme.ink.opacity(n.kind == .topic ? 0.85 : 0.55))
                c.draw(text, at: CGPoint(x: p.x, y: p.y + r + 4), anchor: .top)
            }
        }
    }
}

/// The concept map's nodes and edges, and a force-directed layout like
/// Obsidian's graph view (buildGraph and layoutGraph in lib/topics.js).
struct TopicGraph {
    enum Kind { case topic, lecture }
    struct Node {
        var id: String
        var kind: Kind
        var label: String
        var level: Int = 0
        var exam = false
        var r: CGFloat
        var recordingId: String?
        var x: CGFloat = 0
        var y: CGFloat = 0
    }
    struct Edge {
        var source: String
        var target: String
        var lecture: Bool
        var weight: Int
    }
    var nodes: [Node]
    var edges: [Edge]

    static func build(_ o: ClassTopicsData, withLectures: Bool) -> TopicGraph {
        var nodes = o.topics.map { t in
            Node(id: t.id, kind: .topic, label: t.name, level: t.level, exam: t.exam, r: 5 + sqrt(CGFloat(max(t.level, 4))) * 1.35)
        }
        let ids = Set(nodes.map(\.id))
        var edges = o.links.filter { ids.contains($0.a) && ids.contains($0.b) }
            .map { Edge(source: $0.a, target: $0.b, lecture: false, weight: $0.count) }
        if withLectures {
            for lec in o.lectures {
                let tids = lec.topic_ids.filter { ids.contains($0) }
                guard !tids.isEmpty else { continue }
                nodes.append(Node(id: "lec:\(lec.id)", kind: .lecture, label: lec.title ?? "Lecture", r: 3.5, recordingId: lec.id))
                for t in tids { edges.append(Edge(source: "lec:\(lec.id)", target: t, lecture: true, weight: 1)) }
            }
        }
        return TopicGraph(nodes: nodes, edges: edges)
    }

    /// Linked nodes pull together, every pair pushes apart, and a weak pull keeps
    /// loose topics near the middle. Seeded, so a class's map is the same each time.
    static func layout(_ g: TopicGraph, seed: String, steps: Int = 320) -> TopicGraph {
        var h: UInt32 = 2166136261
        for b in seed.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        func rand() -> CGFloat {
            h = h &+ 0x6d2b79f5
            var t = h
            t = (t ^ (t >> 15)) &* (t | 1)
            t ^= t &+ ((t ^ (t >> 7)) &* (t | 61))
            return CGFloat(t ^ (t >> 14)) / 4294967296
        }
        var nodes = g.nodes
        let n = nodes.count
        var vx = [CGFloat](repeating: 0, count: n), vy = vx
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(max(1, n)) * .pi * 2
            let d = 60 + rand() * 160
            nodes[i].x = cos(a) * d
            nodes[i].y = sin(a) * d
        }
        let index = Dictionary(nodes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let edges = g.edges.compactMap { e -> (Int, Int, Edge)? in
            guard let a = index[e.source], let b = index[e.target] else { return nil }
            return (a, b, e)
        }
        let aspect: CGFloat = 800.0 / 560.0
        for step in 0..<steps {
            let cool = 1 - CGFloat(step) / CGFloat(steps)
            for i in 0..<n {
                for j in (i + 1)..<max(i + 1, n) {
                    var dx = nodes[i].x - nodes[j].x, dy = nodes[i].y - nodes[j].y
                    var d2 = dx * dx + dy * dy
                    if d2 < 0.01 { dx = rand() - 0.5; dy = rand() - 0.5; d2 = dx * dx + dy * dy }
                    let strength = (nodes[i].kind == .lecture || nodes[j].kind == .lecture ? 900 : 2600) / d2
                    let d = sqrt(d2)
                    vx[i] += dx / d * strength; vy[i] += dy / d * strength
                    vx[j] -= dx / d * strength; vy[j] -= dy / d * strength
                }
            }
            for (a, b, e) in edges {
                let dx = nodes[b].x - nodes[a].x, dy = nodes[b].y - nodes[a].y
                let d = max(sqrt(dx * dx + dy * dy), 1)
                let f = (d - (e.lecture ? 55 : 85)) * 0.04 * CGFloat(min(3, e.weight))
                vx[a] += dx / d * f; vy[a] += dy / d * f
                vx[b] -= dx / d * f; vy[b] -= dy / d * f
            }
            for i in 0..<n {
                vx[i] -= nodes[i].x * 0.012
                vy[i] -= nodes[i].y * 0.012 * aspect
                let mx = 30 * cool + 1
                nodes[i].x += max(-mx, min(mx, vx[i] * 0.5))
                nodes[i].y += max(-mx, min(mx, vy[i] * 0.5))
                vx[i] *= 0.55; vy[i] *= 0.55
            }
        }
        return TopicGraph(nodes: nodes, edges: g.edges)
    }

    /// A node and everything one link away.
    func neighborhood(_ id: String) -> Set<String> {
        var out: Set<String> = [id]
        for e in edges {
            if e.source == id { out.insert(e.target) }
            if e.target == id { out.insert(e.source) }
        }
        return out
    }
}

// MARK: an assignment's lecture links

private struct LectureLinksData: Decodable {
    struct Lecture: Decodable, Identifiable {
        var recording_id: String
        var title: String?
        var date: String
        var emphasis: Int?
        var exam: Bool?
        var moments: [TopicMoment]
        var id: String { recording_id }
    }
    struct Topic: Decodable, Identifiable {
        let id: String
        var name: String
        var description: String?
        var source: String
        var lectures: [Lecture]
    }
    struct Recent: Decodable, Identifiable {
        var recording_id: String
        var title: String?
        var date: String
        var topics: [String]
        var id: String { recording_id }
    }
    struct Named: Decodable, Identifiable {
        let id: String
        var name: String
    }
    struct Estimate: Decodable {
        var input_tokens: Int
        var output_tokens: Int
    }
    var topics: [Topic]
    var recent: [Recent]
    var all_topics: [Named]
    var estimate: Estimate?
    var matched: Int?
}

/// "From your lectures": the lecture moments that cover what an assignment is
/// about (LectureLinks.jsx). Hidden when the class has no topics or lectures.
struct LectureLinksCard: View {
    var assignment: Assignment
    @EnvironmentObject var router: Router
    @State private var data: LectureLinksData?
    @State private var settings: ClaudeSettings?
    @State private var busy = false
    @State private var note: String?
    @State private var error: String?

    private static let matchModel = "claude-haiku-5-5"
    private static let source = ["manual": "Added by you", "claude": "Picked by Claude", "match": "Matches the assignment"]

    var body: some View {
        // A placeholder that takes no room (it cancels the page's spacing), so the
        // task has a view to run on before there's anything to show.
        Group {
            if let data, !data.all_topics.isEmpty || !data.recent.isEmpty {
                content(data)
            } else {
                Color.clear.frame(height: 0).padding(.top, -Space.card)
            }
        }
        .task(id: "\(assignment.id)|\(assignment.title)|\(assignment.description ?? "")") { await load() }
    }

    private func content(_ data: LectureLinksData) -> some View {
        let hasTopics = !data.all_topics.isEmpty
        let shownIds = Set(data.topics.map(\.id))
        let addable = data.all_topics.filter { !shownIds.contains($0.id) }
        let haiku = settings?.models.first { $0.id == Self.matchModel }
        let cost = data.estimate.flatMap { e in ClaudeSettings.cost(haiku, mode: "standard", tokensIn: e.input_tokens, tokensOut: e.output_tokens) }
        return VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "From your lectures", symbol: "waveform")
            if data.topics.isEmpty {
                if hasTopics {
                    Text("No topics match this assignment's words yet. Add one, or let Claude pick.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                } else {
                    Text("Tag this class's lectures in the Topics section of its class page to see the moments that cover this.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
                    if !assignment.class_id.isEmpty { let cid = assignment.class_id
                        Button { router.push(NativeRoute.klass(cid)) } label: { Label("Open the class", systemImage: "arrow.right") }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    }
                }
            } else {
                Text("The parts of your lectures that cover this. Tap a time to play from there.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
            }
            if hasTopics {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { linkButtons(addable: addable, cost: cost, haiku: haiku) }
                    VStack(spacing: 10) { linkButtons(addable: addable, cost: cost, haiku: haiku) }
                }
            }
            ForEach(data.topics) { t in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(Self.source[t.source] ?? "").font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
                        Spacer()
                        Button { Task { await drop(t.id) } } label: {
                            Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.ink.opacity(0.45))
                                .frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("Remove \(t.name), not relevant")
                    }
                    if let d = t.description, !d.isEmpty {
                        Text(d).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                    ForEach(t.lectures) { l in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                NavigationLink(value: LectureRoute(id: l.recording_id)) {
                                    Text("\(TopicWords.shortDate(l.date)) · \(l.title ?? "Lecture")")
                                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.8))
                                }
                                EmphasisDots(level: l.emphasis)
                            }
                            if !l.moments.isEmpty {
                                FlowRow(spacing: 6, lineSpacing: 6) {
                                    ForEach(l.moments, id: \.self) { MomentChip(recordingId: l.recording_id, moment: $0) }
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            if !data.recent.isEmpty {
                Divider().overlay(Theme.line)
                FieldLabel("Lectures in the two weeks before it's due")
                ForEach(data.recent) { r in
                    NavigationLink(value: LectureRoute(id: r.recording_id)) {
                        (Text("\(TopicWords.shortDate(r.date)) · \(r.title ?? "Lecture")").fontWeight(.semibold).foregroundColor(Theme.ink.opacity(0.8))
                         + Text(r.topics.isEmpty ? "" : " · \(r.topics.joined(separator: ", "))").foregroundColor(Theme.ink.opacity(0.45)))
                            .font(.subheadline).lineLimit(1)
                    }
                }
            }
            if let note { Text(note).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)) }
            if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
        }
        .card(padding: Space.card)
    }

    @ViewBuilder
    private func linkButtons(addable: [LectureLinksData.Named], cost: Double?, haiku: ClaudeSettings.Model?) -> some View {
        if settings?.has_key == true {
            Button { Task { await match() } } label: {
                HStack(spacing: 6) {
                    if busy { ProgressView() } else { Image(systemName: "sparkles") }
                    Text("Match with Claude\(cost.map { " · \(ClaudeSettings.money($0))" } ?? "")").lineLimit(1)
                }
                .fixedSize()
            }
            .buttonStyle(.ghost(fullWidth: true))
            .disabled(busy)
            .accessibilityHint("Asks \(haiku?.name ?? "Claude") which of the class's topics fit this assignment")
        }
        if !addable.isEmpty {
            Menu {
                ForEach(addable) { t in Button(t.name) { Task { await pick(t.id) } } }
            } label: {
                Label("Add a topic", systemImage: "plus").fixedSize()
            }
            .buttonStyle(.ghost(fullWidth: true))
        }
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        data = try? await api.get("/assignments/\(assignment.id)/lectures", as: LectureLinksData.self)
        if settings == nil { settings = try? await api.get("/claude/settings", as: ClaudeSettings.self) }
    }

    private func call(_ method: String, _ path: String, json: Any? = nil) async -> LectureLinksData? {
        error = nil
        do {
            let r = try await APIClient.shared?.ok(method, path, json: json).decode(LectureLinksData.self)
            if let r { data = r }
            return r
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "That didn't work."
            return nil
        }
    }

    private func pick(_ id: String) async { _ = await call("POST", "/assignments/\(assignment.id)/topics", json: ["topic_id": id]) }
    private func drop(_ id: String) async { _ = await call("DELETE", "/assignments/\(assignment.id)/topics/\(id)") }

    private func match() async {
        busy = true
        note = nil
        defer { busy = false }
        if let r = await call("POST", "/assignments/\(assignment.id)/lectures/match", json: ["model": Self.matchModel]) {
            let n = r.matched ?? 0
            note = n > 0 ? "Claude added \(TopicWords.plural(n, "topic"))." : "Claude didn't find any more topics that fit."
        }
    }
}
