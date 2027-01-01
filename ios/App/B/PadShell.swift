import SwiftUI

/// Which page the iPad shows, picked in the sidebar.
enum PadPlace: Hashable {
    case today, week, day, all, lectures, notes, klass(String), part(String, ClassPart)
    /// Classic's name for it, which links and widgets use.
    var tab: AppModel.Tab { switch self { case .week: .week; case .day: .day; case .lectures: .lectures; case .notes: .notes; default: .home } }
    static let main: [PadPlace] = [.today, .week, .day, .all, .lectures, .notes]
    var title: String { switch self { case .today: "Today"; case .week: "Week"; case .day: "Day"; case .all: "Assignments"; case .lectures: "Lectures"; case .notes: "Notes"; default: "" } }
    var symbol: String { switch self { case .today: "sun.max"; case .week: "calendar"; case .day: "clock"; case .all: "checklist"; case .lectures: "waveform"; default: "note.text" } }
}

@MainActor
final class PadNav: ObservableObject {
    static let shared = PadNav()
    @Published var place = PadPlace.today
    /// The part each class was left on.
    @Published var parts: [String: ClassPart] = [:]
    /// The note open beside the list.
    @Published var note: String? { didSet { if note != nil { hand = nil } } }
    @Published var fresh = false
    /// The handwritten page open there instead.
    @Published var hand: String? { didSet { if let hand { note = nil; if !carrying { visit = hand } } else { full = false } } }
    /// The words searched for to get to it, marked on the page.
    @Published var words = ""
    /// Which page was opened. Stays the same when it goes on as a copy, so the canvas isn't rebuilt while you write.
    private(set) var visit = ""
    private var carrying = false
    func carryOn(in copy: String) { carrying = true; hand = copy; carrying = false }
    /// Which of a lecture's two notes was looked at last, for lectures with both or neither.
    var byHand: Bool { get { UserDefaults.standard.bool(forKey: "b.notes.hand") } set { UserDefaults.standard.set(newValue, forKey: "b.notes.hand") } }
    /// Opens a note beside the list. A lecture opens on whichever of its notes has something in it, or has the words looked for.
    func open(_ n: NoteItem, find: String = "") {
        words = find; fresh = false
        let hands = HandStore.shared, p = n.class_id.flatMap { hands.lecture($0, n.date) }.flatMap { $0.blank ? nil : $0 }
        guard n.kind == "lecture", let c = n.class_id, hands.canWrite else { note = n.id; return }
        var drawn = p != nil && n.written || p == nil && !n.written ? byHand : p != nil
        if !find.isEmpty, let p { let t = (n.name + " " + NoteStore.shared.text(n.id)).localizedCaseInsensitiveContains(find); if t != p.text.localizedCaseInsensitiveContains(find) { drawn = !t } }
        if drawn, let id = hands.forLecture(c, n.date) { hand = id } else { note = n.id }
    }
    /// A page has the whole screen: no sidebar, no list.
    @Published var full = false
    /// The sidebar layout is on screen.
    @Published var on = false

    func go(_ p: PadPlace) {
        Router.shared.popToRoot(p.tab)
        switch p {
        case .part(let id, let part): parts[id] = part
        case .klass(let id): if place != p { parts[id] = parts[id] ?? .overview }
        case .week where place == .week: Router.shared.weekStart = nil
        case .day where place == .day: Router.shared.day = nil
        default: break
        }
        if p != .notes { full = false }
        place = p; AppModel.shared.tab = p.tab
    }
}

