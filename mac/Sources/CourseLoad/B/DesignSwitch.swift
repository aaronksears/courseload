import AppKit
import SwiftUI

/// Design A is the website in a window; design B is the native one. A stays the default,
/// and View > Design switches between them.
@MainActor
enum DesignSwitch {
    enum Design: String { case a, b }
    static var current: Design { Design(rawValue: UserDefaults.standard.string(forKey: "design") ?? "") ?? .a }
    private(set) static var windows: [BWindow] = []
    /// Light, dark or like the Mac, on everything design B draws.
    static func dress() { let a = LookStore.shared.appearance; windows.forEach { $0.window.appearance = a }; SettingsWindow.shared.window?.appearance = a }
    /// The semester guide, over a main window.
    static func setup() { roomy().nav.setup = true }
    private static var app: AppDelegate? { NSApp.delegate as? AppDelegate }

    /// Recording, uploads and transcripts belong to the app, not to a window, so they carry on.
    static func use(_ d: Design) {
        UserDefaults.standard.set(d.rawValue, forKey: "design")
        DockIcon.match()
        MenuPanel.shared.close(); MenuBar.shared?.refresh(); Task { await Spotlight.shared.update() }
        if d == .b { app?.main?.window.orderOut(nil); show() } else { SettingsWindow.shared.close(); windows.forEach { $0.window.close() }; app?.main?.show() }
    }

    /// The front design B window, or a new one.
    static func show() {
        if let w = front ?? windows.first { w.window.makeKeyAndOrderFront(nil); NSApp.activate() } else { newWindow() }
    }
    static func newWindow(_ page: Page = .today, tab: Bool = false) {
        if tab, let f = front ?? windows.first, !f.nav.small { withAnimation(.snappy(duration: 0.25)) { f.tabs.add(Navigator(page)) }; f.window.makeKeyAndOrderFront(nil); return }
        let w = BWindow(page) { closed in windows.removeAll { $0 === closed } }
        if let f = front { w.window.setFrameTopLeftPoint(NSPoint(x: f.window.frame.minX + 28, y: f.window.frame.maxY - 28)) }
        windows.append(w)
        w.window.makeKeyAndOrderFront(nil); NSApp.activate()
    }
    /// A window with a sidebar, for going to pages: the front one, any other, or a new one.
    static func roomy() -> BWindow {
        if front?.nav.small != false, !windows.contains(where: { !$0.nav.small }) { newWindow() }
        let w = front.flatMap { $0.nav.small ? nil : $0 } ?? windows.last { !$0.nav.small }!
        w.window.makeKeyAndOrderFront(nil); NSApp.activate()
        return w
    }
    /// The design B window in front, if that's what's in front.
    static var front: BWindow? { windows.first { $0.window.isKeyWindow } ?? windows.first { $0.window.isMainWindow } }

    /// Opens a web address's page in design B. False if B doesn't have it.
    static func open(_ path: String) -> Bool {
        guard let u = URLComponents(string: path) else { return false }
        let parts = u.path.split(separator: "/").map(String.init), q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        let nav = roomy().nav
        switch (parts.first, parts.dropFirst().first) {
        case (nil, _): nav.go(.today)
        case ("week", _): nav.go(.week)
        case ("day", _): nav.go(.day)
        case ("record", _): if AppModel.shared.recorder.state == .idle { nav.recordClass = q["class"] ?? q["class_id"]; nav.recording = true }
        case ("recordings", nil): nav.go(.recordings)
        case ("recordings", let id?): nav.seek = q["t"].flatMap(Double.init); nav.go(.lecture(id))
        case ("notes", let id): if let id { nav.note = id }; nav.go(.notes)
        case ("assignments", let id?): if let a = Store.shared.assignment(id) { nav.show(a) } else { nav.go(.work(id)) }
        case ("classes", let id?):
            if let tab = q["tab"].flatMap(ClassPart.init(web:)) { nav.go(class: id, tab) } else { nav.go(.klass(id)) }
        case ("exams", let id?) where parts.last == "guide": nav.go(.guide(id))
        case ("lectures", let id?) where parts.count > 2: nav.lecture(id, parts[2])
        case ("settings", _): SettingsWindow.shared.show(SettingsTab(web: u.fragment ?? ""))
        case ("setup", _): nav.setup = true
        default: return false
        }
        return true
    }

    /// The website's window was on its sign-in page.
    static func freshenA() { app?.main?.load(path: "/") }
}

@MainActor
final class BWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let tabs: Tabs
    /// The tab you see.
    var nav: Navigator { tabs.now }
    private let onClose: (BWindow) -> Void

    init(_ page: Page, onClose: @escaping (BWindow) -> Void) {
        tabs = Tabs(Navigator(page))
        let small = switch page { case .work, .note: true; default: false }
        tabs.now.small = small
        let room = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
        let size = small ? NSSize(width: 580, height: min(720, room.height)) : NSSize(width: min(1440, room.width), height: min(900, room.height - 28))
        self.onClose = onClose
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        let host = NSHostingController(rootView: RootView().environment(tabs))
        host.sceneBridgingOptions = [.toolbars, .title]
        window.contentViewController = host
        window.title = "CourseLoad"
        window.appearance = LookStore.shared.appearance
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed // design B draws its own tabs
        window.setContentSize(size)
        if small { window.center() } else {
            if !window.setFrameUsingName("CourseLoadB") { window.center() }
            window.setFrameAutosaveName("CourseLoadB")
        }
        window.delegate = self
        lowerBar()
    }
    /// The Mac puts tall glass buttons almost against the window's top edge. This moves the bar and the window's own
    /// three buttons down a little, each time the Mac places them. If a later macOS arranges them differently,
    /// nothing happens and they stay where Apple puts them.
    private func lowerBar() {
        guard !window.styleMask.contains(.fullScreen), let close = window.standardWindowButton(.closeButton), let bar = close.superview else { return }
        let toolbar = bar.subviews.first { String(describing: type(of: $0)).contains("Toolbar") }
        guard let toolbar, bar.frame.height - toolbar.frame.height < 6 else { return }
        let parts = [toolbar] + [.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        for v in parts where !lowered.contains(v) {
            lowered.add(v); v.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(placed), name: NSView.frameDidChangeNotification, object: v)
        }
        for v in parts { lower(v) }
    }
    private let lowered = NSHashTable<NSView>.weakObjects()
    @objc private func placed(_ n: Notification) { if let v = n.object as? NSView, !window.styleMask.contains(.fullScreen) { lower(v) } }
    private func lower(_ v: NSView) {
        // Everything here is centered in the bar, so its own place says whether it's been moved yet.
        guard let bar = v.superview, abs(bar.frame.height - 52) < 1 else { return }
        let middle = (bar.frame.height - v.frame.height) / 2, y = middle + (bar.isFlipped ? 6 : -6)
        if abs(v.frame.minY - y) > 0.25 { v.setFrameOrigin(NSPoint(x: v.frame.minX, y: y)) }
    }
    func windowDidResize(_ n: Notification) { lowerBar() }
    func windowDidBecomeKey(_ n: Notification) { lowerBar() }
    func windowDidExitFullScreen(_ n: Notification) { lowerBar() }
    /// Undo and redo in the Edit menu work on this window's own changes.
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { nav.undo }
    func windowWillClose(_ n: Notification) { onClose(self) }
}
