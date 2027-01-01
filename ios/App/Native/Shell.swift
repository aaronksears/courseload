import SwiftUI

/// Where the app is: the tab, each tab's stack of pushed screens, and the sheets
/// the top bar and the + button open.
@MainActor
final class Router: ObservableObject {
    static let shared = Router()

    @Published var paths: [AppModel.Tab: NavigationPath] = [:]
    @Published var sheet: Sheet?
    /// The week the Week tab shows (its Sunday); nil = this week.
    @Published var weekStart: String?
    /// The day the Day tab shows; nil = today.
    @Published var day: String?
    /// The next day opened on iPhone shows its list, not its hours (the Today widget asks for this).
    @Published var dayAsList = false

    enum Sheet: String, Identifiable {
        case recordings, settings, search, quickAdd, semester
        var id: String { rawValue }
    }

    func path(_ tab: AppModel.Tab) -> Binding<NavigationPath> {
        Binding(get: { self.paths[tab] ?? NavigationPath() }, set: { self.paths[tab] = $0 })
    }

    func push<R: Hashable>(_ route: R, on tab: AppModel.Tab? = nil) {
        let t = tab ?? AppModel.shared.tab
        var p = paths[t] ?? NavigationPath()
        p.append(route)
        paths[t] = p
    }

    func popToRoot(_ tab: AppModel.Tab) { paths[tab] = NavigationPath() }

    /// The class whose page is showing, so quick add can start in it.
    var classOnScreen: String?

    /// The assignment whose details sheet is open.
    @Published var quickView: String?

    /// Opens an assignment's details sheet from anywhere.
    func openAssignment(_ id: String) { quickView = id }

    var quickViewItem: Binding<IdentifiedString?> {
        Binding(get: { self.quickView.map(IdentifiedString.init) }, set: { self.quickView = $0?.id })
    }
}

/// The app once you're signed in: the four tabs, the dock at the bottom and the
/// toast above it. Matches the web app's touch layout (frontend/src/touch/TouchShell.jsx).
struct NativeShell: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @EnvironmentObject var recorder: Recorder
    @StateObject private var router = Router.shared

    var body: some View {
        ZStack {
            // Every tab stays alive, so switching back keeps your place and scroll.
            ForEach([AppModel.Tab.home, .week, .day, .record], id: \.self) { tab in
                let on = model.tab == tab
                tabContent(tab)
                    .opacity(on ? 1 : 0)
                    .allowsHitTesting(on)
                    .accessibilityHidden(!on)
            }
        }
        // An overlay, with room kept under each screen (dockSpace), because a
        // NavigationStack doesn't pass an outer inset on to the screens it pushes.
        .overlay(alignment: .bottom) {
            // It stays at the bottom while typing; the keyboard covers it.
            TabDock(selection: $model.tab) { router.sheet = .quickAdd }
                .dynamicTypeSize(...Space.controlTextCap)
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .overlay(alignment: .bottom) { ToastHost().padding(.bottom, 96) }
        // A recording started from the Action button, Siri or a widget shows the recorder.
        .onChange(of: recorder.isActive) { _, active in if active { model.tab = .record } }
        .onAppear { if recorder.isActive { model.tab = .record } }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .recordings: RecordingsSheet().presentationSizing(.page)
            case .settings: SettingsScreen().presentationSizing(.page)
            case .search: SearchSheet().presentationSizing(.page)
            case .quickAdd: QuickAddSheet()
            case .semester: SemesterSetupSheet().presentationSizing(.page)
            }
        }
        .sheet(item: router.quickViewItem) { AssignmentQuickView(id: $0.id) }
        // Links to your CourseLoad server open screens here, not the website.
        .environment(\.openURL, OpenURLAction { InAppLinks.result($0) })
        // Outside the sheets, so what they show can reach the router too.
        .environmentObject(router)
    }

    @ViewBuilder private func tabContent(_ tab: AppModel.Tab) -> some View {
        switch tab {
        default:
            NavigationStack(path: router.path(tab)) {
                Group {
                    switch tab {
                    case .home: HomeScreen()
                    case .week: WeekScreen()
                    case .day: DayScreen()
                    case .record: RecordView()
                    // Tabs of their own only in the Liquid Glass style (App/B).
                    case .lectures, .notes: EmptyView()
                    }
                }
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) { TopBar().dynamicTypeSize(...Space.controlTextCap) }
                .dockSpace()
                .navigationDestination(for: NativeRoute.self) { $0.destination.dockSpace() }
                .navigationDestination(for: LectureRoute.self) { RecordingPage(id: $0.id, at: $0.at) }
                .navigationDestination(for: StudyGuideRoute.self) { StudyGuidePage(examId: $0.examId) }
                .navigationDestination(for: MissedLectureRoute.self) { MissedLecturePage(route: $0) }
            }
        }
    }
}