/// The Liquid Glass style on iPad: a sidebar like the Mac's, and pages that use the width.
@available(iOS 26.0, *)
struct PadShell: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var recorder: Recorder
    @StateObject private var router = Router.shared
    @ObservedObject private var nav = PadNav.shared
    @State private var recording = false
    @State private var looks = false
    @State private var bar = NavigationSplitViewVisibility.detailOnly
    @State private var now = Date()
    @State private var roomy = false
    /// Classes whose parts show under them.
    @AppStorage("b.side.open") private var unfolded = ""

    var body: some View {
        NavigationSplitView(columnVisibility: $bar) { side.navigationSplitViewColumnWidth(min: 260, ideal: 280, max: 320) } detail: {
            NavigationStack(path: router.path(nav.place.tab)) { root.modifier(GlassPlaces()) }.id(root(of: nav.place))
        }
        .navigationSplitViewStyle(.balanced)
        // Turned sideways there's room for the sidebar, so it comes back; upright, the page gets the width.
        .onGeometryChange(for: Bool.self) { $0.size.width >= 1000 } action: { r in roomy = r; withAnimation(.snappy) { bar = r && !nav.full ? .all : .detailOnly } }
        .overlay(alignment: .bottom) { GlassToast().frame(maxWidth: 560).padding(.bottom, 28) }
        .onAppear { nav.on = true }.onDisappear { nav.on = false }
        .onChange(of: model.tab, initial: true) { _, t in follow(t) }
        .onChange(of: nav.full) { _, f in withAnimation(.snappy) { bar = f || !roomy ? .detailOnly : .all } }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        .modifier(ShellParts(router: router, recording: $recording, looks: $looks))
    }

    @ViewBuilder private var root: some View {
        switch nav.place {
        case .today: GlassToday()
        case .week: PadWeek()
        case .day: PadDay()
        case .all: GlassAll()
        case .lectures: GlassLectures()
        case .notes: PadNotes()
        case .klass(let id), .part(let id, _): GlassClass(id: id)
        }
    }
    /// A class's parts are one page, so going between them keeps it.
    private func root(of p: PadPlace) -> PadPlace { if case .part(let id, _) = p { .klass(id) } else { p } }

    /// Links, widgets and the Action button say where to go in Classic's terms.
    private func follow(_ t: AppModel.Tab) {
        if t == .record { recording = true; model.tab = nav.place.tab; return }
        guard nav.place.tab != t else { return }
        nav.place = switch t { case .week: .week; case .day: .day; case .lectures: .lectures; case .notes: .notes; default: .today }
    }
    private func go(_ p: PadPlace) {
        nav.go(p)
        // Upright, the page you picked needs the width.
        if !roomy { withAnimation(.snappy) { bar = .detailOnly } }
    }

    // MARK: the sidebar

    private var open: Set<String> { Set(unfolded.split(separator: "|").map(String.init)) }
    private func fold(_ id: String) { var s = open; if s.remove(id) == nil { s.insert(id) }; withAnimation(.snappy(duration: 0.25)) { unfolded = s.sorted().joined(separator: "|") } }
    private var chosen: PadPlace {
        switch nav.place { case .klass(let id), .part(let id, _): open.contains(id) ? .part(id, nav.parts[id] ?? .overview) : .klass(id); default: nav.place }
    }
    private var side: some View {
        let left = Dictionary(grouping: store.assignments.filter { !$0.isDone }, by: \.class_id).mapValues(\.count)
        return ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(PadPlace.main, id: \.self) { p in
                    row(p, height: 46) { on in
                        Image(systemName: p.symbol).font(.body.weight(.medium)).foregroundStyle(on ? Ink.onAccent : Ink.accent).frame(width: 34)
                        Text(p.title).fontWeight(on ? .semibold : .medium)
                    }
                }
                if !store.visibleClasses.isEmpty { Text("Classes").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.side).padding(.leading, 12).padding(.top, 20).padding(.bottom, 6).accessibilityAddTraits(.isHeader) }
                ForEach(store.visibleClasses) { k in
                    let out = open.contains(k.id), code = (k.class_number ?? "").trimmingCharacters(in: .whitespaces)
                    row(.klass(k.id), height: 56) { on in
                        GlassTile(klass: k, size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(code.isEmpty ? k.name : code).fontWeight(.semibold)
                            if !code.isEmpty { Text(k.name).font(.footnote).foregroundStyle(on ? Ink.onAccent : Ink.side) }
                        }.lineLimit(1)
                        Spacer(minLength: 34)
                    }
                    .overlay(alignment: .trailing) {
                        Button { fold(k.id) } label: { Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(chosen == .klass(k.id) ? Ink.onAccent : Ink.side).rotationEffect(.degrees(out ? 90 : 0)).frame(width: 46, height: 56).contentShape(.rect) }
                            .buttonStyle(.plain).hoverEffect(.highlight).accessibilityLabel(out ? "Hide the parts of \(k.name)" : "Show the parts of \(k.name)")
                    }
                    if out {
                        ForEach(ClassPart.allCases, id: \.self) { p in
                            row(.part(k.id, p), height: 42) { on in
                                Image(systemName: p.symbol).font(.subheadline.weight(.medium)).foregroundStyle(on ? Ink.onAccent : Ink.accent).frame(width: 26)
                                Text(p.rawValue).font(.subheadline.weight(on ? .semibold : .regular)); Spacer(minLength: 0)
                                if p == .assignments, let n = left[k.id] { Text("\(n)").font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(on ? Ink.onAccent : Ink.side).accessibilityLabel("\(n) left") }
                            }.padding(.leading, 38)
                        }
                    }
                }
            }.padding(.horizontal, 12).padding(.bottom, 8).padding(.top, -6)
        }
        .scrollIndicators(.hidden).dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .safeAreaBar(edge: .bottom, spacing: 0) { foot }.scrollEdgeEffectStyle(.soft, for: .bottom).ignoresSafeArea(.keyboard)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
    }
    private func row<C: View>(_ p: PadPlace, height: CGFloat, @ViewBuilder _ label: (Bool) -> C) -> some View {
        let on = chosen == p
        return Button { go(p) } label: {
            HStack(spacing: 10) { label(on) }.foregroundStyle(on ? Ink.onAccent : Ink.ink).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .background { if on { RoundedRectangle(cornerRadius: 15).fill(Ink.accent) } }.contentShape(.rect(cornerRadius: 15))
        }.buttonStyle(.plain).hoverEffect(.highlight).accessibilityAddTraits(on ? .isSelected : [])
    }
    /// The class meeting now, ready to record, then the semester and settings.
    private var foot: some View {
        let k = Schedule.classMeeting(at: now, in: model.activeClasses)
        return VStack(spacing: 10) {
            if recorder.isActive || k != nil { RecordNow(klass: k, now: now) { recording = true }.frame(height: 58).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20)) }
            HStack(spacing: 10) {
                TermMenu().buttonStyle(.glass).controlSize(.large).foregroundStyle(Ink.ink); Spacer(minLength: 0)
                Button { router.sheet = .settings } label: { Image(systemName: "gearshape").font(.body.weight(.medium)).frame(width: 24, height: 28) }.buttonStyle(.glass).buttonBorderShape(.circle).foregroundStyle(Ink.ink).accessibilityLabel("Settings")
            }
        }.padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 12).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// iPadOS keeps Command-comma for its own Settings page, and two of one shortcut crash the app.
