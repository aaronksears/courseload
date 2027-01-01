import AppKit
import CoreSpotlight
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var main: WebWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = AppDelegate.buildMenu()
        DockIcon.match()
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

    /// Opening something you found with the Mac's search.
    func application(_ app: NSApplication, continue activity: NSUserActivity, restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        guard activity.activityType == CSSearchableItemActionType, let path = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return false }
        AppModel.shared.open(path: path)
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
    @objc func showSettings() { SettingsWindow.shared.show() }
    @objc func reload() { if DesignSwitch.front != nil { Task { await Store.shared.load() } } else { main?.webView.reload() } }
    @objc func goBack() { if let b = DesignSwitch.front { b.nav.back() } else { main?.webView.goBack() } }
    @objc func goForward() { if let b = DesignSwitch.front { b.nav.forward() } else { main?.webView.goForward() } }
    @objc func goHome() { if let b = DesignSwitch.front { b.nav.go(.today) } else { main?.loadHome() } }
    @objc func showMain() { if DesignSwitch.current == .b { DesignSwitch.show() } else { main?.show() } }
    @objc func jump() { if DesignSwitch.current == .b { DesignSwitch.roomy().nav.jumping.toggle() } }
    @objc func toggleSidebarB() { if let n = DesignSwitch.front?.nav { withAnimation { n.sidebar = n.sidebar == .detailOnly ? .all : .detailOnly } } }
    @objc func format(_ sender: NSMenuItem) {
        guard let t = DesignSwitch.front?.nav.tools else { return }
        if sender.tag < AppDelegate.tools.count { t.apply(AppDelegate.tools[sender.tag].tool) } else { t.mark(sender.tag == AppDelegate.tools.count ? .code : .math) }
    }
    static let tools: [(name: String, tool: NoteMarkdown.Tool, key: String, mods: NSEvent.ModifierFlags)] = [
        ("Bold", .bold, "b", .command), ("Italic", .italic, "i", .command), ("Highlight", .highlight(.yellow), "h", [.command, .control]), ("Heading", .heading, "1", [.command, .option]),
        ("Bulleted List", .bullet, "8", [.command, .shift]), ("Numbered List", .number, "7", [.command, .shift]), ("Checklist", .task, "l", [.command, .shift]),
    ]
    func validateMenuItem(_ i: NSMenuItem) -> Bool {
        let nav = DesignSwitch.front?.nav
        switch i.action {
        case #selector(format(_:)): return nav?.tools != nil
        case #selector(nextTab), #selector(lastTab): return (DesignSwitch.front?.tabs.list.count ?? 0) > 1
        case #selector(toggleSunday): i.state = WeekPage.sunday ? .on : .off; return true
        case #selector(closeTab): i.title = (DesignSwitch.front?.tabs.list.count ?? 0) > 1 ? "Close Tab" : "Close Window"; return true
        case #selector(toggleSidebarB): i.title = nav?.sidebar == .detailOnly ? "Show Sidebar" : "Hide Sidebar"; return nav?.small == false
        default: return true
        }
    }
    @objc func newNote() {
        guard DesignSwitch.current == .b else { return }
        let nav = DesignSwitch.roomy().nav
        nav.go(.notes)
        if let id = NoteStore.shared.create(classId: nil, term: NoteStore.shared.currentTerm, today: Day.today) { nav.naming = true; nav.note = id }
    }
    @objc func newAssignment() { if DesignSwitch.current == .b { DesignSwitch.roomy().nav.adding = true } }
    @objc func newClass() { if DesignSwitch.current == .b { DesignSwitch.roomy().nav.classForm = "" } }
    @objc func newBWindow() { DesignSwitch.newWindow() }
    @objc func newBTab() { DesignSwitch.newWindow(tab: true) }
    @objc func nextTab() { DesignSwitch.front?.tabs.step(1) }
    @objc func lastTab() { DesignSwitch.front?.tabs.step(-1) }
    /// Command-W closes the tab you're in, or the window when it has just the one.
    @objc func closeTab() { if let b = DesignSwitch.front, b.window.isKeyWindow, b.tabs.list.count > 1 { withAnimation(.snappy(duration: 0.25)) { b.tabs.close(b.nav) } } else { NSApp.keyWindow?.performClose(nil) } }
    @objc func toggleSunday() { UserDefaults.standard.set(!WeekPage.sunday, forKey: "b.week.sunday") }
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
            DesignSwitch.current == .b ? item("Settings…", #selector(AppDelegate.showSettings), ",") : item("CourseLoad Address…", #selector(AppDelegate.changeServer(_:)), ","),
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
            item("New Class…", #selector(AppDelegate.newClass), ""),
        ] : []) + [
            item("New Recording", #selector(AppDelegate.newRecording), "n", [.command, .shift]),
        ] + (b ? [item("Close Tab", #selector(AppDelegate.closeTab), "w"), item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift])]
            : [item("Close Window", #selector(NSWindow.performClose(_:)), "w")]))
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
        if b {
            sub("Format", tools.enumerated().map { i, t in let m = item(t.name, #selector(AppDelegate.format(_:)), t.key, t.mods); m.tag = i; return m } + [
                { let m = item("Code", #selector(AppDelegate.format(_:)), "e"); m.tag = tools.count; return m }(),
                { let m = item("Formula", #selector(AppDelegate.format(_:)), "e", [.command, .shift]); m.tag = tools.count + 1; return m }(),
            ])
        }
        let design = NSMenuItem(title: "Style", action: nil, keyEquivalent: "")
        design.submenu = NSMenu(title: "Style")
        for (title, d) in [("Classic", DesignSwitch.Design.a), ("Liquid Glass", .b)] {
            let i = item(title, #selector(AppDelegate.useDesign(_:)), "")
            i.representedObject = d.rawValue
            i.state = DesignSwitch.current == d ? .on : .off
            design.submenu?.addItem(i)
        }
        sub("View", [design, .separator(),
            item("Reload", #selector(AppDelegate.reload), "r"),
        ] + (b ? [item("Hide Sidebar", #selector(AppDelegate.toggleSidebarB), "s", [.command, .control]), item("Show Sunday in Week", #selector(AppDelegate.toggleSunday), "")] : [
            item("Actual Size", #selector(AppDelegate.actualSize), "0"),
            item("Zoom In", #selector(AppDelegate.zoomIn), "+"),
            item("Zoom Out", #selector(AppDelegate.zoomOut), "-"),
        ]) + [
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        let pages = Page.main.enumerated().map { i, p in
            let m = item(p.title, #selector(AppDelegate.goToPage(_:)), "\(i + 1)")
            m.tag = i
            return m
        }
        sub("Go", (b ? [item("Search or Go To…", #selector(AppDelegate.jump), "k"), .separator()] + pages + [.separator()] : []) + [
            item("Back", #selector(AppDelegate.goBack), "["),
            item("Forward", #selector(AppDelegate.goForward), "]"),
            item("Home", #selector(AppDelegate.goHome), "h", [.command, .shift]),
        ])
        sub("Window", [
            item("CourseLoad", #selector(AppDelegate.showMain), b ? "" : "1"),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
        ] + (b ? [.separator(), item("Next Tab", #selector(AppDelegate.nextTab), "\t", .control), item("Previous Tab", #selector(AppDelegate.lastTab), "\t", [.control, .shift])] : []))
        return bar
    }
}

let app = NSApplication.shared
// The process starts on the main thread; kept as a global because NSApp.delegate is weak.
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
