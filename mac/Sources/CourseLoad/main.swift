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
        if DesignSwitch.current == .b { DesignSwitch.show() } else { w.show() }
        model.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showMain()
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
    @objc func reload() { if DesignSwitch.front != nil { Task { await Store.shared.load() } } else { main?.webView.reload() } }
    @objc func goBack() { if let b = DesignSwitch.front { b.nav.back() } else { main?.webView.goBack() } }
    @objc func goForward() { if let b = DesignSwitch.front { b.nav.forward() } else { main?.webView.goForward() } }
    @objc func goHome() { if let b = DesignSwitch.front { b.nav.go(.today) } else { main?.loadHome() } }
    @objc func showMain() { if DesignSwitch.current == .b { DesignSwitch.show() } else { main?.show() } }
    @objc func jump() { DesignSwitch.front?.nav.jumping.toggle() }
    @objc func newNote() {
        guard let nav = DesignSwitch.front?.nav else { return }
        nav.go(.notes)
        if let id = NoteStore.shared.create(classId: nil, term: NoteStore.shared.currentTerm, today: Day.today) { nav.naming = true; nav.note = id }
    }
    @objc func newAssignment() { DesignSwitch.front?.nav.adding = true }
    @objc func newBWindow() { DesignSwitch.newWindow() }
    @objc func newBTab() { DesignSwitch.newWindow(tab: true) }
    /// The + in the tab bar.
    @objc func newWindowForTab(_ sender: Any?) { newBTab() }
    @objc func goToPage(_ sender: NSMenuItem) { DesignSwitch.front?.nav.go(Page.main[sender.tag]) }
    @objc func useDesign(_ sender: NSMenuItem) {
        guard let d = (sender.representedObject as? String).flatMap(DesignSwitch.Design.init) else { return }
        DesignSwitch.use(d)
        NSApp.mainMenu = AppDelegate.buildMenu()
    }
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
        let b = DesignSwitch.current == .b
        sub("File", (b ? [
            item("New Window", #selector(AppDelegate.newBWindow), "n"),
            item("New Tab", #selector(AppDelegate.newBTab), "t"),
            item("New Assignment", #selector(AppDelegate.newAssignment), "a", [.command, .shift]),
            item("New Note", #selector(AppDelegate.newNote), "n", [.command, .option]),
        ] : []) + [
            item("New Recording", #selector(AppDelegate.newRecording), "n", [.command, .shift]),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w"),
        ])
        let find = item("Find in Note…", #selector(NSTextView.performTextFinderAction(_:)), "f")
        find.tag = NSTextFinder.Action.showFindInterface.rawValue
        // Without these, copy and paste don't work in the page.
        sub("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ] + (b ? [.separator(), find] : []))
        let design = NSMenuItem(title: "Design", action: nil, keyEquivalent: "")
        design.submenu = NSMenu(title: "Design")
        for (title, d) in [("A: the website's design", DesignSwitch.Design.a), ("B: Liquid Glass", .b)] {
            let i = item(title, #selector(AppDelegate.useDesign(_:)), "")
            i.representedObject = d.rawValue
            i.state = DesignSwitch.current == d ? .on : .off
            design.submenu?.addItem(i)
        }
        sub("View", [design, .separator(),
            item("Reload", #selector(AppDelegate.reload), "r"),
            item("Actual Size", #selector(AppDelegate.actualSize), "0"),
            item("Zoom In", #selector(AppDelegate.zoomIn), "+"),
            item("Zoom Out", #selector(AppDelegate.zoomOut), "-"),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        let pages = Page.main.enumerated().map { i, p in
            let m = item(p.title, #selector(AppDelegate.goToPage(_:)), "\(i + 1)")
            m.tag = i
            return m
        }
        sub("Go", (b ? [item("Go To…", #selector(AppDelegate.jump), "k"), .separator()] + pages + [.separator()] : []) + [
            item("Back", #selector(AppDelegate.goBack), "["),
            item("Forward", #selector(AppDelegate.goForward), "]"),
            item("Home", #selector(AppDelegate.goHome), "h", [.command, .shift]),
        ])
        sub("Window", [
            item("CourseLoad", #selector(AppDelegate.showMain), b ? "" : "1"),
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
