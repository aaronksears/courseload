import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case look, semesters, school, templates, recordings, notes, claude, digest, account, server
    var id: String { rawValue }
    var title: String { switch self { case .look: "Appearance"; case .semesters: "Semesters"; case .school: "Calendars and Import"; case .templates: "Templates"; case .recordings: "Recordings"; case .notes: "Obsidian"; case .claude: "Claude"; case .digest: "Reminders"; case .account: "Account and Family"; case .server: "Server and Updates" } }
    var symbol: String { switch self { case .look: "paintpalette"; case .semesters: "graduationcap"; case .school: "calendar.badge.plus"; case .templates: "doc.on.doc"; case .recordings: "waveform"; case .notes: "note.text"; case .claude: "sparkles"; case .digest: "bell"; case .account: "person.2"; case .server: "server.rack" } }
    /// The website's /settings#... links.
    init?(web: String) {
        switch web {
        case "", "appearance", "layout": self = .look
        case "semesters", "terms", "semester-export": self = .semesters
        case "assignments", "school-sync", "calendars", "import": self = .school
        case "templates": self = .templates
        case "recordings", "mac-app", "recording-storage": self = .recordings
        case "obsidian": self = .notes
        case "general", "digest", "shortcuts", "install": self = .digest
        case "account", "family", "people", "password": self = .account
        case "server", "updates", "mac-updates", "server-health": self = .server
        default: if web.hasPrefix("claude") || web == "usage" { self = .claude } else { return nil }
        }
    }
}

/// Design B's settings, in a window of their own (Command-comma).
@MainActor @Observable
final class SettingsWindow {
    static let shared = SettingsWindow()
    var tab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "b.settings.tab") ?? "") ?? .look { didSet { UserDefaults.standard.set(tab.rawValue, forKey: "b.settings.tab") } }
    @ObservationIgnored private(set) var window: NSWindow?

    func show(_ t: SettingsTab? = nil) {
        if let t { tab = t }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1010, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            let host = NSHostingController(rootView: SettingsView())
            host.sceneBridgingOptions = [.toolbars]
            w.contentViewController = host
            w.title = "Settings"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.isReleasedWhenClosed = false; w.tabbingMode = .disallowed
            w.setContentSize(NSSize(width: 1010, height: min(720, (NSScreen.main?.visibleFrame.height ?? 800) - 40))); w.contentMinSize = NSSize(width: 820, height: 480)
            if !w.setFrameUsingName("CourseLoadBSettings") { w.center() }
            w.setFrameAutosaveName("CourseLoadBSettings")
            window = w
        }
        window?.appearance = LookStore.shared.appearance
        let opening = window?.isVisible != true
        window?.makeKeyAndOrderFront(nil); NSApp.activate()
        // Opening Settings shouldn't put the cursor in a token field.
        if opening { DispatchQueue.main.async { [weak self] in if self?.window?.firstResponder is NSText { self?.window?.makeFirstResponder(nil) } } }
    }
    func close() { window?.close() }
}

struct SettingsView: View {
    @State private var win = SettingsWindow.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var store = Store.shared
    @Environment(\.colorScheme) private var scheme
    /// The rows that open an assignment or class need one.
    @State private var nav = Navigator()

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { win.tab }, set: { if let t = $0 { win.tab = t } })) {
                ForEach(SettingsTab.allCases) { t in
                    let on = win.tab == t
                    Label { Text(t.title).foregroundStyle(on ? Ink.onAccent : Ink.ink).fontWeight(on ? .semibold : .regular) } icon: { Image(systemName: t.symbol).foregroundStyle(on ? Ink.onAccent : Ink.accent).frame(width: 22, height: 16) }
                        .listRowBackground(RoundedRectangle(cornerRadius: 9).fill(on ? Ink.accent : .clear).padding(.horizontal, 10)).tag(t)
                }
            }
            .background(PlainSelection()).background(Ink.veil.ignoresSafeArea()).safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 8) }
            .frame(minWidth: 232).navigationSplitViewColumnWidth(min: 232, ideal: 232, max: 280).toolbar(removing: .sidebarToggle)
        } detail: {
            ZStack {
                TimelineView(.everyMinute) { t in
                    InkBackground(inks: .make(dark: scheme == .dark, time: TimeOfDay(hour: Calendar.current.component(.hour, from: t.date)), palette: Look.shared.palette), scene: Look.shared.backdrop, tune: Look.shared.tune(dark: scheme == .dark))
                }.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(win.tab.title).font(.system(size: 30, weight: .bold)).tracking(-0.4).foregroundStyle(Ink.ink).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                        if session.signedIn || win.tab == .look { page } else { Panel(title: "Sign in first") { Say("Sign in from CourseLoad's main window, then come back here.") } }
                    }
                    .frame(maxWidth: 720, alignment: .leading).padding(.horizontal, 26).padding(.top, 6).padding(.bottom, 40).frame(maxWidth: .infinity)
                }
                .scrollIndicators(.never).modifier(EdgeFade()).id(win.tab)
            }
            .overlay(alignment: .bottom) { NoticeBar().animation(.snappy, value: store.notice) }
        }
        .environment(nav).buttonStyle(ClearGlass()).tint(Ink.accent)
    }
    @ViewBuilder private var page: some View {
        switch win.tab {
        case .look: LookTab()
        case .semesters: SemestersTab()
        case .school: SchoolTab()
        case .templates: TemplatesTab()
        case .recordings: RecordingsTab()
        case .notes: ObsidianTab()
        case .claude: ClaudeTab()
        case .digest: RemindersTab()
        case .account: AccountTab()
        case .server: ServerTab()
        }
    }
}
