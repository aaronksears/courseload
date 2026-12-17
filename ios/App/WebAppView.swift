import SwiftUI
import UIKit
import WebKit

/// The whole CourseLoad site (planner, assignments, classes, study guides, Settings)
/// inside the app, signed in with the app's own token so there's no second sign-in.
struct WebAppView: View {
    @StateObject private var web = WebApp.shared

    var body: some View {
        WebViewHost(webView: web.webView)
            .background(Theme.paper.ignoresSafeArea())
            .overlay {
                if let error = web.error {
                    VStack(spacing: 12) {
                        Text("CourseLoad didn't load").font(.headline).foregroundStyle(Theme.ink)
                        Text(error).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        Button("Try again") { web.reload() }.buttonStyle(.borderedProminent).tint(Theme.accent)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.paper)
                }
            }
            .onAppear { web.loadIfNeeded() }
            .sheet(item: $web.shareFile) { file in ShareSheet(items: [file.url]) }
    }
}

/// One web view for the app's whole life, so switching tabs keeps your place.
@MainActor
final class WebApp: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    static let shared = WebApp()

    struct SharedFile: Identifiable { let id = UUID(); let url: URL }

    @Published var error: String?
    @Published var shareFile: SharedFile?
    let webView: WKWebView
    private var loadedFor: String?
    private var downloads: [ObjectIdentifier: URL] = [:]

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .clear
        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulled(_:)), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
    }

    /// Load the site once per sign-in. The app's token is the same kind of token the
    /// site keeps in its session cookie, so handing it over signs the site in too.
    func loadIfNeeded() {
        guard let server = SharedStore.serverURL, let token = SharedStore.token, !token.isEmpty else { return }
        let key = server.absoluteString + token
        guard loadedFor != key else { return }
        loadedFor = key
        error = nil
        guard let host = server.host,
              let cookie = HTTPCookie(properties: [
                .name: "hwt_session", .value: token, .domain: host, .path: "/",
                .secure: server.scheme == "https" ? "TRUE" : "FALSE",
                .expires: Date().addingTimeInterval(365 * 24 * 3600),
              ]) else { return }
        webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { [weak self] in
            self?.webView.load(self?.request(server) ?? URLRequest(url: server))
        }
    }

    func reload() {
        error = nil
        if webView.url == nil { loadedFor = nil; loadIfNeeded() } else { webView.reload() }
    }

    /// Forget the site's sign-in, for Sign out in the app.
    func signOut() {
        loadedFor = nil
        let store = webView.configuration.websiteDataStore.httpCookieStore
        store.getAllCookies { cookies in
            for c in cookies where c.name == "hwt_session" { store.delete(c) }
        }
        webView.loadHTMLString("", baseURL: nil)
    }

    /// The first request carries the Cloudflare Access service token, if one is set;
    /// Cloudflare then sets its own cookie for the rest of the visit.
    private func request(_ url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        let id = SharedStore.accessClientId, secret = SharedStore.accessClientSecret
        if !id.isEmpty, !secret.isEmpty {
            req.setValue(id, forHTTPHeaderField: "CF-Access-Client-Id")
            req.setValue(secret, forHTTPHeaderField: "CF-Access-Client-Secret")
        }
        return req
    }

    @objc private func pulled(_ sender: UIRefreshControl) {
        reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sender.endRefreshing() }
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .allow }
        if action.shouldPerformDownload { return .download }
        // Links to other sites (Canvas, Learning Suite, docs) open in Safari.
        // (Redirects, such as a Cloudflare sign-in, stay here.)
        let tapped = action.navigationType == .linkActivated || action.targetFrame == nil
        if tapped, let host = url.host, host != SharedStore.serverURL?.host, ["http", "https"].contains(url.scheme ?? "") {
            await UIApplication.shared.open(url)
            return .cancel
        }
        if ["mailto", "tel", "sms"].contains(url.scheme ?? "") {
            await UIApplication.shared.open(url)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        // Zips, PDFs and other files the site sends as attachments become downloads.
        if let http = response.response as? HTTPURLResponse,
           (http.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased().contains("attachment") {
            return .download
        }
        return response.canShowMIMEType ? .allow : .download
    }

    /// Links that open a new window (target=_blank) open here instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if url.host == SharedStore.serverURL?.host { webView.load(URLRequest(url: url)) } else { UIApplication.shared.open(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { error = nil }

    private func failed(_ e: Error) {
        let ns = e as NSError
        if ns.code == NSURLErrorCancelled || ns.domain == "WebKitErrorDomain" { return }
        if webView.url == nil || webView.url?.absoluteString == "about:blank" { error = e.localizedDescription }
    }

    // MARK: Downloads: saved to a temporary file, then offered in the share sheet

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(suggestedFilename.isEmpty ? "download" : suggestedFilename)
        downloads[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let url = downloads.removeValue(forKey: ObjectIdentifier(download)) { shareFile = SharedFile(url: url) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
        self.error = nil
    }
}

private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
