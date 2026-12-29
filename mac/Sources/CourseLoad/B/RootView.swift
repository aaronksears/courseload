import SwiftUI

/// A design B window: glass sidebar and toolbar over the moving background.
struct RootView: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var store = Store.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var recorder = AppModel.shared.recorder

    var body: some View {
        Group { if nav.small { detail.frame(minWidth: 460, minHeight: 420) } else { split } }
            .tint(Ink.accent)
            // For tabs, the Window menu and Mission Control; the page has its own big title.
            .navigationTitle(name).toolbar(removing: .title)
    }
    private var name: String { nav.heading ?? title }

    private var split: some View {
        NavigationSplitView(columnVisibility: Binding(get: { nav.sidebar }, set: { nav.sidebar = $0 })) {
            List(selection: Binding(get: { nav.page }, set: { if let p = $0 { nav.go(p) } })) {
                ForEach(Page.main, id: \.self) { p in
                    SidebarRow(page: p, title: p.title) { Image(systemName: p.symbol).foregroundStyle(nav.page == p ? Ink.onAccent : Ink.accent) }
                }
                if !store.visibleClasses.isEmpty {
                    Section {
                        ForEach(store.visibleClasses) { c in
                            SidebarRow(page: .klass(c.id), title: c.name) { Circle().fill(Ink.tint(c.color)).stroke(nav.page == .klass(c.id) ? Ink.onAccent : .clear, lineWidth: 1.5).frame(width: 11, height: 11) }
                        }
                    } header: { Text("Classes").foregroundStyle(Ink.quiet) }
                }
            }
            .background(PlainSelection())
            .contentMargins(.top, 14, for: .scrollContent)
            .navigationSplitViewColumnWidth(min: 220, ideal: 220, max: 300)
            .safeAreaInset(edge: .bottom) {
                GlassMenu(label: SemesterChoice.label(store.semesterFilter), size: 13, weight: .medium, items: SemesterChoice.all(store.termNames, picked: store.semesterFilter), edge: .top, wide: true) { store.semesterFilter = $0 }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            detail
            .toolbar { bar }
        }
        .overlay(alignment: .top) {
            if nav.jumping {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.001).onTapGesture { nav.jumping = false }.accessibilityHidden(true)
                    JumpPanel().padding(.top, 96)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.14), value: nav.jumping)
        .frame(minWidth: 900, minHeight: 560)
    }

    private var detail: some View {
            ZStack {
                // Once a minute is often enough to notice that evening has come.
                TimelineView(.everyMinute) { t in
                    InkBackground(inks: .make(dark: scheme == .dark, time: TimeOfDay(hour: Calendar.current.component(.hour, from: t.date)), classColor: classColor))
                }
                .ignoresSafeArea()
                if session.signedIn {
                    switch nav.page {
                    case .today: TodayPage()
                    case .week: WeekPage()
                    case .day: DayPage()
                    case .recordings: RecordingsPage()
                    case .notes: NotesPage()
                    case .note(let id): NotePage(id: id)
                    case .lecture(let id): LecturePage(id: id).id(id)
                    case .work(let id): WorkPage(id: id)
                    default: page
                    }
                } else { signIn }
            }
            .overlay(alignment: .bottom) { VStack(spacing: 0) { NoticeBar().padding(.bottom, nav.barBelow ? 52 : 0).animation(.snappy, value: store.notice); if !nav.barBelow { RecordingBar().animation(.snappy, value: recorder.state) } } }
            .safeAreaInset(edge: .top, spacing: 0) { if nav.barBelow { RecordingBar().padding(.top, 8).padding(.bottom, -22) } }
    }

    private func step(_ n: Int) {
        nav.open = nil
        if nav.page == .week { nav.week = Day.add(7 * n, to: nav.week) } else { nav.day = Day.add(n, to: nav.day) }
    }
    private var classColor: String? { switch nav.page { case .klass(let id): store.klass(id)?.color; case .work(let id): store.klass(store.assignment(id)?.class_id)?.color; default: nil } }
    private var title: String { if case .klass(let id) = nav.page { store.klass(id)?.name ?? "Class" } else { nav.page.title } }

    /// Pages arrive one at a time. Until one does, it opens in today's design.
    private var page: some View {
        ContentUnavailableView {
            Label(title, systemImage: nav.page.symbol).foregroundStyle(Ink.ink)
        } description: {
            Text("This page isn't in design B yet.").foregroundStyle(Ink.quiet)
        } actions: {
            Button { DesignSwitch.openInA(nav.page.webPath) } label: { Text("Open it in design A").foregroundStyle(Ink.onAccent) }.buttonStyle(.glassProminent).controlSize(.large)
        }
    }

    private var signIn: some View {
        ContentUnavailableView {
            Label("Sign in to CourseLoad", systemImage: "person.crop.circle").foregroundStyle(Ink.ink)
        } description: {
            Text("Sign in once, and both designs use it.").foregroundStyle(Ink.quiet)
        } actions: {
            Button { DesignSwitch.openInA("/login") } label: { Text("Sign In").foregroundStyle(Ink.onAccent) }.buttonStyle(.glassProminent).controlSize(.large)
        }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { nav.back() }.disabled(nav.past.isEmpty).help("Back")
            Button("Forward", systemImage: "chevron.right") { nav.forward() }.disabled(nav.future.isEmpty).help("Forward")
        }
        if nav.page == .week || nav.page == .day {
            let week = nav.page == .week
            ToolbarSpacer(.fixed, placement: .navigation)
            // One item, so the three stay together in one piece of glass.
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 2) {
                    Button(week ? "Earlier Week" : "Day Before", systemImage: "arrow.left") { step(-1) }.help(week ? "Earlier week" : "Day before")
                    Button { nav.open = nil; if week { nav.week = Day.weekStart(Day.today) } else { nav.day = Day.today } } label: { Text(week ? "This Week" : "Today").padding(.horizontal, 8) }
                    Button(week ? "Later Week" : "Day After", systemImage: "arrow.right") { step(1) }.help(week ? "Later week" : "Day after")
                }
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(Ink.ink).padding(.horizontal, 10).frame(height: 36).glassEffect(.regular.interactive(), in: .capsule)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarSpacer(.flexible, placement: .primaryAction) // the hidden title no longer pushes these to the right
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Search", systemImage: "magnifyingglass") { nav.jumping = true }.help("Go to a page, class, assignment or note (Command-K)")
            Button("Record", systemImage: "mic") { nav.recording = true }.help("New recording").disabled(recorder.state != .idle)
                .popover(isPresented: Binding(get: { nav.recording }, set: { nav.recording = $0 }), arrowEdge: .bottom) { RecordPanel().environment(nav) }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { nav.adding = true } label: { Label("New Assignment", systemImage: "plus").foregroundStyle(Ink.onAccent) }.buttonStyle(.glassProminent).help("New assignment (Shift-Command-A)")
                .popover(isPresented: Binding(get: { nav.adding }, set: { nav.adding = $0 }), arrowEdge: .bottom) { QuickAdd().environment(nav) }
        }
    }
}

