import Foundation
import WebKit

/// One sign-in for both designs. You sign in on the website's page (design A) and the
/// server's cookie holds the same token the shared data code sends, so this watches the
/// cookie and passes it on. Signing out there signs out here.
@MainActor
final class Session: NSObject, ObservableObject, WKHTTPCookieStoreObserver {
    static let shared = Session()
    @Published private(set) var signedIn = false
    /// Whether the saved sign-in has been looked up yet, so the sign-in form doesn't flash by at launch.
    @Published private(set) var checked = false
    private let jar = WKWebsiteDataStore.default().httpCookieStore

    func start() {
        jar.add(self)
        Task { await read() }
    }

    nonisolated func cookiesDidChange(in store: WKHTTPCookieStore) {
        Task { @MainActor in await self.read() }
    }

    func read() async {
        let host = AppModel.shared.serverURL?.host ?? ""
        let cookies = await jar.allCookies()
        let token = cookies.first { $0.name == "hwt_session" && !host.isEmpty && Session.covers($0.domain, host) }?.value
        if !checked { checked = true }
        guard token != SharedStore.token else { return }
        let was = signedIn
        SharedStore.token = token
        signedIn = token != nil
        if signedIn { await Store.shared.load(); await LookStore.shared.load() } else if was { SharedStore.signOut(); Store.shared.signedOut(); ClassData.clear(); FileShelf.clear(); FileCache.clear() }
    }

    /// Keeps a sign-in made here, where the website looks for it too.
    func signIn(_ token: String) async {
        guard let url = AppModel.shared.serverURL, let host = url.host else { return }
        var p: [HTTPCookiePropertyKey: Any] = [.name: "hwt_session", .value: token, .domain: host, .path: "/", .maximumAge: "\(365 * 86400)", .version: "1", .sameSitePolicy: HTTPCookieStringPolicy.sameSiteLax.rawValue, HTTPCookiePropertyKey("HttpOnly"): "TRUE"]
        if url.scheme == "https" { p[.secure] = "TRUE" }
        guard let c = HTTPCookie(properties: p) else { return }
        await jar.setCookie(c)
        await read()
        if signedIn { DesignSwitch.freshenA() }
    }

    /// Signs out both designs. Whatever happens on the server, this Mac forgets the sign-in.
    func signOut() async {
        _ = try? await APIClient.shared?.send("POST", "/auth/logout")
        let host = AppModel.shared.serverURL?.host ?? ""
        for c in await jar.allCookies() where c.name == "hwt_session" && Session.covers(c.domain, host) { await jar.deleteCookie(c) }
        await read()
    }

    /// A cookie for "example.com" also covers "courseload.example.com".
    nonisolated static func covers(_ domain: String, _ host: String) -> Bool {
        let d = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return host == d || host.hasSuffix("." + d)
    }
}