/// Screens pushed onto a tab. Later steps fill these in.
enum NativeRoute: Hashable {
    case assignment(String)
    case klass(String)
    case notes
    case note(String)
    case newNote(String)
    case hand(String)

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .assignment(let id):
            if #available(iOS 26.0, *), PaletteStore.isGlass { GlassWorkPage(id: id) } else { AssignmentPage(id: id) }
        case .klass(let id):
            if #available(iOS 26.0, *), PaletteStore.isGlass { GlassClass(id: id) } else { ClassPage(id: id) }
        case .notes: if #available(iOS 26.0, *), PaletteStore.isGlass { GlassNotes() } else { NotesPage() }
        case .note(let id): NotePage(id: id).id(id)
        case .newNote(let id): NotePage(id: id, fresh: true).id(id)
        case .hand(let id): if #available(iOS 26.0, *), HandStore.shared.canWrite { HandPane(id: id, alone: true).id(id).background { GlassBack() } } else { HandReader(id: id).id(id) }
        }
    }
}

// MARK: top bar

/// The slim bar at the top of each tab (TopBar in TouchShell.jsx): the logo on the
/// left, and a pill with search, recordings, the semester picker and settings.
struct TopBar: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                AppMark(size: 32)
                Text("CourseLoad").displayFont(25, relativeTo: .title2).foregroundStyle(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            .layoutPriority(1)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                barButton("magnifyingglass", "Search") { router.sheet = .search }
                barButton("waveform", "Recordings") { router.sheet = .recordings }
                barButton("square.and.pencil", "Notes") { router.push(NativeRoute.notes) }
                SemesterMenu()
                barButton("gearshape", "Settings") { router.sheet = .settings }
            }
            .padding(2)
            .background(Theme.wash.opacity(0.7), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line))
        }
        .padding(.horizontal, 16)
        .frame(height: 56)
        .background(Theme.paper.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) {
            if store.offline {
                OfflineBanner().offset(y: 30)
            }
        }
    }

    private func barButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.65))
                .frame(width: 34, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}

/// A small note under the top bar while the server can't be reached.
struct OfflineBanner: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Button { Task { await store.load() } } label: {
            Label("Offline · showing what's saved on this \(Device.name)", systemImage: "icloud.slash")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.ink.opacity(0.75))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .controlShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Double-tap to try again")
    }
}

/// Which semester every screen shows (SemesterFilter.jsx).
struct SemesterMenu: View {
    @EnvironmentObject var store: Store
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// An iPad has room for the whole name.
    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        Menu {
            Picker("Show", selection: $store.semesterFilter) {
                Text("Current classes").tag("current")
                Text("All classes").tag("all")
                Text("Archived").tag("archived")
            }
            if !store.termNames.isEmpty {
                Picker("Term", selection: $store.semesterFilter) {
                    ForEach(store.termNames, id: \.self) { Text($0).tag("term:\($0)") }
                }
            }
        } label: {
            HStack(spacing: 4) {
                if wide || code == nil {
                    Image(systemName: store.semesterFilter == "archived" ? "archivebox" : "line.3.horizontal.decrease")
                        .font(.system(size: 15, weight: .semibold))
                }
                if let text = wide ? longLabel : code {
                    Text(text).font(.system(size: 14, weight: .bold)).lineLimit(1).fixedSize()
                }
            }
            // Colored while it's hiding some of your classes, so that isn't a surprise.
            .foregroundStyle(store.semesterFilter == "current" ? Theme.ink.opacity(0.65) : Theme.accent)
            .padding(.horizontal, wide ? 8 : 2)
            .frame(minWidth: 34, minHeight: 38)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Semester: \(longLabel)")
    }

    private var longLabel: String {
        let f = store.semesterFilter
        if f == "all" { return "All classes" }
        if f == "archived" { return "Archived" }
        if f.hasPrefix("term:") { return String(f.dropFirst(5)) }
        return "Current classes"
    }

