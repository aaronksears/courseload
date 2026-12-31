import SwiftUI

/// A design B window: glass sidebar and toolbar over the moving background.
struct RootView: View {
    @Environment(Tabs.self) private var tabs
    private var nav: Navigator { tabs.now }
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var store = Store.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    @Environment(\.appearsActive) private var front
    private static let finished = Store.shared.$finished.dropFirst()
    /// The pointer, measured the way SwiftUI does, if it's over the window.
    private var pointer: CGPoint? {
        guard let w = NSApp.keyWindow, let v = w.contentView, w.frame.contains(NSEvent.mouseLocation) else { return nil }
        let p = w.mouseLocationOutsideOfEventStream; return CGPoint(x: p.x, y: v.bounds.height - p.y)
    }

    var body: some View {
        Group { if session.checked, !session.signedIn { detail.frame(minWidth: 900, minHeight: 560) } else if nav.small { detail.frame(minWidth: 460, minHeight: 420) } else { split } }
            .environment(nav)
            .tint(Ink.accent)
            // For tabs, the Window menu and Mission Control; the page has its own big title.
            .navigationTitle(nav.name).toolbar(removing: .title)
            .overlay { CheerView(foot: 40).opacity(front ? 1 : 0) }
            // One window celebrates, however many are open.
            .onReceive(Self.finished) { if front, let a = $0 { Cheer.shared.touched = pointer.map { ($0, .now) }; Cheer.shared.finished(a) } else if $0 == nil { Cheer.shared.stop() } }
    }