/// One line of the sidebar, highlighted in B's own accent. (The system's highlight only takes
/// an accent color set for the whole app, which would change design A's dialogs too.)
private struct SidebarRow<Icon: View>: View {
    @Environment(Navigator.self) private var nav
    var page: Page, title: String
    @ViewBuilder var icon: Icon
    var body: some View {
        let on = nav.page == page
        Label { Text(title).foregroundStyle(on ? Ink.onAccent : Ink.ink).fontWeight(on ? .semibold : .regular) } icon: { icon }
            .listRowBackground(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent : .clear).padding(.horizontal, 10))
            .tag(Optional(page))
    }
}

/// Turns off the list's own highlight; arrow keys and clicks still work.
private struct PlainSelection: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() { DispatchQueue.main.async { [weak self] in self?.find() } }
        func find() {
            var up = superview
            while let v = up {
                if let t = Self.table(in: v) { t.selectionHighlightStyle = .none; return }
                up = v.superview
            }
        }
        static func table(in v: NSView) -> NSTableView? { (v as? NSTableView) ?? v.subviews.lazy.compactMap(table).first }
    }
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ v: Finder, context: Context) { DispatchQueue.main.async { v.find() } }
}

/// The semester picker's choices (Store.semesterFilter).
enum SemesterChoice {
    static func label(_ f: String) -> String { f == "all" ? "All classes" : f == "archived" ? "Archived" : f.hasPrefix("term:") ? String(f.dropFirst(5)) : "Current classes" }
    static func all(_ terms: [String], picked: String) -> [GlassMenu.Item] {
        (["current"] + terms.map { "term:" + $0 } + ["all", "archived"]).map { .init(id: $0, title: label($0), symbol: $0 == "archived" ? "archivebox" : $0 == "all" ? "square.stack" : "calendar", on: $0 == picked) }
    }
}