    /// What a phone shows in place of the icon: "All", or a term's code. Nothing for the usual view.
    private var code: String? {
        let f = store.semesterFilter
        if f == "all" { return "All" }
        return f.hasPrefix("term:") ? Self.code(String(f.dropFirst(5))) : nil
    }

    /// "Fall 2026" is F26 and "Winter 2027" is W27. Spring and Summer keep two letters: Sp27, Su27.
    static func code(_ term: String) -> String {
        let parts = term.split(separator: " ")
        guard parts.count == 2, let year = parts.first(where: { $0.count == 4 && Int($0) != nil }),
              let season = parts.first(where: { Int($0) == nil }) else { return String(term.prefix(5)) }
        let letters = season.prefix(season.lowercased().hasPrefix("s") ? 2 : 1)
        return letters.prefix(1).uppercased() + letters.dropFirst().lowercased() + year.suffix(2)
    }
}

// MARK: dock

/// The bottom tab bar: Home, Week, a raised + in the middle, Day, Record. On iOS 26
/// it's a floating Liquid Glass dock; earlier, a paper bar like the website's.
struct TabDock: View {
    @Binding var selection: AppModel.Tab
    var onAdd: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var recorder: Recorder
    @Environment(\.horizontalSizeClass) private var sizeClass

    private let left: [AppModel.Tab] = [.home, .week]
    private let right: [AppModel.Tab] = [.day, .record]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(left, id: \.self) { item($0) }
            // Room for the + button, which sits above the glass (in the overlay below)
            // so the glass's rim isn't drawn across it.
            Color.clear.frame(maxWidth: .infinity).accessibilityHidden(true)
            ForEach(right, id: \.self) { item($0) }
        }
        .padding(.horizontal, 6)
        .frame(height: 64)
        // On an iPad (a regular-width window) a full-width bar with five buttons looks
        // empty, so it's a compact dock centered at the bottom, like the iPadOS dock.
        // Slide Over and narrow Split View windows are compact and keep the full bar.
        .frame(maxWidth: sizeClass == .regular ? 440 : .infinity)
        .modifier(DockBackground())
        .overlay { addButton }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 2)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func item(_ tab: AppModel.Tab) -> some View {
        let on = selection == tab
        let recording = tab == .record && recorder.isActive
        return Button {
            if selection == tab { Router.shared.popToRoot(tab) }
            selection = tab
        } label: {
            VStack(spacing: 2) {
                Image(systemName: recording ? "record.circle.fill" : tab.symbol)
                    .font(.system(size: 18, weight: on ? .semibold : .regular))
                    .symbolEffect(.pulse, isActive: recording)
                    .foregroundStyle(recording ? Theme.record : on ? Theme.paper : Theme.ink.opacity(0.55))
                    .frame(width: 52, height: 30)
                    .background(on ? Theme.ink : .clear, in: Capsule())
                Text(tab.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(on ? Theme.ink : Theme.ink.opacity(0.5))
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.94))
        .accessibilityLabel(tab.label)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
        .animation(.snappy(duration: 0.2), value: on)
    }

    private var addButton: some View {
        Button(action: onAdd) {
            Image(systemName: "plus")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(width: 56, height: 56)
                .background {
                    Circle().fill(Theme.accent)
                        .shadow(color: Theme.shadow.opacity(0.45), radius: 12, y: 8)
                }
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .offset(y: -10)
        .disabled(store.classes.isEmpty)
        .opacity(store.classes.isEmpty ? 0.5 : 1)
        .accessibilityLabel("Add an assignment")
    }
}

private struct DockBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(Theme.paper.opacity(0.55)), in: Capsule())
        } else {
            content
                .background(Theme.paper.opacity(0.96), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line.opacity(0.8)))
                .shadow(color: Theme.shadow.opacity(0.25), radius: 16, y: 6)
        }
    }
}

extension AppModel.Tab {
    var label: String {
        switch self {
        case .home: return "Home"
        case .week: return "Week"
        case .day: return "Day"
        case .record: return "Record"
        case .lectures: return "Lectures"
        case .notes: return "Notes"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house"
        case .week: return "calendar"
        case .day: return "calendar.badge.clock"
        case .record: return "mic"
        case .lectures: return "waveform"
        case .notes: return "note.text"
        }
    }
}

// MARK: toast

