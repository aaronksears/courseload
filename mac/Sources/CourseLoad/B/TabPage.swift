import SwiftUI

/// What one tab shows: a page, and beside it the assignment you opened there.
struct TabPage: View {
    @Environment(Navigator.self) private var nav
    @State private var width: CGFloat = 1200
    private static let panel: CGFloat = 384

    var body: some View {
        // With little room, the side view lies over the page instead of squeezing it.
        let beside = nav.side != nil && width - Self.panel >= 640
        ZStack(alignment: .trailing) {
            // A page gets exactly the room there is. Without this, a page whose words wrap can ask for a taller window than there is.
            ZStack { page.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top).id(place).transition(.asymmetric(insertion: .modifier(active: Arrive(turn: nav.turn, away: true), identity: Arrive(turn: 0, away: false)), removal: .opacity.animation(.easeOut(duration: 0.12)))) }
                .animation(.smooth(duration: 0.32), value: place)
                .padding(.trailing, beside ? Self.panel - 14 : 0)
            if let id = nav.side {
                SideWork(id: id).id(id).frame(width: Self.panel - 26).padding(.trailing, 26).padding(.top, 24).padding(.bottom, 22)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.3), value: nav.side == nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onKeyPress(.escape) { guard nav.side != nil else { return .ignored }; nav.side = nil; return .handled }
        .sheet(isPresented: Binding(get: { nav.uploading }, set: { nav.uploading = $0 })) { UploadSheet(onto: nav.uploadOnto).environment(nav) }
        .onChange(of: nav.uploading) { if !$1 { nav.uploadOnto = nil; nav.uploadFile = nil; nav.uploadFor = nil } }
        .sheet(isPresented: Binding(get: { nav.setup }, set: { nav.setup = $0 })) { SemesterGuide().environment(nav) }
        .sheet(isPresented: Binding(get: { nav.classForm != nil }, set: { if !$0 { nav.classForm = nil } })) { ClassForm(klass: Store.shared.klass(nav.classForm)).environment(nav) }
    }

    /// Each week and day counts as a page of its own, so moving between them glides too.
    private var place: String { nav.page == .week ? "week \(nav.week)" : nav.page == .day ? "day \(nav.day)" : "\(nav.page)" }

    @ViewBuilder private var page: some View {
        switch nav.page {
        case .today: TodayPage()
        case .week: WeekPage()
        case .day: DayPage()
        case .assignments: AssignmentsPage()
        case .recordings: RecordingsPage()
        case .klass(let id): ClassPage(id: id)
        case .guide(let id): GuidePage(examId: id)
        case .missed(let c, let d): MissedLecture(classId: c, date: d)
        case .notes: NotesPage()
        case .note(let id): NotePage(id: id)
        case .lecture(let id): LecturePage(id: id)
        case .work(let id): WorkPage(id: id)
        }
    }
}

/// A page settles in with a short glide: up for a new page, sideways for the next week or day.
private struct Arrive: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    var turn: Int, away: Bool
    func body(content: Content) -> some View {
        content.opacity(away ? 0 : 1).blur(radius: away && !still ? 5 : 0).offset(x: away && !still ? CGFloat(turn.signum()) * 46 : 0, y: away && !still && turn == 0 ? 14 : 0)
    }
}

/// An assignment beside the page you're on.
private struct SideWork: View {
    @Environment(Navigator.self) private var nav
    var id: String
    var body: some View {
        WorkDetail(id: id, place: .side).padding(22).frame(maxHeight: .infinity, alignment: .top)
            .background(Color(0xFFFFFF, 0x1F2130).opacity(0.6), in: .rect(cornerRadius: 22)).glassEffect(.regular, in: .rect(cornerRadius: 22))
            .accessibilityElement(children: .contain).accessibilityLabel("Assignment")
    }
}

/// The tabs, once there are two: one piece of glass with the current tab lifted out of it.
struct TabStrip: View {
    @Environment(Tabs.self) private var tabs
    @Namespace private var space
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) { ForEach(tabs.list) { TabItem(tab: $0, on: $0 === tabs.now, space: space) } }
                .padding(.horizontal, 2).frame(height: 34).background { Groove() }
            Button("New Tab", systemImage: "plus") { DesignSwitch.newWindow(tab: true) }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.ink)
                .frame(width: 36, height: 36).contentShape(.circle).modifier(Lift(.circle)).help("New tab (Command-T)")
        }
        .padding(.horizontal, 26).padding(.top, 8).animation(.snappy(duration: 0.25), value: ObjectIdentifier(tabs.now))
        .accessibilityElement(children: .contain).accessibilityLabel("Tabs")
    }
}

private struct TabItem: View {
    @Environment(Tabs.self) private var tabs
    var tab: Navigator, on: Bool, space: Namespace.ID
    @State private var hover = false
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: tab.page.symbol).font(.system(size: 12)).foregroundStyle(on ? Ink.accent : Ink.quiet)
            Text(tab.name).font(.system(size: 13, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ink.ink : Ink.quiet).lineLimit(1)
        }
        .padding(.horizontal, 26).frame(maxWidth: .infinity).frame(height: 28)
        .background { if on { GlassThumb().padding(.vertical, -5).matchedGeometryEffect(id: "tab", in: space) } else if hover { Capsule().fill(Ink.ink.opacity(0.07)) } }
        .overlay(alignment: .leading) {
            if hover || on {
                Button("Close Tab", systemImage: "xmark") { withAnimation(.snappy(duration: 0.25)) { tabs.close(tab) } }.labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.quiet)
                    .frame(width: 20, height: 20).contentShape(.circle).padding(.leading, 5).help("Close tab (Command-W)")
            }
        }
        .contentShape(.capsule).onHover { hover = $0 }.onTapGesture { tabs.select(tab) }
        .draggable("tab:\(ObjectIdentifier(tab).hashValue)")
        .dropDestination(for: String.self) { s, _ in
            guard let from = tabs.list.first(where: { "tab:\(ObjectIdentifier($0).hashValue)" == s.first }) else { return false }
            withAnimation(.snappy(duration: 0.25)) { tabs.move(ObjectIdentifier(from), to: tab) }; return true
        }
        .contextMenu {
            Button("Close Tab") { tabs.close(tab) }
            Button("Close Other Tabs") { tabs.closeOthers(tab) }
            Button("Move Tab to New Window") { let p = tab.page, n = tab.note; tabs.close(tab); DesignSwitch.newWindow(p); DesignSwitch.windows.last?.nav.note = n }
        }
        .accessibilityElement(children: .combine).accessibilityLabel(tab.name).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityAction { tabs.select(tab) }
    }
}
