import Foundation
import WebKit

/// One sign-in for both designs. You sign in on the website's page (design A) and the
/// server's cookie holds the same token the shared data code sends, so this watches the
/// cookie and passes it on. Signing out there signs out here.
@MainActor
final class Session: NSObject, ObservableObject, WKHTTPCookieStoreObserver {
    static let shared = Session()
    @Published private(set) var signedIn = false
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
        guard token != SharedStore.token else { return }
        let was = signedIn
        SharedStore.token = token
        signedIn = token != nil
        if signedIn { await Store.shared.load() } else if was { SharedStore.signOut(); Store.shared.signedOut(); ClassData.clear() }
    }

    /// A cookie for "example.com" also covers "courseload.example.com".
    nonisolated static func covers(_ domain: String, _ host: String) -> Bool {
        let d = domain.hasPrefix(".") ? String(domain.dropFirst()) : domain
        return host == d || host.hasSuffix("." + d)
    }
}