/// Store.notice as a toast that slides up above the dock and goes away by itself.
struct ToastHost: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            if let n = store.notice {
                HStack(spacing: 8) {
                    Image(systemName: n.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(n.isError ? Theme.danger : Theme.success)
                    Text(n.text).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    if let action = n.action {
                        Button {
                            store.notice = nil
                            action.run()
                        } label: {
                            Label(action.label, systemImage: "arrow.uturn.backward")
                                .labelStyle(TightLabel())
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .padding(.leading, 4)
                                .frame(minHeight: 32)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .controlShape(Capsule())
                .shadow(color: Theme.shadow.opacity(0.3), radius: 16, y: 8)
                .padding(.horizontal, 24)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .onTapGesture { store.notice = nil }
                .task(id: n.id) {
                    try? await Task.sleep(for: .seconds(n.action != nil ? 7 : n.isError ? 5 : 3))
                    if store.notice?.id == n.id { store.notice = nil }
                }
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.spring(duration: 0.35), value: store.notice)
    }
}

// MARK: sheets and placeholders

/// Finds assignments and classes by name, and notes by their text, as you type.
struct SearchSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var picked: IdentifiedString?
    @FocusState private var searching: Bool

    var body: some View {
        NavigationStack {
            List {
                let q = query.trimmingCharacters(in: .whitespaces).lowercased()
                if !q.isEmpty {
                    let classes = store.classes.filter { ($0.name + " " + ($0.class_number ?? "")).lowercased().contains(q) }
                    if !classes.isEmpty {
                        Section("Classes") {
                            ForEach(classes) { c in
                                Button { close { Router.shared.push(NativeRoute.klass(c.id)) } } label: {
                                    Label { Text(c.name).foregroundStyle(Theme.ink) } icon: {
                                        Circle().fill(Color(hex: c.color)).frame(width: 12, height: 12)
                                    }
                                }
                            }
                        }
                    }
                    let found = store.assignments.filter { $0.title.lowercased().contains(q) }.sorted { $0.due_date > $1.due_date }.prefix(40)
                    let notes = NoteStore.shared.all.filter { ($0.name + " " + $0.title + " " + NoteStore.shared.text($0.id)).lowercased().contains(q) }
                        .sorted { $0.date > $1.date }.prefix(20)
                    let pages = HandStore.shared.all.filter { $0.kind != "file" && ($0.name + " " + $0.text).lowercased().contains(q) }.sorted { $0.date > $1.date }.prefix(20)
                    if !notes.isEmpty || !pages.isEmpty {
                        Section("Notes") {
                            ForEach(Array(pages)) { p in
                                Button { close { Router.shared.push(NativeRoute.hand(p.id)) } } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name).foregroundStyle(Theme.ink).lineLimit(1)
                                        Jump.marked("Handwritten · " + (Jump.excerpt(q, p.text) ?? store.klass(p.class_id)?.name ?? "General")).font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                                    }
                                }
                            }
                            ForEach(Array(notes)) { n in
                                let hit = Jump.excerpt(q, NoteStore.shared.text(n.id)), line = [store.klass(n.class_id)?.name ?? "General", hit ?? n.preview].filter { !$0.isEmpty }.joined(separator: " · ")
                                Button { close { Router.shared.push(NativeRoute.note(n.id)) } } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(n.name).foregroundStyle(Theme.ink).lineLimit(1)
                                        (hit == nil ? Text(line) : Jump.marked(line))
                                            .font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                                    }
                                }
                            }
                        }
                    }
                    Section("Assignments") {
                        if found.isEmpty { Text("Nothing matches “\(query)”").foregroundStyle(Theme.muted) }
                        ForEach(Array(found)) { a in
                            AssignmentRow(data: store.row(a), onStatus: { s in Task { await store.setStatus(a.id, s) } },
                                          onOpen: { picked = IdentifiedString(id: a.id) })
                                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .paperBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Assignments, classes and notes")
            .searchFocused($searching)
            .onAppear { searching = true }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        // On top of search, so closing it comes back to the results.
        .sheet(item: $picked) { AssignmentQuickView(id: $0.id) }
    }

    /// Closes search, then opens what was picked once the sheet is gone.
    /// The keyboard goes first: opening the next sheet while it's still closing
    /// crashes UIKit (its keyboard layout guide loses its window).
    private func close(then open: @escaping () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            dismiss()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: open)
        }
    }
}


/// A string id for `.sheet(item:)`.
struct IdentifiedString: Identifiable, Hashable { let id: String }

