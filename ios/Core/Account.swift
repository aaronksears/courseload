import Foundation

// The signed-in account's parts that every screen shares.

/// Whose Mac transcribes this account's recordings: the family owner's, or your own.
/// Kept on the phone so the wording is right offline too.
enum MacOwner {
    static var name: String {
        get { AppGroup.defaults.string(forKey: "macOwner") ?? "" }
        set { AppGroup.defaults.set(newValue, forKey: "macOwner") }
    }
    static var mac: String { name.isEmpty ? "your Mac" : "\(name)'s Mac" }

    private struct Me: Decodable { var mac_owner: String? }
    static func refresh() async {
        guard let me = try? await APIClient.shared?.get("/auth/me", as: Me.self) else { return }
        name = me.mac_owner ?? ""
    }
}

private struct AppNoteServer: NoteServer {
    func call(_ method: String, _ path: String, query: [String: String], json: Data?) async throws -> (status: Int, data: Data) {
        guard let api = APIClient.shared, SharedStore.signedIn else { throw APIError.notSignedIn }
        do {
            let r = try await api.send(method, path, query: query, body: json, contentType: json == nil ? nil : "application/json")
            return (r.status, r.data)
        } catch APIError.http(let code, _) where code == 401 {
            return (401, Data())
        }
    }
}

extension NoteStore {
    static let shared = NoteStore(server: AppNoteServer(), folder: AppGroup.folder, client: clientName)

    /// This device's name for its saves, so the server can tell a save sent twice from a clash.
    fileprivate static var clientName: String {
        if let s = AppGroup.defaults.string(forKey: "noteClient") { return s }
        let s = device + UUID().uuidString.lowercased()
        AppGroup.defaults.set(s, forKey: "noteClient")
        return s
    }

    #if os(macOS)
    private static let device = "mac-"
    #else
    private static let device = "ios-"
    #endif
}

private struct AppHandServer: HandServer {
    func send(_ method: String, _ path: String, query: [String: String], body: Data?, type: String?) async throws -> (status: Int, data: Data) {
        guard let api = APIClient.shared, SharedStore.signedIn else { throw APIError.notSignedIn }
        do {
            let r = try await api.send(method, path, query: query, body: body, contentType: type)
            return (r.status, r.data)
        } catch APIError.http(403, "") where path == "/drawings/changes" {
            // A server from before handwriting answers with the website instead. Anything else waits and tries again.
            return (404, Data())
        }
    }
}

extension HandStore {
    static let shared = HandStore(server: AppHandServer(), folder: AppGroup.folder, client: NoteStore.clientName)
}
