import SwiftUI

/// A design B window: glass sidebar and toolbar over the moving background.
struct RootView: View {
    @Environment(Tabs.self) private var tabs
    private var nav: Navigator { tabs.now }
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var store = Store.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var recorder = AppModel.shared.recorder

    var body: some View {
        Group { if nav.small { detail.frame(minWidth: 460, minHeight: 420) } else { split } }
            .environment(nav)
            .tint(Ink.accent)
            // For tabs, the Window menu and Mission Control; the page has its own big title.
            .navigationTitle(nav.name).toolbar(removing: .title)
    }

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
                                .tag(Page.klass(c.id)) // on the row itself: inside SidebarRow the list doesn't see it, and clicks do nothing
                        }
                    } header: { Text("Classes").foregroundStyle(Ink.quiet).contextMenu { Button("New Class…") { nav.classForm = "" } } }
                }
            }
            .background(PlainSelection())
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 8) } // clear of the lowered buttons
            .navigationSplitViewColumnWidth(min: 220, ideal: 220, max: 300)
            .safeAreaInset(edge: .bottom) {
                GlassMenu(label: SemesterChoice.label(store.semesterFilter), size: 13, weight: .medium, items: SemesterChoice.all(store.termNames, picked: store.semesterFilter), edge: .top, wide: true, flat: true) { store.semesterFilter = $0 }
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
                    ForEach(tabs.list) { n in
                        TabPage().environment(n).buttonStyle(ClearGlass()).opacity(n === nav ? 1 : 0).allowsHitTesting(n === nav).accessibilityHidden(n !== nav)
                    }
                } else { signIn }
            }
            .overlay(alignment: .bottom) { VStack(spacing: 0) { NoticeBar().padding(.bottom, nav.barBelow ? 52 : 0).animation(.snappy, value: store.notice); if !nav.barBelow { RecordingBar().animation(.snappy, value: recorder.state) } } }
            .safeAreaInset(edge: .top, spacing: 0) { VStack(spacing: 0) { if tabs.list.count > 1 { TabStrip().transition(.move(edge: .top).combined(with: .opacity)) }; if nav.barBelow { RecordingBar().padding(.top, 8).padding(.bottom, -22) } } }
    }

    private func now(_ week: Bool) {
        nav.open = nil; nav.turn = (week ? nav.week : nav.day) < Day.today ? 1 : -1
        if week { nav.week = Day.weekStart(Day.today) } else { nav.day = Day.today }
    }
    private func step(_ n: Int) {
        nav.open = nil; nav.turn = n
        if nav.page == .week { nav.week = Day.add(7 * n, to: nav.week) } else { nav.day = Day.add(n, to: nav.day) }
    }
    private var classColor: String? { switch nav.page { case .klass(let id), .missed(let id, _): store.klass(id)?.color; case .guide(let exam): store.assignment(exam).flatMap { store.klass($0.class_id)?.color }; default: nil } }
    private var signIn: some View {
        ContentUnavailableView {
            Label("Sign in to CourseLoad", systemImage: "person.crop.circle").foregroundStyle(Ink.ink)
        } description: {
            Text("Sign in once, and both designs use it.").foregroundStyle(Ink.quiet)
        } actions: {
            Button { DesignSwitch.openInA("/login") } label: { Text("Sign In").modifier(OnFill()) }.buttonStyle(.glassProminent).controlSize(.large)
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
            // One item, so the arrows and the name between them stay in one piece of glass.
            ToolbarItem(placement: .navigation) {
                let away = week ? nav.week != Day.weekStart(Day.today) : nav.day != Day.today
                HStack(spacing: 12) {
                    HStack(spacing: 2) {
                        Button(week ? "Earlier Week" : "Day Before", systemImage: "arrow.left") { step(-1) }.help(week ? "Earlier week" : "Day before")
                        // Always as wide as the longest name, so the arrows stay under the pointer.
                        Text(week ? Day.weekName(nav.week) : Day.dayName(nav.day)).fontWeight(.medium).monospacedDigit().lineLimit(1).foregroundStyle(Ink.ink).frame(width: 108).contentTransition(.opacity)
                        Button(week ? "Later Week" : "Day After", systemImage: "arrow.right") { step(1) }.help(week ? "Later week" : "Day after")
                    }
                    .labelStyle(.iconOnly).buttonStyle(InPill()).padding(.horizontal, 4).glassEffect(.regular, in: .capsule)
                    if away {
                        Button(week ? "Back to This Week" : "Back to Today") { now(week) }.buttonStyle(.plain).fontWeight(.medium).foregroundStyle(Ink.ink).fixedSize()
                            .padding(.horizontal, 15).frame(height: 36).modifier(Lift(.capsule)).transition(.opacity)
                    }
                }
                .padding(.leading, 10).animation(.easeOut(duration: 0.18), value: week ? nav.week : nav.day)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarSpacer(.flexible, placement: .primaryAction) // the hidden title no longer pushes these to the right
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Search", systemImage: "magnifyingglass") { nav.jumping = true }.help("Search your classes, lectures and notes, or go anywhere (Command-K)")
            Button("Record", systemImage: "mic") { nav.recording = true }.help("New recording").disabled(recorder.state != .idle)
                .popover(isPresented: Binding(get: { nav.recording }, set: { nav.recording = $0 }), arrowEdge: .bottom) { RecordPanel().environment(nav).buttonStyle(ClearGlass()) }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button { nav.adding = true } label: { Label("New Assignment", systemImage: "plus").modifier(OnFill()).padding(.vertical, 2) }.buttonStyle(.glassProminent).help("New assignment (Shift-Command-A)")
                .popover(isPresented: Binding(get: { nav.adding }, set: { nav.adding = $0 }), arrowEdge: .bottom) { QuickAdd().environment(nav).buttonStyle(ClearGlass()) }
                // Ends where the page under it ends, not at the window's edge.
                .padding(.leading, 4).padding(.trailing, 22)
        }
        .sharedBackgroundVisibility(.hidden)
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
            .contextMenu { Button("Open in New Tab") { DesignSwitch.newWindow(page, tab: true) }; Button("Open in New Window") { DesignSwitch.newWindow(page) } }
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
