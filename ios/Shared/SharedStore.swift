import Foundation

/// Settings and cached data shared by the app, its widgets and its Live Activity,
/// kept in the App Group so the widget can read the sign-in and the due-soon list.
///
/// SideStore and AltStore rename App Groups when they sign the app (they add your
/// team id), and record the new names in Info.plist under ALTAppGroups, so that
/// list is checked first.
enum AppGroup {
    static let identifier: String? = {
        let info = Bundle.main.infoDictionary ?? [:]
        var candidates: [String] = []
        if let alt = info["ALTAppGroups"] as? [String] { candidates += alt }
        if let mine = info["CLAppGroup"] as? String, !mine.isEmpty { candidates.append(mine) }
        return candidates.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    }()

    static var defaults: UserDefaults {
        if let id = identifier, let d = UserDefaults(suiteName: id) { return d }
        return .standard
    }

    /// The shared folder, or the app's own Application Support when no group is available.
    static var folder: URL {
        if let id = identifier, let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        var url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if os(macOS)
        // A test copy has its own app id, and keeps its files away from the real app's.
        url.appendPathComponent([nil, "app.courseload.mac"].contains(Bundle.main.bundleIdentifier) ? "CourseLoad" : "CourseLoad Test", isDirectory: true)
        #endif
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

enum SharedStore {
    private static var d: UserDefaults { AppGroup.defaults }

    static var serverURL: URL? {
        get { d.string(forKey: "serverURL").flatMap(URL.init(string:)) }
        set { d.set(newValue?.absoluteString, forKey: "serverURL") }
    }
    #if os(macOS)
    /// The Mac signs in on the website's page and keeps that sign-in in its cookies
    /// (Session.swift), so this copy only lives while the app runs.
    nonisolated(unsafe) static var token: String?
    #else
    static var token: String? {
        get { d.string(forKey: "token") }
        set { d.set(newValue, forKey: "token") }
    }
    #endif
    static var userName: String {
        get { d.string(forKey: "userName") ?? "" }
        set { d.set(newValue, forKey: "userName") }
    }
    /// Optional Cloudflare Access service token, for a site behind an Access policy.
    static var accessClientId: String {
        get { d.string(forKey: "cfAccessClientId") ?? "" }
        set { d.set(newValue, forKey: "cfAccessClientId") }
    }
    static var accessClientSecret: String {
        get { d.string(forKey: "cfAccessClientSecret") ?? "" }
        set { d.set(newValue, forKey: "cfAccessClientSecret") }
    }

    static var signedIn: Bool { serverURL != nil && !(token ?? "").isEmpty }

    static func signOut() {
        token = nil
        userName = ""
        for key in ["classes", "terms", "dueSoon", "today", "glassTiles"] { d.removeObject(forKey: key) }
    }

    // MARK: cached server data (JSON), so things work offline in class

    static func save<T: Encodable>(_ value: T, as key: String) {
        if let data = try? JSONEncoder().encode(value) { d.set(data, forKey: key) }
    }

    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static var classes: [ClassInfo] {
        get { load([ClassInfo].self, key: "classes") ?? [] }
        set { save(newValue, as: "classes") }
    }
    static var terms: [TermInfo] {
        get { load([TermInfo].self, key: "terms") ?? [] }
        set { save(newValue, as: "terms") }
    }
    static var dueSoon: DueSnapshot? {
        get { load(DueSnapshot.self, key: "dueSoon") }
        set { save(newValue, as: "dueSoon") }
    }
    static var today: TodaySnapshot? {
        get { load(TodaySnapshot.self, key: "today") }
        set { save(newValue, as: "today") }
    }
}
