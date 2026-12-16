import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var main: WebWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = AppDelegate.buildMenu()
        Notifier.shared.setUp()
        let model = AppModel.shared
        let w = WebWindow()
        main = w
        MenuBar.shared = MenuBar()
        if model.serverURL == nil { askForServer(first: true) }
        w.loadHome()
        w.show()
        model.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        main?.show()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let m = AppModel.shared
        if m.recorder.state != .idle {
            let a = NSAlert()
            a.messageText = "Stop recording and quit?"
            a.informativeText = "What you've recorded so far is kept and uploads next time CourseLoad opens."
            a.addButton(withTitle: "Stop and Quit")
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
            m.recorder.stop()
        }
        if m.engine.status == .transcribing {
            Task {
                await m.engine.stopCurrent()
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
        return .terminateNow
    }

    /// Ask for the CourseLoad address (e.g. https://courseload.example.com).
    func askForServer(first: Bool = false) {
        let a = NSAlert()
        a.messageText = first ? "Welcome to CourseLoad" : "CourseLoad address"
        a.informativeText = "Enter the address you open CourseLoad at in your browser."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = "https://courseload.example.com"
        field.stringValue = AppModel.shared.serverURL?.absoluteString ?? ""
        a.accessoryView = field
        a.addButton(withTitle: "Save")
        if !first { a.addButton(withTitle: "Cancel") }
        a.window.initialFirstResponder = field
        guard a.runModal() == .alertFirstButtonReturn else { return }
        var text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        if let url = URL(string: text), url.host != nil {
            AppModel.shared.serverURL = url
            main?.loadHome()
        } else if first {
            askForServer(first: true)
        }
    }

    @objc func actualSize() { main?.webView.pageZoom = 1 }
    @objc func zoomIn() { if let w = main?.webView { w.pageZoom = min(w.pageZoom + 0.1, 3) } }
    @objc func zoomOut() { if let w = main?.webView { w.pageZoom = max(w.pageZoom - 0.1, 0.5) } }
    @objc func changeServer(_ sender: Any?) { askForServer(first: false) }
    @objc func reload() { main?.webView.reload() }
    @objc func goBack() { main?.webView.goBack() }
    @objc func goForward() { main?.webView.goForward() }
    @objc func goHome() { main?.loadHome() }
    @objc func showMain() { main?.show() }
    @objc func newRecording() { AppModel.shared.open(path: "/record") }

    static func buildMenu() -> NSMenu {
        let bar = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }
            top.submenu = m
            bar.addItem(top)
        }
        func item(_ t: String, _ a: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods
            return i
        }
        sub("CourseLoad", [
            item("About CourseLoad", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            .separator(),
            item("CourseLoad Address…", #selector(AppDelegate.changeServer(_:)), ","),
            .separator(),
            item("Hide CourseLoad", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            item("Quit CourseLoad", #selector(NSApplication.terminate(_:)), "q"),
        ])
        sub("File", [
            item("New Recording", #selector(AppDelegate.newRecording), "n", [.command, .shift]),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        // Without these, copy and paste don't work in the page.
        sub("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        sub("View", [
            item("Reload", #selector(AppDelegate.reload), "r"),
            item("Actual Size", #selector(AppDelegate.actualSize), "0"),
            item("Zoom In", #selector(AppDelegate.zoomIn), "+"),
            item("Zoom Out", #selector(AppDelegate.zoomOut), "-"),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        sub("Go", [
            item("Back", #selector(AppDelegate.goBack), "["),
            item("Forward", #selector(AppDelegate.goForward), "]"),
            item("Home", #selector(AppDelegate.goHome), "h", [.command, .shift]),
        ])
        sub("Window", [
            item("CourseLoad", #selector(AppDelegate.showMain), "1"),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
        ])
        return bar
    }
}

let app = NSApplication.shared
// The process starts on the main thread; kept as a global because NSApp.delegate is weak.
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