    private var split: some View {
        NavigationSplitView(columnVisibility: Binding(get: { nav.sidebar }, set: { nav.sidebar = $0 })) {
            List(selection: Binding(get: { chosen }, set: { if let i = $0 { choose(i) } })) {
                ForEach(Page.main, id: \.self) { p in
                    SidebarRow(page: p, title: p.title) { Image(systemName: p.symbol).foregroundStyle(nav.page == p ? Ink.onAccent : Ink.accent) }.tag(SideItem.page(p))
                }
                if !store.visibleClasses.isEmpty {
                    Section {
                        ForEach(store.visibleClasses) { c in
                            let open = isOpen(c.id)
                            // The tag goes on the row itself: inside it the list doesn't see it, and clicks do nothing.
                            ClassRow(klass: c, on: nav.page == .klass(c.id), open: open) { folds.toggle(Self.key(c.id)) }.tag(SideItem.page(.klass(c.id)))
                            if open {
                                ForEach(ClassPart.allCases, id: \.self) { p in PartRow(part: p, klass: c, on: chosen == .part(c.id, p), left: p == .assignments ? left[c.id] ?? 0 : 0).tag(SideItem.part(c.id, p)) }
                            }
                        }
                    } header: { Text("Classes").foregroundStyle(Ink.side).contextMenu { Button("New Class…") { nav.classForm = "" }; Divider(); Button("Expand All") { folds.set(store.visibleClasses.map { Self.key($0.id) }, shut: true) }; Button("Collapse All") { folds.set(store.visibleClasses.map { Self.key($0.id) }, shut: false) } } }
                }
            }
            .onKeyPress(.rightArrow) { fold(true) }.onKeyPress(.leftArrow) { fold(false) }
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

    // Folds keeps the ones you've changed. A class starts closed, so here being in the list means it's open.
    @ObservedObject private var folds = Folds.shared
    private static func key(_ id: String) -> String { "side:" + id }
    private func isOpen(_ id: String) -> Bool { folds.shut.contains(Self.key(id)) }
    private var chosen: SideItem { if case .klass(let id) = nav.page, isOpen(id) { .part(id, nav.parts[id] ?? .overview) } else { .page(nav.page) } }
    private var left: [String: Int] { Dictionary(grouping: store.assignments.filter { !$0.isDone }, by: \.class_id).mapValues(\.count) }
    private func choose(_ i: SideItem) {
        switch i {
        case .part(let id, let p): nav.go(class: id, p)
        case .page(.klass(let id)) where nav.page == .klass(id): nav.parts[id] = .overview
        case .page(let p): nav.go(p)
        }
    }
    private func fold(_ open: Bool) -> KeyPress.Result {
        guard case .klass(let id) = nav.page, isOpen(id) != open else { return .ignored }
        folds.toggle(Self.key(id)); return .handled
    }

    private var detail: some View {
            ZStack {
                // Once a minute is often enough to notice that evening has come.
                TimelineView(.everyMinute) { t in
                    InkBackground(inks: .make(dark: scheme == .dark, time: TimeOfDay(hour: Calendar.current.component(.hour, from: t.date)), classColor: classColor, palette: Look.shared.palette), scene: Look.shared.backdrop, tune: Look.shared.tune(dark: scheme == .dark))
                }
                .overlay(alignment: .top) {
                    // Titles sit right on the background, and your own picture can be any color.
                    if Look.shared.backdrop == .own { LinearGradient(stops: [.init(color: Color(0xF6F1F0, 0x0D0C10).opacity(0.72), location: 0), .init(color: Color(0xF6F1F0, 0x0D0C10).opacity(0.62), location: 0.5), .init(color: Color(0xF6F1F0, 0x0D0C10).opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 320).allowsHitTesting(false) }
                }
                .ignoresSafeArea()
                if session.signedIn {
                    ForEach(tabs.list) { n in
                        TabPage().environment(n).buttonStyle(ClearGlass()).opacity(n === nav ? 1 : 0).allowsHitTesting(n === nav).accessibilityHidden(n !== nav)
                    }
                } else if session.checked { SignIn() }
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
    private var classColor: String? { switch nav.page { case .klass(let id), .missed(let id, _): store.klass(id)?.color; case .file(let f): store.klass(f.classId)?.color; case .guide(let exam): store.assignment(exam).flatMap { store.klass($0.class_id)?.color }; default: nil } }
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
                    .labelStyle(.iconOnly).buttonStyle(InPill()).padding(.horizontal, 4).background(Ink.veil, in: .capsule).glassEffect(.regular, in: .capsule)
                    if away {
                        Button(week ? "Back to This Week" : "Back to Today") { now(week) }.buttonStyle(ClearGlass(height: 36)).fixedSize().transition(.opacity)
                    }
                }
                .padding(.leading, 10).animation(.easeOut(duration: 0.18), value: week ? nav.week : nav.day)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarSpacer(.flexible, placement: .primaryAction) // the hidden title no longer pushes these to the right
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Search", systemImage: "magnifyingglass") { nav.jumping = true }.help("Search (Command-K)")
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

/// A line of the sidebar: a page, or one part of a class.
enum SideItem: Hashable { case page(Page), part(String, ClassPart) }

/// A class in the sidebar: a square of its color, its code, its name, and an arrow that shows its parts.
private struct ClassRow: View {
    @Environment(Navigator.self) private var nav
    var klass: ClassInfo, on: Bool, open: Bool, toggle: () -> Void
    @State private var hover = false
    var body: some View {
        let lit = on && !open, code = (klass.class_number ?? "").trimmingCharacters(in: .whitespaces)
        HStack(spacing: 10) {
            ClassTile(klass: klass)
            VStack(alignment: .leading, spacing: 1) {
                Text(code.isEmpty ? klass.name : code).font(.system(size: 13, weight: .semibold)).foregroundStyle(lit ? Ink.onAccent : Ink.ink)
                if !code.isEmpty { Text(klass.name).font(.system(size: 11)).foregroundStyle(lit ? Ink.onAccent.opacity(0.92) : Ink.side) }
            }.lineLimit(1)
            Spacer(minLength: 0)
            Button(open ? "Collapse \(klass.name)" : "Expand \(klass.name)", systemImage: "chevron.right", action: toggle).labelStyle(.iconOnly).buttonStyle(FoldArrow(open: open, color: lit ? Ink.onAccent : Ink.side)).focusable(false)
        }
        .padding(.vertical, 4).contentShape(.rect)
        .listRowBackground(RoundedRectangle(cornerRadius: 11).fill(lit ? Ink.accent : hover ? Ink.ink.opacity(0.05) : .clear).padding(.horizontal, 10)).onHover { hover = $0 }
        .contextMenu {
            Button(open ? "Collapse" : "Expand", action: toggle)
            Button("Edit Class…") { nav.classForm = klass.id }
            Divider()
            Button("Open in New Tab") { DesignSwitch.newWindow(.klass(klass.id), tab: true) }; Button("Open in New Window") { DesignSwitch.newWindow(.klass(klass.id)) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(code.isEmpty ? klass.name : "\(code), \(klass.name)")
    }
}
private struct FoldArrow: ButtonStyle {
    var open: Bool, color: Color
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 10, weight: .bold)).foregroundStyle(color).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 24, height: 24).background(color.opacity(hover ? 0.16 : 0), in: .circle).contentShape(.circle).onHover { hover = $0 }
    }
}
/// A class's icon, on a soft shade of the class's color or on a color of its own.
struct ClassTile: View {
    var klass: ClassInfo, size: CGFloat = 28
    var body: some View {
        Image(systemName: ClassIcon.of(klass).symbol).resizable().scaledToFit().fontWeight(.semibold).foregroundStyle(Self.mark(klass)).frame(width: size * 0.6, height: size * 0.54)
            .frame(width: size, height: size).background(Self.back(klass), in: .rect(cornerRadius: size * 0.29)).accessibilityHidden(true)
    }
    private static func shades(_ k: ClassInfo, dark: Bool) -> (back: UInt32, mark: UInt32) { if let own = k.icon_color, !own.isEmpty { Shade.tile(own: own) } else { Shade.tile(k.color, dark: dark) } }
    static func back(_ k: ClassInfo) -> Color { Color(shades(k, dark: false).back, shades(k, dark: true).back) }
    static func mark(_ k: ClassInfo) -> Color { Color(shades(k, dark: false).mark, shades(k, dark: true).mark) }
}
private struct PartRow: View {
    var part: ClassPart, klass: ClassInfo, on: Bool, left: Int
    @State private var hover = false
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: part.symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Ink.onAccent : Ink.accent).frame(width: 18)
            Text(part.rawValue).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ink.onAccent : Ink.ink)
            Spacer(minLength: 0)
            if left > 0 { Text("\(left)").font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(on ? Ink.onAccent : Ink.side).padding(.trailing, 7).accessibilityLabel("\(left) left") }
        }
        .padding(.leading, 36).contentShape(.rect)
        .listRowBackground(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent : hover ? Ink.ink.opacity(0.05) : .clear).padding(.leading, 44).padding(.trailing, 10)).onHover { hover = $0 }
        .accessibilityLabel("\(part.rawValue), \(klass.name)")
    }
}

/// Turns off the list's own highlight; arrow keys and clicks still work.
struct PlainSelection: NSViewRepresentable {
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
