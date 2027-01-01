import SwiftUI

/// The Liquid Glass style on iPhone: Apple's own tab bar, with Add in the middle.
@available(iOS 26.0, *)
struct GlassShell: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recorder: Recorder
    @StateObject private var router = Router.shared
    @State private var recording = false
    @State private var looks = false
    /// The Week page shows its hours instead of its list.
    @AppStorage("b.week.timeline") private var timeline = false
    private enum Spot: Hashable { case today, week, add, lectures, notes }
    @State private var spot = Spot.today

    var body: some View {
        TabView(selection: Binding(get: { spot }, set: pick)) {
            Tab("Today", systemImage: "sun.max", value: Spot.today) { stack(.home) { GlassToday() } }
            Tab("Week", systemImage: "calendar", value: Spot.week) { stack(.week) { GlassWeek() } }
            Tab("Add", systemImage: "plus.circle.fill", value: Spot.add) { Color.clear }
            Tab("Lectures", systemImage: "waveform", value: Spot.lectures) { stack(.lectures) { GlassLectures() } }
            Tab("Notes", systemImage: "note.text", value: Spot.notes) { stack(.notes) { GlassNotes().toolbar { GlassTop() } } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .modifier(RecordStrip(open: { recording = true }))
        .overlay(alignment: .bottom) { GlassToast().padding(.bottom, 128) }
        .onChange(of: model.tab, initial: true) { _, t in follow(t) }
        .modifier(ShellParts(router: router, recording: $recording, looks: $looks))
    }

    /// Add opens its sheet and leaves you where you are. Tapping the tab you're on goes back to its first page.
    private func pick(_ s: Spot) {
        switch s {
        case .add: router.sheet = .quickAdd
        case spot: router.popToRoot(model.tab)
        case .today: model.tab = .home
        case .week: model.tab = .week
        case .lectures: model.tab = .lectures
        case .notes: model.tab = .notes
        }
    }
    /// Links, widgets and the Action button say where to go in Classic's terms.
    private func follow(_ t: AppModel.Tab) {
        switch t {
        case .home: spot = .today
        case .week: spot = .week
        case .day:
            timeline = !router.dayAsList; router.dayAsList = false
            // No day means today. Week keeps its own day, so it has to be told.
            let d = router.day ?? Day.today
            router.day = d; router.weekStart = Day.weekStart(d); model.tab = .week
        case .record: recording = true; model.tab = [.today: .home, .week: .week, .lectures: .lectures, .notes: .notes][spot] ?? .home
        case .lectures: spot = .lectures
        case .notes: spot = .notes
        }
    }
    private func stack<C: View>(_ tab: AppModel.Tab, @ViewBuilder _ root: () -> C) -> some View {
        NavigationStack(path: router.path(tab)) {
            root().modifier(GlassPlaces())
        }
    }
}
enum GlassRoute: Hashable { case all }

/// The iPhone's tabs, or the iPad's sidebar. An iPad window too narrow for a sidebar uses the iPhone's layout.
@available(iOS 26.0, *)
struct GlassHome: View {
    @Environment(\.horizontalSizeClass) private var wide
    var body: some View { if Device.isPad, wide == .regular { PadShell().environment(\.pad, true) } else { GlassShell() } }
}
/// A sheet with room for a whole page, on iPad.
private struct PageSheet: ViewModifier { func body(content: Content) -> some View { if Device.isPad { content.presentationSizing(.page) } else { content } } }

/// Keeps a form to a comfortable width in the middle of an iPad, with its background still edge to edge.
struct Column: ViewModifier {
    var width: CGFloat
    @State private var side: CGFloat = 0
    func body(content: Content) -> some View {
        content.safeAreaPadding(.horizontal, side).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { side = Device.isPad ? max(0, ($0 - width) / 2) : 0 }
    }
}

/// The sheets, messages and links both layouts share.
@available(iOS 26.0, *)
struct ShellParts: ViewModifier {
    @ObservedObject var router: Router
    @Binding var recording: Bool
    @Binding var looks: Bool
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recorder: Recorder
    func body(content: Content) -> some View {
        content
        .modifier(Cheers())
        .onChange(of: recorder.isActive) { _, on in if on { recording = true } }
        // "Open it" after a recording goes to the lecture, behind this screen.
        .onChange(of: router.paths) { recording = false }
        .onChange(of: router.sheet) { _, s in if s == .recordings { router.sheet = nil; model.tab = .lectures } }
        .fullScreenCover(isPresented: Binding(get: { recording || (model.darkRoom && recorder.isActive) }, set: { if !$0 { recording = false; model.darkRoom = false } })) {
            if model.darkRoom, recorder.isActive { DarkRoomView() } else if recorder.isActive { GlassRecording { recording = false } } else {
                NavigationStack { RecordView().modifier(Column(width: 640)).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "chevron.down") { recording = false } } } }.tint(Theme.accent)
            }
        }
        .sheet(isPresented: $looks) { GlassLooks() }
        .sheet(item: Binding(get: { router.sheet == .recordings ? nil : router.sheet }, set: { router.sheet = $0 })) { s in
            Group {
                switch s {
                case .settings: SettingsScreen().modifier(PageSheet())
                case .search: GlassSearch().modifier(PageSheet())
                case .quickAdd: QuickAddSheet()
                case .semester: SemesterSetupSheet().modifier(PageSheet())
                case .recordings: EmptyView()
                }
            }.tint(Theme.accent).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .sheet(item: router.quickViewItem) { AssignmentQuickView(id: $0.id).tint(Theme.accent).dynamicTypeSize(...DynamicTypeSize.accessibility1) }
        .onChange(of: Look.shared.palette) { Style.shared.paint() }
        .modifier(WidgetShare())
        .environment(\.openURL, OpenURLAction { InAppLinks.result($0) })
        .environment(\.openLooks, { looks = true }).environment(\.openRecorder, { recording = true })
        .environmentObject(router)
        // Text grows well past the usual sizes; past this, rows on a phone stop fitting.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

extension EnvironmentValues {
    @Entry var openLooks: () -> Void = {}
    @Entry var openRecorder: () -> Void = {}
    /// The iPad's layout: a sidebar, and pages wide enough for two columns.
    @Entry var pad = false
    /// Part of a page that already has a background, so it draws none.
    @Entry var bare = false
    /// On the iPad's Notes page, a note opens beside the list instead of over it. True for a new one.
    @Entry var openNote: ((String, Bool) -> Void)?
}

/// Every page a link or a row can open.
@available(iOS 26.0, *)
struct GlassPlaces: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: GlassRoute.self) { switch $0 { case .all: GlassAll() } }
            .navigationDestination(for: NativeRoute.self) { $0.destination.modifier(Dressed()) }
            .navigationDestination(for: LectureRoute.self) { RecordingPage(id: $0.id, at: $0.at).modifier(Dressed()) }
            .navigationDestination(for: StudyGuideRoute.self) { StudyGuidePage(examId: $0.examId).modifier(Dressed()) }
            .navigationDestination(for: MissedLectureRoute.self) { MissedLecturePage(route: $0).modifier(Dressed()) }
    }
}

