import Foundation

enum APIError: LocalizedError {
    case notSignedIn
    case offline
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Sign in to CourseLoad first."
        case .offline: return "Can't reach your CourseLoad server right now."
        case .http(let code, let detail):
            if code == 401 { return "Your sign-in has expired. Sign in again in Settings." }
            if code == 403 && detail.isEmpty {
                return "The server refused the request. If your site is behind Cloudflare Access, add a service token in Settings."
            }
            return detail.isEmpty ? "Server error \(code)" : detail
        }
    }
}

/// Talks to the CourseLoad server with the app's sign-in token.
struct APIClient {
    var base: URL
    var token: String?

    static var shared: APIClient? {
        guard let base = SharedStore.serverURL else { return nil }
        return APIClient(base: base, token: SharedStore.token)
    }

    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 45
        c.timeoutIntervalForResource = 600
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    func url(_ path: String, query: [String: String] = [:]) -> URL {
        var comps = URLComponents(url: base.appendingPathComponent("api" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return comps.url!
    }

    func makeRequest(_ method: String, _ path: String, query: [String: String] = [:]) -> URLRequest {
        var req = URLRequest(url: url(path, query: query))
        req.httpMethod = method
        #if os(macOS)
        req.setValue("CourseLoad-Mac", forHTTPHeaderField: "User-Agent")
        #else
        req.setValue("CourseLoad-iPhone", forHTTPHeaderField: "User-Agent")
        #endif
        if let token, !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let id = SharedStore.accessClientId, secret = SharedStore.accessClientSecret
        if !id.isEmpty && !secret.isEmpty {
            req.setValue(id, forHTTPHeaderField: "CF-Access-Client-Id")
            req.setValue(secret, forHTTPHeaderField: "CF-Access-Client-Secret")
        }
        return req
    }

    struct Response {
        let status: Int
        let data: Data
        var ok: Bool { (200..<300).contains(status) }
        var dict: [String: Any] { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:] }
        var detail: String { dict["detail"] as? String ?? "" }
        func decode<T: Decodable>(_ t: T.Type) throws -> T { try JSONDecoder().decode(t, from: data) }
    }

    @discardableResult
    func send(_ method: String, _ path: String, query: [String: String] = [:], json: Any? = nil,
              body: Data? = nil, contentType: String? = nil) async throws -> Response {
        var req = makeRequest(method, path, query: query)
        if let json {
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let body {
            req.httpBody = body
            req.setValue(contentType ?? "application/octet-stream", forHTTPHeaderField: "Content-Type")
        }
        let data: Data, resp: URLResponse
        do {
            (data, resp) = try await APIClient.session.data(for: req)
        } catch {
            throw APIError.offline
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // Cloudflare Access answers with its sign-in page instead of the API.
        if let ct = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type"), ct.contains("text/html"),
           path != "/" {
            throw APIError.http(403, "")
        }
        if status == 401 { throw APIError.http(401, "") }
        return Response(status: status, data: data)
    }

    /// Like send, but anything other than 2xx throws with the server's message.
    @discardableResult
    func ok(_ method: String, _ path: String, query: [String: String] = [:], json: Any? = nil) async throws -> Response {
        let r = try await send(method, path, query: query, json: json)
        guard r.ok else { throw APIError.http(r.status, r.detail) }
        return r
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:], as: T.Type) async throws -> T {
        try await ok("GET", path, query: query).decode(T.self)
    }

    // MARK: sign-in

    static func signIn(server: URL, username: String, password: String) async throws -> (token: String, name: String) {
        let api = APIClient(base: server, token: nil)
        let r: Response
        do {
            r = try await api.send("POST", "/auth/token", json: ["username": username, "password": password])
        } catch APIError.http(401, _) {
            throw APIError.http(400, "That username or password isn't right.")
        }
        if r.status == 404 || r.status == 405 {
            throw APIError.http(r.status, "Your server doesn't know the CourseLoad app yet. Press Update in CourseLoad's Settings first.")
        }
        guard r.ok, let token = r.dict["token"] as? String else { throw APIError.http(r.status, r.detail) }
        let user = r.dict["user"] as? [String: Any]
        return (token, user?["name"] as? String ?? username)
    }
}
