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

/// The concept map: a dot for each topic, bigger the more it was stressed, joined where they connect.
private struct TopicMap<M: View, C: View>: View {
    var data: ClassTopicsData, color: String?, seed: String, withLectures: Bool
    @Binding var picked: String?
    var open: (String, Double?) -> Void
    @ViewBuilder var menu: M
    @ViewBuilder var card: C
    @State private var graph: TopicGraph?
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var at = CGSize.zero
    @State private var pull = CGSize.zero
    @State private var over: String?
    @State private var size = CGSize.zero

    /// What the map was drawn from, so it's only worked out again when that changes.
    private var version: String { "\(data.topics.map { $0.id + "\($0.level)" }.joined())|\(data.links.count)|\(withLectures)" }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.clear.contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 3).onChanged { pull = $0.translation }.onEnded { at.width += $0.translation.width; at.height += $0.translation.height; pull = .zero })
                .onTapGesture { picked = nil }
            if let graph { drawing(graph) }
            VStack(alignment: .trailing, spacing: 12) {
                HStack(spacing: 8) {
                    RoundButton("Zoom Out", "minus") { step(1 / 1.3) }
                    RoundButton("Zoom In", "plus") { step(1.3) }
                    RoundMenu(name: "Topic options") { Button("Fit the Map") { withAnimation(.snappy) { zoom = 1; at = .zero } }; menu }
                }
                card
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .simultaneousGesture(MagnifyGesture().onChanged { pinch = $0.magnification }.onEnded { zoom = min(4, max(0.4, zoom * $0.magnification)); pinch = 1 })
        .background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }.clipShape(.rect(cornerRadius: 18))
        .task(id: version) { let d = data, s = seed, w = withLectures; let g = await Task.detached { TopicGraph.layout(.build(d, withLectures: w), seed: s) }.value; withAnimation(.smooth) { graph = g } }
        .accessibilityElement(children: .contain).accessibilityLabel("Concept map")
    }
    private func step(_ k: CGFloat) { withAnimation(.snappy) { zoom = min(4, max(0.4, zoom * k)) } }

    private func drawing(_ g: TopicGraph) -> some View {
        let xs = g.nodes.map(\.x), ys = g.nodes.map(\.y), lo = CGPoint(x: xs.min() ?? 0, y: ys.min() ?? 0), hi = CGPoint(x: xs.max() ?? 0, y: ys.max() ?? 0)
        // The map keeps clear of the card's side, whether or not a topic is open, so it never jumps.
        let room = CGSize(width: max(120, size.width - (size.width > 620 ? 300 : 0) - 130), height: max(120, size.height - 130))
        let fit = min(2.4, room.width / max(1, hi.x - lo.x), room.height / max(1, hi.y - lo.y)), k = fit * zoom * pinch
        let mid = CGPoint(x: room.width / 2 + 65, y: size.height / 2)
        let place = { (n: TopicGraph.Node) in CGPoint(x: mid.x + (n.x - (lo.x + hi.x) / 2) * k + at.width + pull.width, y: mid.y + (n.y - (lo.y + hi.y) / 2) * k + at.height + pull.height) }
        let where_ = Dictionary(g.nodes.map { ($0.id, place($0)) }, uniquingKeysWith: { a, _ in a }), focus = over ?? picked, near = focus.map { g.neighborhood($0) }
        return ZStack {
            Canvas { c, _ in
                for e in g.edges {
                    guard let a = where_[e.source], let b = where_[e.target] else { continue }
                    let lit = focus != nil && (e.source == focus || e.target == focus)
                    var p = Path(); p.move(to: a); p.addLine(to: b)
                    c.stroke(p, with: .color(lit ? Ink.accent.opacity(0.75) : Ink.ink.opacity(near == nil ? 0.17 : 0.08)), lineWidth: lit ? 2 : e.lecture ? 0.8 : 1.3)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            ForEach(g.nodes, id: \.id) { n in
                let r = n.kind == .lecture ? 9 : (n.r * 1.7).rounded(), on = n.id == picked, dim = near.map { !$0.contains(n.id) } ?? false
                Circle().fill(n.kind == .lecture ? Ink.quiet.opacity(0.7) : Ink.tint(color).opacity(0.4 + Double(n.level) / 100 * 0.6)).frame(width: r, height: r)
                    .overlay { if on { Circle().strokeBorder(Ink.accent, lineWidth: 3).padding(-6) } else if over == n.id { Circle().strokeBorder(Ink.accent.opacity(0.5), lineWidth: 2).padding(-5) } }
                    .overlay(alignment: .top) { Text(n.label).font(.system(size: n.kind == .lecture ? 11 : 12, weight: on ? .bold : .medium)).foregroundStyle(n.kind == .lecture ? Ink.quiet : Ink.ink).multilineTextAlignment(.center).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 5).background(Color(0xF4F5FC, 0x1F2233).opacity(0.82), in: .rect(cornerRadius: 6)).frame(width: 130).offset(y: r + (on ? 9 : 4)) }
                    .padding(8).contentShape(.circle).opacity(dim ? 0.4 : 1)
                    .onHover { over = $0 ? n.id : over == n.id ? nil : over }.pointerStyle(.link)
                    .onTapGesture { if let r = n.recordingId { open(r, nil) } else { picked = on ? nil : n.id } }
                    .position(where_[n.id]!)
                    .accessibilityElement().accessibilityLabel(n.label).accessibilityValue(n.kind == .lecture ? "Lecture" : TopicWords.levelLabel(n.level)).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { if let r = n.recordingId { open(r, nil) } else { picked = n.id } }
            }
        }
        .animation(.easeOut(duration: 0.15), value: over).animation(.easeOut(duration: 0.2), value: picked)
    }
}
