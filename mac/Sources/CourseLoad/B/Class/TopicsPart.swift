import SwiftUI

/// What the class has taught: a list by how much each topic was stressed, and a map of how they connect.
struct TopicsPart: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var desk = ClaudeDesk.shared
    var klass: ClassInfo
    @ObservedObject var data: ClassData
    @AppStorage("b.topics.sort") private var sort = "score"
    @AppStorage("b.topics.lectures") private var withLectures = false
    @State private var find = ""
    @State private var asking = false
    @State private var asked = false
    @State private var narrow = false

    var body: some View {
        Group {
            if let d = data.topics {
                if d.topics.isEmpty { empty(d) } else {
                    HStack(alignment: .top, spacing: 14) {
                        // With little room, an open topic takes the list's place instead of covering the map.
                        if narrow, nav.topic != nil { card(d).frame(width: 300) } else { list(d).frame(width: 300) }
                        map(d)
                    }.frame(maxHeight: .infinity)
                }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 940 } action: { narrow = $0 }
        .task(id: (data.topics?.queued ?? 0) > 0) {
            while (data.topics?.queued ?? 0) > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if let t = try? await APIClient.shared?.ok("POST", "/classes/\(klass.id)/topics/check").decode(ClassTopicsData.self) { data.topics = t }
            }
        }
    }

    private func shown(_ d: ClassTopicsData) -> [ClassTopicsData.Topic] {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased(), l = q.isEmpty ? d.topics : d.topics.filter { $0.name.lowercased().contains(q) || ($0.description ?? "").lowercased().contains(q) }
        switch sort {
        case "az": return l.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case "first": return l.sorted { ($0.first, $1.score) < ($1.first, $0.score) }
        default: return l.sorted { ($0.score, $1.name) > ($1.score, $0.name) }
        }
    }

    private func list(_ d: ClassTopicsData) -> some View {
        let rows = shown(d), i = rows.firstIndex { $0.id == nav.topic }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(TopicWords.plural(d.topics.count, "topic")).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 4)
                Spacer()
                GlassMenu(label: sort == "az" ? "A to Z" : sort == "first" ? "Order taught" : "Most stressed", size: 13, weight: .medium, items: [.init(id: "score", title: "Most stressed", symbol: "flame", on: sort == "score"), .init(id: "first", title: "Order taught", symbol: "calendar", on: sort == "first"), .init(id: "az", title: "A to Z", symbol: "textformat", on: sort == "az")]) { sort = $0 }.fixedSize()
            }
            HStack(spacing: 7) { Image(systemName: "magnifyingglass").foregroundStyle(Ink.quiet); TextField("Find a topic", text: $find, prompt: Text("")).textFieldStyle(.plain).foregroundStyle(Ink.ink).modifier(Hint(text: "Find a topic", empty: find.isEmpty)) }
                .padding(.horizontal, 13).frame(height: 32).background(Ink.ink.opacity(0.06), in: .capsule)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(rows) { t in
                            let on = nav.topic == t.id
                            Button { nav.topic = on ? nil : t.id } label: {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(t.name).font(.body.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(2).multilineTextAlignment(.leading)
                                        Text(t.exam ? "On a test" : TopicWords.levelLabel(t.level)).font(.callout).foregroundStyle(Ink.quiet)
                                    }
                                    Spacer(minLength: 4); Meter(level: t.level, color: klass.color)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 7).background(Ink.row, in: .rect(cornerRadius: 11)).contentShape(.rect)
                            }
                            .buttonStyle(.plain).modifier(Outline(on: on)).id(t.id).accessibilityAddTraits(on ? .isSelected : [])
                        }
                        if rows.isEmpty { Text("Nothing called \u{201C}\(find)\u{201D}").foregroundStyle(Ink.quiet).padding(.vertical, 20) }
                    }
                    .padding(1)
                }
                .scrollIndicators(.never).modifier(EdgeFade())
                .onChange(of: nav.topic, initial: true) { if let t = $1 { withAnimation(.snappy) { proxy.scrollTo(t) } } }
            }
            footer(d)
        }
        .padding(14).frame(maxHeight: .infinity, alignment: .top).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
        .focusable(interactions: .activate).focusEffectDisabled()
        .onKeyPress(.downArrow) { guard !rows.isEmpty else { return .ignored }; nav.topic = rows[min(rows.count - 1, (i ?? -1) + 1)].id; return .handled }
        .onKeyPress(.upArrow) { guard !rows.isEmpty else { return .ignored }; nav.topic = rows[max(0, (i ?? 1) - 1)].id; return .handled }
        .onKeyPress(.escape) { guard nav.topic != nil else { return .ignored }; nav.topic = nil; return .handled }
    }

    @ViewBuilder private func footer(_ d: ClassTopicsData) -> some View {
        if d.queued > 0 { working(d.queued) } else if d.untagged > 0 {
            HStack { Text("\(TopicWords.plural(d.untagged, "new lecture"))").font(.callout).foregroundStyle(Ink.quiet); Spacer(); Button("Find Topics…") { asking = true }.popover(isPresented: $asking, arrowEdge: .top) { ask(d) } }.padding(.leading, 4)
        }
        if let e = d.error, !e.isEmpty, d.queued == 0 { Text(e).font(.callout).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
    }
    private func working(_ n: Int) -> some View {
        HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Claude is finding topics in \(TopicWords.plural(n, "lecture")). You can leave this page.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
    }
    private func map(_ d: ClassTopicsData) -> some View {
        TopicMap(data: d, color: klass.color, seed: klass.id, withLectures: withLectures, picked: Binding(get: { nav.topic }, set: { nav.topic = $0 }), open: { id, t in nav.seek = t; nav.go(.lecture(id)) }) {
            Toggle("Show Lectures", isOn: $withLectures)
            Divider()
            Button("Find All Topics Again…") { asked = true }.disabled(d.queued > 0 || d.transcribed == 0)
            Button("Export for Obsidian…") { export() }
        } card: {
            if !narrow { card(d) }
        }
        .popover(isPresented: $asked, attachmentAnchor: .point(.topTrailing), arrowEdge: .bottom) { ask(d, again: true) }
    }
    @ViewBuilder private func card(_ d: ClassTopicsData) -> some View {
        if let t = d.topics.first(where: { $0.id == nav.topic }) { TopicCard(topic: t, data: d, tests: tests(t), wide: narrow ? 300 : 280) { id in Task { await data.loadTopics(); nav.topic = id } }.id(t.id) }
    }
    /// The next test, if one of this topic's lectures is on it.
    private func tests(_ t: ClassTopicsData.Topic) -> String? {
        let next = (data.study?.exams ?? []).filter { ($0.date ?? $0.due_date) >= Day.today && Store.shared.assignment($0.id)?.isDone != true }.sorted { ($0.date ?? $0.due_date) < ($1.date ?? $1.due_date) }.first
        guard let next, t.lectures.contains(where: { l in (next.default_start.map { l.date >= $0 } ?? true) && (next.default_end.map { l.date < $0 } ?? true) }) else { return nil }
        return next.title
    }

    private func empty(_ d: ClassTopicsData) -> some View {
        Panel(title: "Topics") {
            VStack(alignment: .leading, spacing: 14) {
                Text(d.transcribed > 0 ? "Claude can read this class's transcripts and list what was taught, how much each thing was stressed, and how it all connects." : "Once lectures have transcripts, Claude can list what they taught and how it connects.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                if d.queued > 0 { working(d.queued) } else if d.transcribed > 0 { ClassTopicsAsk(estimate: d.estimate_new ?? d.estimate_all, again: false, cancel: nil) { await start($0, false) } }
                if let e = d.error, !e.isEmpty, d.queued == 0 { Text(e).foregroundStyle(Ink.late) }
            }
            .frame(maxWidth: 560, alignment: .leading).padding(.leading, 4).padding(.bottom, 4)
        }
    }
    private func ask(_ d: ClassTopicsData, again: Bool = false) -> some View {
        ClassTopicsAsk(estimate: again ? d.estimate_all : d.estimate_new, again: again, cancel: { asking = false; asked = false }) { await start($0, again) }
            .buttonStyle(ClearGlass()).padding(22).frame(width: 460).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
    }
    private func start(_ c: ClaudeChoice, _ again: Bool) async {
        do { data.topics = try await APIClient.shared?.ok("POST", "/classes/\(klass.id)/topics", json: ["model": c.model, "mode": c.mode, "retag": again]).decode(ClassTopicsData.self); asking = false; asked = false } catch { Store.shared.say(error.localizedDescription, error: true) }
    }
    private func export() {
        let s = NSSavePanel(); s.nameFieldStringValue = klass.name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -") + " topics.zip"
        guard s.runModal() == .OK, let u = s.url else { return }
        Task { do { if let r = try await APIClient.shared?.ok("GET", "/classes/\(klass.id)/obsidian.zip") { try r.data.write(to: u); Store.shared.say("Saved \(u.lastPathComponent). It holds linked notes, one for each lecture and topic.") } } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}

/// Finding topics in many lectures at once: how many, which model, and the price for all of them.
struct ClassTopicsAsk: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var estimate: ClassTopicsData.Estimate?, again: Bool
    var cancel: (() -> Void)?
    var send: (ClaudeChoice) async -> Void
    @State private var choice: ClaudeChoice?
    @State private var busy = false
    var body: some View {
        let e = estimate, n = e?.count ?? 1, price = e.flatMap { desk.price(choice, $0.input_tokens, $0.output_tokens, count: n) }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(again ? "Find all topics again?" : "Find topics in \(TopicWords.plural(n, "lecture"))").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
                Text(again ? "This replaces the topics found in \(TopicWords.plural(n, "lecture"))." : "Topics keep their names from lecture to lecture, so later lectures add to the same ones.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
            }
            ClaudeNotice()
            if let e {
                ModelTable(choice: $choice, tokensIn: e.input_tokens, tokensOut: e.output_tokens, count: n)
                HStack {
                    Text("Prices are estimates\(n > 1 ? ", for all \(n)" : "").").font(.callout).foregroundStyle(Ink.quiet)
                    Spacer()
                    if let cancel { Button("Cancel", action: cancel).keyboardShortcut(.cancelAction) }
                    Button { guard let c = choice, !busy else { return }; busy = true; Task { await send(c); busy = false } } label: { MainLabel(busy ? "Sending" : "Find Topics\(price.map { ", about \($0)" } ?? "")") }
                        .buttonStyle(.glassProminent).disabled(busy || choice == nil || desk.settings?.has_key != true)
                }.controlSize(.large)
            } else { Text("There's nothing new to look through.").foregroundStyle(Ink.quiet) }
        }
        .onChange(of: desk.usual, initial: true) { if choice == nil { choice = $1 } }
    }
}

/// A topic: what it is, what it connects to, and every moment that covers it.
private struct TopicCard: View {
    @Environment(Navigator.self) private var nav
    var topic: ClassTopicsData.Topic, data: ClassTopicsData, tests: String?, wide: CGFloat, renamed: (String) -> Void
    @State private var tall: CGFloat = 300
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        let byId = Dictionary(data.topics.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let near = data.links.compactMap { l -> (ClassTopicsData.Topic, String)? in guard l.a == topic.id || l.b == topic.id, let o = byId[l.a == topic.id ? l.b : l.a] else { return nil }; return (o, l.how ?? "") }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(topic.name).font(.system(size: 19, weight: .bold)).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                Button("Close", systemImage: "xmark") { nav.topic = nil }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Close (Escape)")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if let d = topic.description, !d.isEmpty { Text(d).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                    Text("\(TopicWords.plural(topic.lectures.count, "lecture")), about \(TopicWords.plural(max(1, Int(topic.minutes.rounded())), "minute"))." + (tests.map { " On \($0)." } ?? "") + (topic.exam ? " Said to be on a test." : "")).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                    ForEach(topic.lectures) { l in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) { Text(l.title ?? "Lecture").fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true); Text(TopicWords.emphasisLabel(l.emphasis) + ", " + Day.format(l.date, "MMMd")).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1) }
                                Spacer(minLength: 4)
                                Button(l.moments.first.map { timestamp($0.t) } ?? "Open", systemImage: "play.fill") { open(l, l.moments.first?.t) }.monospacedDigit().fixedSize().help(l.moments.first?.note ?? "Open this lecture")
                            }
                            ForEach(l.moments.dropFirst().prefix(4), id: \.self) { m in
                                Button { open(l, m.t) } label: { HStack(alignment: .firstTextBaseline, spacing: 8) { Text(timestamp(m.t)).monospacedDigit().foregroundStyle(Ink.accent); Text(m.note ?? "").foregroundStyle(Ink.quiet).multilineTextAlignment(.leading).lineLimit(2) }.font(.callout).contentShape(.rect) }.buttonStyle(.plain).pointerStyle(.link)
                            }
                        }
                    }
                    if !near.isEmpty {
                        Text("Connects to").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.top, 2)
                        ForEach(near, id: \.0.id) { o, how in
                            Button { nav.topic = o.id } label: { VStack(alignment: .leading, spacing: 1) { Text(o.name).font(.body.weight(.medium)).foregroundStyle(Ink.ink); if !how.isEmpty { Text(how).font(.callout).foregroundStyle(Ink.quiet).multilineTextAlignment(.leading) } }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).padding(.vertical, 4).contentShape(.rect) }
                                .buttonStyle(.plain).modifier(Outline(radius: 8)).padding(.horizontal, -8)
                        }
                    }
                }
                .padding(.horizontal, 8).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }
            .scrollIndicators(.never).modifier(EdgeFade(depth: 24)).frame(maxHeight: tall).padding(.horizontal, -8)
            Button("Rename or Merge…") { name = topic.name; naming = true }
        }
        .padding(18).frame(width: wide).background(Color(0xFFFFFF, 0x1F2130).opacity(0.6), in: .rect(cornerRadius: 20)).glassEffect(.regular, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .contain).accessibilityLabel(topic.name)
        .alert("Rename or merge", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Save") { save() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Type another topic's name to merge the two into one.") }
    }
    private func open(_ l: ClassTopicsData.Lecture, _ t: Double?) { nav.seek = t; nav.go(.lecture(l.recording_id)) }
    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces); guard !n.isEmpty, n != topic.name else { return }
        Task { do { if let r = try await APIClient.shared?.ok("PATCH", "/topics/\(topic.id)", json: ["name": n]) { if r.dict["merged"] as? Bool == true { Store.shared.say("Merged into \(n).") }; renamed(r.dict["id"] as? String ?? topic.id) } } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}