/// Shortcuts for a keyboard, in the iPad's menu bar. Holding Command lists them. Classic adds none.
struct PadCommands: Commands {
    @ObservedObject private var nav = PadNav.shared
    @ObservedObject private var style = Style.shared
    var body: some Commands {
        let on = nav.on && style.glass
        CommandGroup(before: .newItem) {
            if on {
                Button("Add an Assignment") { Router.shared.sheet = .quickAdd }.keyboardShortcut("n")
                Button("Record") { AppModel.shared.tab = .record }.keyboardShortcut("r", modifiers: [.command, .shift])
            }
        }
        CommandGroup(before: .sidebar) {
            if on {
                ForEach(Array(PadPlace.main.enumerated()), id: \.offset) { i, p in Button(p.title) { Router.shared.sheet = nil; nav.go(p) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)"))) }
                Divider()
                Button("Search") { Router.shared.sheet = .search }.keyboardShortcut("k")
                Button("Play or Pause") { LecturePlaying.shared.player?.toggle() }.keyboardShortcut("p")
            }
        }
    }
}

/// Every note on the left, the open one on the right.
@available(iOS 26.0, *)
struct PadNotes: View {
    @ObservedObject private var nav = PadNav.shared
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @EnvironmentObject private var store: Store
    @State private var wide: CGFloat = 1000
    var body: some View {
        HStack(spacing: 0) {
            if !nav.full { GlassNotes().padding(.top, 14).environment(\.bare, true).environment(\.openNote) { nav.fresh = $1; nav.note = $0 }
                .frame(width: wide < 900 ? 300 : 350)
                .background(Ink.sheet, in: .rect(cornerRadius: 26)).clipShape(.rect(cornerRadius: 26)).padding(.leading, 16).padding(.bottom, 12).transition(.move(edge: .leading).combined(with: .opacity)) }
            VStack(spacing: 10) {
                if let l = lecture, !nav.full { kinds(l) }
                if let id = nav.hand, hand.page(id) != nil { HandPane(id: id).id(nav.visit) }
                else if let id = nav.note, notes.notes[id] != nil { NotePage(id: id, fresh: nav.fresh).id(id).environment(\.bare, true) }
                else { ContentUnavailableView { Label("Choose a note", systemImage: "note.text").foregroundStyle(Ink.ink) } }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = $0 }
        .background { GlassBack(klass: store.klass(nav.hand.flatMap { hand.page($0)?.class_id } ?? nav.note.flatMap { notes.notes[$0]?.class_id })) }
        .animation(.snappy, value: nav.full)
        .navigationBarTitleDisplayMode(.inline).toolbar { GlassTop() }
        .onChange(of: notes.loaded, initial: true) { if nav.note == nil, nav.hand == nil, let n = nearest { nav.open(n) } }
    }
    /// What to open first: today's lecture, else the note written last.
    private var nearest: NoteItem? {
        let seen = Set(store.visibleClasses.map(\.id)), all = notes.all.filter { $0.class_id.map(seen.contains) ?? true }
        return (all.first { $0.date == Day.today && $0.kind == "lecture" } ?? all.filter { $0.written && $0.date <= Day.today }.max { $0.date < $1.date })
    }
    /// The class meeting the open note is for.
    private var lecture: (klass: String, date: String)? {
        guard hand.canWrite else { return nil }
        if let p = nav.hand.flatMap({ hand.page($0) }) { return p.kind == "lecture" ? p.class_id.map { ($0, p.date) } : nil }
        if let n = nav.note.flatMap({ notes.notes[$0] }), n.kind == "lecture" { return n.class_id.map { ($0, n.date) } }
        return nil
    }
    private func kinds(_ l: (klass: String, date: String)) -> some View {
        Picker("Kind of note", selection: Binding(get: { nav.hand != nil }, set: { on in
            nav.byHand = on; nav.words = ""
            if on { if let id = hand.forLecture(l.klass, l.date) { nav.hand = id } }
            else if let n = notes.lecture(l.klass, l.date) { nav.fresh = false; nav.note = n.id }
            else { Task { do { nav.note = try await notes.openLecture(l.klass, l.date) } catch { store.say(error.localizedDescription, error: true) } } }
        })) { Text("Typed").tag(false); Text("Handwritten").tag(true) }.pickerStyle(.segmented).frame(maxWidth: 300).padding(.top, 2)
    }
}
