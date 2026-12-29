import AppKit
import Foundation
import WebKit

/// Settings and shared objects for the whole app.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var serverURL: URL? {
        didSet { UserDefaults.standard.set(serverURL?.absoluteString, forKey: "serverURL") }
    }
    /// The repository the app was built from, used to rebuild it on update.
    @Published var repoPath: String {
        didSet { UserDefaults.standard.set(repoPath, forKey: "repoPath") }
    }

    let api = API()
    lazy var recorder = Recorder(api: api)
    lazy var uploader = Uploader(api: api)
    lazy var engine = Engine(api: api)
    lazy var updater = Updater()
    weak var webView: WKWebView?

    let version: String = Bundle.main.object(forInfoDictionaryKey: "CourseLoadMacVersion") as? String ?? "dev"

    nonisolated static var supportDir: URL {
        AppGroup.folder
    }

    private init() {
        if let s = UserDefaults.standard.string(forKey: "serverURL"), let u = URL(string: s) {
            serverURL = u
        }
        let built = Bundle.main.object(forInfoDictionaryKey: "CourseLoadRepoPath") as? String ?? ""
        repoPath = UserDefaults.standard.string(forKey: "repoPath") ?? built
    }

    func start() {
        api.model = self
        Session.shared.start()
        uploader.start()
        engine.start()
        HotKeys.shared.register()
        ClassReminders.shared.start(api: api)
        ObsidianSync.shared.start(api: api)
        VaultSync.shared.start(api: api)
        MorningDigest.shared.start(api: api)
        DueSoonMenu.shared.start(api: api)
        Spotlight.shared.start()
    }

    /// Show the main window and open a page of CourseLoad in it.
    func open(path: String) {
        if DesignSwitch.current == .b {
            if path.isEmpty { DesignSwitch.show() } else if !DesignSwitch.open(path) { DesignSwitch.show() }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        for w in NSApp.windows where w.canBecomeMain { w.makeKeyAndOrderFront(nil) }
        guard let base = serverURL, let web = webView else { return }
        if let url = URL(string: path, relativeTo: base) {
            web.load(URLRequest(url: url))
        }
    }

    /// Tell the CourseLoad page about native state changes.
    func emit(_ type: String, _ payload: [String: Any]) {
        if type == "notice", DesignSwitch.current == .b, let t = payload["text"] as? String { Store.shared.say(t) }
        if type == "obsidian" || type == "vaults" { objectWillChange.send() } // design B's settings
        guard let web = webView else { return }
        var detail = Bridge.plain(payload) as? [String: Any] ?? [:]
        detail["type"] = type
        guard let data = try? JSONSerialization.data(withJSONObject: detail),
              let json = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.dispatchEvent(new CustomEvent('courseload-native', { detail: \(json) }))")
    }
}