/// A page Classic has too, drawn with this style's colors, buttons and cards. A new palette redraws it.
struct Dressed: ViewModifier {
    func body(content: Content) -> some View { content.id(Look.shared.palette.id) }
}

/// The strip over the tab bar: what's recording, or the class that's meeting now.
@available(iOS 26.0, *)
private struct RecordStrip: ViewModifier {
    var open: () -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recorder: Recorder
    @ObservedObject private var lecture = LecturePlaying.shared
    @State private var now = Date()
    func body(content: Content) -> some View {
        let klass = Schedule.classMeeting(at: now, in: model.activeClasses)
        Group {
            if #available(iOS 26.1, *) { content.tabViewBottomAccessory(isEnabled: recorder.isActive || klass != nil || lecture.player != nil) { over(klass) } }
            // The first iOS 26 can't hide the strip, so there it always offers to record.
            else { content.tabViewBottomAccessory { over(klass) } }
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
    }
    @ViewBuilder private func over(_ k: ClassInfo?) -> some View {
        if !recorder.isActive, let p = lecture.player { PlayerStrip(player: p, lecture: lecture) } else { strip(k) }
    }
    private func strip(_ k: ClassInfo?) -> some View { RecordNow(klass: k, now: now, open: open) }
}

/// What's recording, or the class meeting now and a way to record it.
@available(iOS 26.0, *)
struct RecordNow: View {
    var klass: ClassInfo?
    var now: Date
    var open: () -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var recorder: Recorder
    var body: some View {
        let k = klass
        Button {
            if !recorder.isActive { model.recordClass = k?.id }
            open()
        } label: {
            HStack(spacing: 10) {
                if recorder.isActive {
                    Image(systemName: recorder.state == .recording ? "record.circle.fill" : "pause.circle.fill").foregroundStyle(Ink.late).symbolEffect(.pulse, isActive: recorder.state == .recording)
                    Text(recorder.state == .recording ? "Recording" : "Paused").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink)
                    Spacer()
                    Text(Clock.format(recorder.elapsed)).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.ink)
                } else {
                    if let k { Circle().fill(Ink.tint(k.color)).frame(width: 10, height: 10) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(k?.name ?? "Record a lecture").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1)
                        if let k { Text(k.start_time.flatMap(Schedule.minutes).map { $0 > Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now) } == true ? "Starts at " + (Day.time(k.start_time) ?? "") : "Now, until " + (Day.time(k.end_time) ?? "")).font(.caption).foregroundStyle(Ink.quiet).lineLimit(1) }
                    }
                    Spacer()
                    Label("Record", systemImage: "mic.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge).padding(.horizontal, 18).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The top bar on the main pages: which semester, search and record.
@available(iOS 26.0, *)
struct GlassTop: ToolbarContent {
    @EnvironmentObject private var recorder: Recorder
    @Environment(\.pad) private var pad
    @Environment(\.openRecorder) private var openRecorder
    var body: some ToolbarContent {
        // The iPad keeps the semester and settings at the foot of its sidebar.
        if !pad { ToolbarItem(placement: .topBarLeading) { TermMenu() } }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Search", systemImage: "magnifyingglass") { Router.shared.sheet = .search }
            if pad, recorder.isActive { Button(action: openRecorder) { Label(Clock.format(recorder.elapsed), systemImage: "record.circle.fill").labelStyle(.titleAndIcon).monospacedDigit().foregroundStyle(Ink.late) }.accessibilityLabel("Recording. Opens the recorder") }
            else { Button("Record", systemImage: "mic", action: openRecorder) }
            if pad { Button("Add", systemImage: "plus") { Router.shared.sheet = .quickAdd } }
        }
    }
}

/// Which semester to show, colors and settings.
@available(iOS 26.0, *)
struct TermMenu: View {
    @EnvironmentObject private var store: Store
    @Environment(\.openLooks) private var openLooks
    var body: some View {
        Menu {
            Picker("Show", selection: $store.semesterFilter) {
                Text("Current Classes").tag("current"); Text("All Classes").tag("all"); Text("Archived").tag("archived")
                ForEach(store.termNames, id: \.self) { Text($0).tag("term:\($0)") }
            }
            Divider()
            Button("Colors and Background", systemImage: "paintpalette", action: openLooks)
            Button("Settings", systemImage: "gearshape") { Router.shared.sheet = .settings }
        } label: { Text(name).fontWeight(.medium).padding(.horizontal, 4) }
        .accessibilityLabel("\(name). Semester and settings")
    }
    private var name: String {
        let f = store.semesterFilter
        if f.hasPrefix("term:") { return String(f.dropFirst(5)) }
        if f == "all" { return "All Classes" }; if f == "archived" { return "Archived" }
        let t = Day.today
        return store.terms.first { ($0.start_date ?? "9999") <= t && ($0.lastDay ?? "") >= t }?.name ?? "Current Classes"
    }
}

/// Short messages, on glass above the tab bar.
@available(iOS 26.0, *)
struct GlassToast: View {
    @EnvironmentObject private var store: Store
    var body: some View {
        ZStack {
            if let n = store.notice {
                HStack(spacing: 10) {
                    Image(systemName: n.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(n.isError ? Ink.late : Ink.accent)
                    Text(n.text).font(.subheadline.weight(.medium)).foregroundStyle(Ink.ink).lineLimit(3)
                    if let act = n.action { Button(act.label) { store.notice = nil; act.run() }.font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent).frame(minHeight: 32) }
                }
                .padding(.horizontal, 18).padding(.vertical, 11).background(Ink.under, in: .rect(cornerRadius: 24)).glassEffect(.regular, in: .rect(cornerRadius: 24)).padding(.horizontal, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity)).onTapGesture { store.notice = nil }
                .task(id: n.id) { try? await Task.sleep(for: .seconds(n.action != nil ? 7 : n.isError ? 5 : 3)); if store.notice?.id == n.id { store.notice = nil } }
            }
        }
        .animation(.spring(duration: 0.35), value: store.notice)
    }
}
