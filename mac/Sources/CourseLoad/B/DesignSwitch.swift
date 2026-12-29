import AppKit
import SwiftUI

/// Design A is the website in a window; design B is the native one. A stays the default,
/// and View > Design switches between them.
@MainActor
enum DesignSwitch {
    enum Design: String { case a, b }
    static var current: Design { Design(rawValue: UserDefaults.standard.string(forKey: "design") ?? "") ?? .a }
    private(set) static var windows: [BWindow] = []
    private static var app: AppDelegate? { NSApp.delegate as? AppDelegate }

    /// Recording, uploads and transcripts belong to the app, not to a window, so they carry on.
    static func use(_ d: Design) {
        UserDefaults.standard.set(d.rawValue, forKey: "design")
        app?.main?.markForB(false)
        if d == .b { app?.main?.window.orderOut(nil); show() } else { windows.forEach { $0.window.close() }; app?.main?.show() }
    }

    /// The front design B window, or a new one.
    static func show() {
        if let w = front ?? windows.first { w.window.makeKeyAndOrderFront(nil); NSApp.activate() } else { newWindow() }
    }
    static func newWindow(_ page: Page = .today, tab: Bool = false) {
        let w = BWindow(page) { closed in windows.removeAll { $0 === closed } }
        if tab, let f = front { f.window.addTabbedWindow(w.window, ordered: .above) } else if let f = front { w.window.setFrameTopLeftPoint(NSPoint(x: f.window.frame.minX + 28, y: f.window.frame.maxY - 28)) }
        windows.append(w)
        w.window.makeKeyAndOrderFront(nil); NSApp.activate()
    }
    /// The design B window in front, if that's what's in front.
    static var front: BWindow? { windows.first { $0.window.isKeyWindow } ?? windows.first { $0.window.isMainWindow } }

    /// Opens a web address's page in design B. False if B doesn't have it.
    static func open(_ path: String) -> Bool {
        guard let u = URLComponents(string: path) else { return false }
        let parts = u.path.split(separator: "/").map(String.init), q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        show()
        guard let nav = (front ?? windows.last)?.nav else { return false }
        switch (parts.first, parts.dropFirst().first) {
        case (nil, _): nav.go(.today)
        case ("week", _): nav.go(.week)
        case ("day", _): nav.go(.day)
        case ("record", _): if AppModel.shared.recorder.state == .idle { nav.recordClass = q["class"] ?? q["class_id"]; nav.recording = true }
        case ("recordings", nil): nav.go(.recordings)
        case ("recordings", let id?): nav.seek = q["t"].flatMap(Double.init); nav.go(.lecture(id))
        case ("notes", let id): if let id { nav.note = id }; nav.go(.notes)
        case ("assignments", let id?): if let a = Store.shared.assignment(id) { nav.show(a) } else { nav.go(.work(id)) }
        default: return false
        }
        return true
    }

    /// A page B doesn't have yet, in the website's window, marked so it's clear why it looks different.
    static func openInA(_ path: String) {
        guard let main = app?.main else { return }
        main.markForB(current == .b)
        main.load(path: path)
        main.show()
    }
}

@MainActor
final class BWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let nav: Navigator
    private let onClose: (BWindow) -> Void

    init(_ page: Page, onClose: @escaping (BWindow) -> Void) {
        nav = Navigator(page)
        self.onClose = onClose
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 840),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        let host = NSHostingController(rootView: RootView().environment(nav))
        host.sceneBridgingOptions = [.toolbars]
        window.contentViewController = host
        window.title = "CourseLoad"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingIdentifier = "CourseLoadB"
        window.setContentSize(NSSize(width: 1320, height: 840))
        if !window.setFrameUsingName("CourseLoadB") { window.center() }
        window.setFrameAutosaveName("CourseLoadB")
        window.delegate = self
    }
    /// Undo and redo in the Edit menu work on this window's own changes.
    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { nav.undo }
    func windowWillClose(_ n: Notification) { onClose(self) }
}
