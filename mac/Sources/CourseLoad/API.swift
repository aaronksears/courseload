import Foundation
import WebKit

enum MacAPIError: LocalizedError {
    case notSignedIn
    case noServer
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Sign in to CourseLoad in the app window first."
        case .noServer: return "Set your CourseLoad address first."
        case .http(let code, let detail): return detail.isEmpty ? "Server error \(code)" : detail
        }
    }
}

/// Talks to the CourseLoad server with the same sign-in as the app window:
/// the session cookie is read from the web view's cookie store.
final class API: @unchecked Sendable {
    weak var model: AppModel?
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 600
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()

    @MainActor private func base() throws -> URL {
        guard let u = model?.serverURL else { throw MacAPIError.noServer }
        return u
    }

    /// "/recordings" -> https://<server>/api/recordings
    @MainActor private func apiURL(_ path: String) throws -> URL {
        let b = try base()
        guard let url = URL(string: "/api" + path, relativeTo: b)?.absoluteURL else { throw MacAPIError.noServer }
        return url
    }

    @MainActor private func cookieHeader(for url: URL) async -> String? {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
            store.getAllCookies { cont.resume(returning: $0) }
        }
        let host = url.host ?? ""
        let mine = cookies.filter { c in
            let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
            return host == d || host.hasSuffix("." + d)
        }
        guard !mine.isEmpty else { return nil }
        return mine.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    struct Response {
        let status: Int
        let data: Data
        var json: Any? { try? JSONSerialization.jsonObject(with: data) }
        var dict: [String: Any] { json as? [String: Any] ?? [:] }
        var list: [[String: Any]] { json as? [[String: Any]] ?? [] }
    }

    /// One request. Throws on network errors and on 401; other statuses are returned.
    @discardableResult
    func request(_ method: String, _ path: String, json: Any? = nil, body: Data? = nil,
                 contentType: String? = nil) async throws -> Response {
        let url = try await apiURL(path)
        guard let header = await cookieHeader(for: url) else { throw MacAPIError.notSignedIn }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(header, forHTTPHeaderField: "Cookie")
        req.setValue("CourseLoad-Mac", forHTTPHeaderField: "User-Agent")
        if let json {
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            req.httpBody = body
            req.setValue(contentType ?? "application/octet-stream", forHTTPHeaderField: "Content-Type")
        }
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw MacAPIError.notSignedIn }
        return Response(status: status, data: data)
    }

    /// Like request, but any status other than 2xx throws with the server's message.
    @discardableResult
    func ok(_ method: String, _ path: String, json: Any? = nil) async throws -> Response {
        let r = try await request(method, path, json: json)
        guard (200..<300).contains(r.status) else {
            throw MacAPIError.http(r.status, r.dict["detail"] as? String ?? "")
        }
        return r
    }

    /// Download a file (recording audio) to a local path.
    func download(_ path: String, to dest: URL) async throws {
        let url = try await apiURL(path)
        guard let header = await cookieHeader(for: url) else { throw MacAPIError.notSignedIn }
        var req = URLRequest(url: url)
        req.setValue(header, forHTTPHeaderField: "Cookie")
        let (tmp, resp) = try await session.download(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw MacAPIError.http(status, "Couldn't download the audio") }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
    }
}
