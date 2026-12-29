import AppKit
import UniformTypeIdentifiers
import WebKit

/// The main window: CourseLoad itself, in a web view, plus what a browser
/// would normally do for it (dialogs, file pickers, downloads, outside links).
@MainActor
final class WebWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    let window: NSWindow
    let webView: WKWebView
    private let bridge = Bridge()
    private var downloads: [ObjectIdentifier: URL] = [:]

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        let ucc = WKUserContentController()
        ucc.addUserScript(Bridge.userScript(version: AppModel.shared.version))
        config.userContentController = ucc
        // Pages can tell they're in the app from the user agent too.
        config.applicationNameForUserAgent = "CourseLoadMac/\(AppModel.shared.version)"
        webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 820),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "CourseLoad"
        // No separate title bar: the traffic lights sit on a strip the same
        // color as the page (the page reports its color through the bridge).
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(srgbRed: 241 / 255, green: 238 / 255, blue: 230 / 255, alpha: 1)
        window.minSize = NSSize(width: 380, height: 500)
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        if !window.setFrameUsingName("CourseLoadMain") { window.center() }
        window.setFrameAutosaveName("CourseLoadMain")
        super.init()
        ucc.addScriptMessageHandler(bridge, contentWorld: .page, name: Bridge.name)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.delegate = self
        AppModel.shared.webView = webView
    }

    /// "241 238 230" (the page's --paper color) -> window background.
    func setBackground(rgb: String) {
        let n = rgb.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
        guard n.count >= 3 else { return }
        window.backgroundColor = NSColor(srgbRed: n[0] / 255, green: n[1] / 255, blue: n[2] / 255, alpha: 1)
        // Dark themes get light traffic-light outlines and a dark window frame.
        let lum = 0.2126 * n[0] + 0.7152 * n[1] + 0.0722 * n[2]
        window.appearance = NSAppearance(named: lum < 128 ? .darkAqua : .aqua)
    }

    func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func load(path: String) {
        guard let base = AppModel.shared.serverURL, let url = URL(string: path, relativeTo: base) else { return }
        webView.load(URLRequest(url: url))
    }

    /// A strip across the top while design B borrows this window for a page it doesn't have yet.
    func markForB(_ on: Bool) {
        if on == (mark != nil) { return }
        if let m = mark, let i = window.titlebarAccessoryViewControllers.firstIndex(of: m) { window.removeTitlebarAccessoryViewController(at: i); mark = nil; return }
        let text = NSTextField(labelWithString: "Not in design B yet")
        text.font = .systemFont(ofSize: 12, weight: .medium)
        let back = NSButton(title: "Back to Design B", target: self, action: #selector(backToB))
        back.controlSize = .small
        let row = NSStackView(views: [text, back])
        row.spacing = 12
        row.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 6, right: 14)
        let m = NSTitlebarAccessoryViewController()
        m.view = row
        m.layoutAttribute = .bottom
        window.addTitlebarAccessoryViewController(m)
        mark = m
    }
    private var mark: NSTitlebarAccessoryViewController?
    @objc private func backToB() { window.orderOut(nil); DesignSwitch.show() }

    func loadHome() {
        guard let url = AppModel.shared.serverURL else { return }
        webView.load(URLRequest(url: url))
    }

    // Closing the window keeps the app (and any recording) running in the menu bar.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    // MARK: navigation

    private func isOurs(_ url: URL?) -> Bool {
        guard let url, let host = url.host else { return url?.scheme == "about" || url?.scheme == "blob" || url?.scheme == "data" }
        return host == AppModel.shared.serverURL?.host
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        if action.shouldPerformDownload { return (.download, preferences) }
        if let url = action.request.url, action.targetFrame?.isMainFrame ?? true, !isOurs(url) {
            NSWorkspace.shared.open(url)
            return (.cancel, preferences)
        }
        return (.allow, preferences)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if let http = response.response as? HTTPURLResponse,
           let disp = http.value(forHTTPHeaderField: "Content-Disposition"), disp.lowercased().hasPrefix("attachment") {
            return .download
        }
        return response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showOffline(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showOffline(error)
    }

    private func showOffline(_ error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled || ns.domain == "WebKitErrorDomain" { return }
        let addr = AppModel.shared.serverURL?.absoluteString ?? ""
        let html = """
        <html><body style="font: 15px -apple-system; color: #555; display: grid; place-items: center; height: 90vh; text-align: center">
        <div><h2 style="color:#222">Can't reach CourseLoad</h2><p>\(ns.localizedDescription)</p>
        <p style="color:#888">\(addr)</p>
        <p>Recording still works from the menu bar, and uploads wait until the server is back.</p>
        <button onclick="location.href='\(addr)'" style="font-size:15px;padding:6px 16px">Try again</button></div></body></html>
        """
        webView.loadHTMLString(html, baseURL: AppModel.shared.serverURL)
    }

    // MARK: downloads

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        var url = dir.appendingPathComponent(suggestedFilename)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        downloads[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let url = downloads.removeValue(forKey: ObjectIdentifier(download)) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: browser dialogs

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "OK")
        await a.beginSheetModal(for: window)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        return await a.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        let a = NSAlert()
        a.messageText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = defaultText ?? ""
        a.accessoryView = field
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        return await a.beginSheetModal(for: window) == .alertFirstButtonReturn ? field.stringValue : nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        return await panel.beginSheetModal(for: window) == .OK ? panel.urls : nil
    }

    // target=_blank links open in the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if isOurs(url) { webView.load(URLRequest(url: url)) } else { NSWorkspace.shared.open(url) }
        }
        return nil
    }
}