extension View {
    /// Keeps a screen's content clear of the dock at the bottom.
    func dockSpace() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: 66) }
    }
}

/// Every link in the app goes through here. A link to your CourseLoad server (or a
/// bare path like "/assignments/…") opens the matching screen in the app; only links
/// to other sites, like a course site, open in Safari.
@MainActor
enum InAppLinks {
    static func isCourseLoad(_ url: URL) -> Bool {
        if url.scheme == "courseload" { return true }
        if url.scheme == nil || (url.host == nil && url.path.hasPrefix("/")) { return true }
        guard let host = url.host?.lowercased() else { return false }
        if let server = SharedStore.serverURL?.host?.lowercased(), host == server { return true }
        if let base = APIClient.shared?.base.host?.lowercased(), host == base { return true }
        return false
    }

    /// Opens a CourseLoad link in the app. Returns false for other sites.
    @discardableResult
    static func open(_ url: URL) -> Bool {
        guard isCourseLoad(url) else { return false }
        let router = Router.shared, model = AppModel.shared
        // courseload://assignments/ID keeps the first part in the host.
        var parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme == "courseload", let h = url.host { parts.insert(h, at: 0) }
        if parts.first == "api" { parts.removeFirst() }
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .compactMap { q in q.value.map { (q.name, $0) } })
        router.sheet = nil
        switch (parts.first ?? "", parts.count) {
        case ("assignments", 2...):
            model.tab = .home
            router.push(NativeRoute.assignment(parts[1]), on: .home)
        case ("classes", 2...):
            model.tab = .home
            router.push(NativeRoute.klass(parts[1]), on: .home)
        case ("recordings", 2...):
            model.tab = .home
            router.push(LectureRoute(id: parts[1], at: query["t"].flatMap(Double.init)), on: .home)
        case ("recordings", _), ("lectures", 1):
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { router.sheet = .recordings }
        case ("lectures", 3...):
            model.tab = .home
            router.push(MissedLectureRoute(classId: parts[1], date: parts[2]), on: .home)
        case ("notes", 2...):
            model.tab = .home
            router.push(NativeRoute.note(parts[1]), on: .home)
        case ("notes", _):
            model.tab = .home
            router.push(NativeRoute.notes, on: .home)
        case ("exams", 2...):
            model.tab = .home
            router.push(StudyGuideRoute(examId: parts[1]), on: .home)
        case ("week", _):
            router.weekStart = query["start"]
            model.tab = .week
        case ("day", _):
            // A page left open there would cover the day.
            router.popToRoot(.day)
            router.popToRoot(.week)
            router.day = query["date"]
            router.dayAsList = query["view"] == "list" && !PadNav.shared.on
            model.tab = .day
        case ("record", _), ("record-now", _):
            model.tab = .record
        case ("settings", _):
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { router.sheet = .settings }
        case ("setup", _):
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { router.sheet = .semester }
        default:
            model.tab = .home
        }
        return true
    }

    /// For an OpenURLAction: handled in the app, or Safari for other sites.
    static func result(_ url: URL) -> OpenURLAction.Result {
        open(url) ? .handled : .systemAction
    }
}

/// The app icon itself, small: the same artwork as the Home Screen icon, so the
/// top bar's mark always matches it.
/// The app's mark: a stack of three books, drawn like the web's Logo component
/// (frontend/src/components/Logo.jsx) in the chosen palette, with no tile behind
/// it. `tile: true` shows the app icon itself (for a notification preview).
struct AppMark: View {
    var size: CGFloat = 30
    var tile = false
    var body: some View {
        Group {
            if tile {
                Image("AppMark").resizable().interpolation(.high)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
            } else {
                Canvas { ctx, sz in
                    let k = sz.width / 40
                    func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ c: Color) {
                        let rect = CGRect(x: x * k, y: y * k, width: w * k, height: h * k)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: r * k, style: .continuous), with: .color(c))
                    }
                    bar(6, 27, 29, 8, 2.5, Theme.accent)
                    bar(10, 29.75, 19, 2.5, 1.25, Theme.accentInk.opacity(0.55))
                    bar(9, 17.5, 25, 8, 2.5, Theme.bloom)
                    bar(27, 17.5, 3, 8, 0, Theme.ink.opacity(0.25))
                    bar(4, 8, 27, 8, 2.5, Theme.ink)
                    bar(8, 10.75, 15, 2.5, 1.25, Theme.paper.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
