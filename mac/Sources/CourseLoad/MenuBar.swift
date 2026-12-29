import AppKit

/// The microphone icon in the menu bar: recording controls and transcription status,
/// available even when the window is closed.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    static var shared: MenuBar?
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var blink: Timer?

    override init() {
        super.init()
        menu.delegate = self
        item.menu = menu
        refresh()
    }

    func refresh() {
        let m = AppModel.shared
        let state = m.recorder.state
        let symbol: String
        switch state {
        case .recording: symbol = "record.circle.fill"
        case .paused: symbol = "pause.circle"
        case .idle: symbol = m.engine.status == .transcribing ? "waveform" : "mic"
        }
        let img = NSImage(systemSymbolName: symbol, accessibilityDescription: "CourseLoad")
        img?.isTemplate = state != .recording
        if state == .recording, let red = img?.withSymbolConfiguration(.init(paletteColors: [.systemRed])) {
            item.button?.image = red
        } else {
            item.button?.image = img
        }
        let urgent = DueSoonMenu.shared.urgentCount
        item.button?.title = state == .idle ? (urgent > 0 ? " \(urgent)" : "") : " " + RecordingClock.format(m.recorder.elapsed)
        item.button?.toolTip = state == .idle && urgent > 0 ? "\(urgent) due today or overdue" : "CourseLoad"
        item.button?.imagePosition = .imageLeading
        if state != .idle, blink == nil {
            blink = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                Task { @MainActor in MenuBar.shared?.refresh() }
            }
        } else if state == .idle {
            blink?.invalidate()
            blink = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = AppModel.shared
        let rec = m.recorder
        switch rec.state {
        case .idle:
            add("New recording…", #selector(newRecording), key: "")
        case .recording, .paused:
            let status = rec.state == .recording ? "Recording" : "Paused"
            let head = NSMenuItem(title: "\(status) · \(RecordingClock.format(rec.elapsed)) · \(rec.deviceName)", action: nil, keyEquivalent: "")
            head.isEnabled = false
            menu.addItem(head)
            add(rec.state == .recording ? "Pause  (⌃⌥P)" : "Resume  (⌃⌥P)", #selector(togglePause), key: "")
            add("Mark important  (⌃⌥M)", #selector(mark), key: "")
            add("Stop", #selector(stop), key: "")
            add("Show recorder", #selector(showRecorder), key: "")
        }
        menu.addItem(.separator())

        let e = m.engine
        let line: String
        switch e.status {
        case .transcribing:
            let title = e.current?["recording_title"] as? String ?? "a recording"
            line = "Transcribing \(title.isEmpty ? "a recording" : title) · \(e.progress)%"
        case .paused: line = e.reason
        case .installing: line = "Installing transcription… \(e.reason)"
        case .setupNeeded: line = "Transcription isn't set up yet"
        case .idle:
            let waiting = e.queue.filter { ($0["status"] as? String) == "waiting" }.count
            line = waiting == 0 ? "No transcripts waiting" : "\(waiting) waiting to transcribe"
        }
        let info = NSMenuItem(title: line, action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(info)
        if e.status == .paused { add("Transcribe now anyway", #selector(processNow), key: "") }
        if m.uploader.pendingBytes > 0 {
            let up = NSMenuItem(title: "Uploading \(ByteCountFormatter.string(fromByteCount: m.uploader.pendingBytes, countStyle: .file))",
                                action: nil, keyEquivalent: "")
            up.isEnabled = false
            menu.addItem(up)
        }
        menu.addItem(.separator())
        DueSoonMenu.shared.addItems(to: menu, target: self, action: #selector(openAssignment(_:)))
        DueSoonMenu.shared.refreshIfStale()
        menu.addItem(.separator())
        add("Open CourseLoad", #selector(openApp), key: "")
        add("Quit CourseLoad", #selector(quit), key: "q")
    }

    private func add(_ title: String, _ action: Selector, key: String) {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        menu.addItem(i)
    }

    @objc private func newRecording() { AppModel.shared.open(path: "/record") }
    @objc private func showRecorder() { AppModel.shared.open(path: "/record") }
    @objc private func togglePause() {
        let r = AppModel.shared.recorder
        r.state == .recording ? r.pause() : r.resume()
    }
    @objc private func mark() { Task { _ = await AppModel.shared.recorder.mark() } }
    @objc private func stop() { AppModel.shared.recorder.stop() }
    @objc private func processNow() { AppModel.shared.engine.processNow() }
    @objc private func openAssignment(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        AppModel.shared.open(path: "/assignments/\(id)")
    }
    @objc private func openApp() { AppModel.shared.open(path: "") }
    @objc private func quit() { NSApp.terminate(nil) }
}
