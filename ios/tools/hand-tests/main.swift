// Handwritten pages against a real server. Run: ios/tools/hand-tests/run.sh
// The "drawings" are plain text here: the store never looks inside one.
import Foundation

let base = ProcessInfo.processInfo.environment["SERVER"]!, work = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WORK"]!)
var checks = 0, failures = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ what: String = "", line: Int = #line) {
    checks += 1
    if a != b { failures += 1; print("  FAILED line \(line): \(what) got \(a), want \(b)") }
}

final class Link: HandServer, @unchecked Sendable {
    var token = "", down = false, loseNext = false, old = false
    var during: (@Sendable () async -> Void)?
    var uploads = 0
    static let plain: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c)
    }()
    func raw(_ method: String, _ path: String, _ query: [String: String] = [:], _ body: Data? = nil, _ type: String? = nil) async throws -> (status: Int, data: Data) {
        var u = URLComponents(string: base + "/api" + path.replacingOccurrences(of: " ", with: "%20"))!
        if !query.isEmpty { u.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var q = URLRequest(url: u.url!)
        q.httpMethod = method; q.httpBody = body
        q.setValue(type ?? "application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { q.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (d, r) = try await Link.plain.data(for: q)
        return ((r as! HTTPURLResponse).statusCode, d)
    }
    func send(_ method: String, _ path: String, query: [String: String], body: Data?, type: String?) async throws -> (status: Int, data: Data) {
        if down { throw URLError(.notConnectedToInternet) }
        if old, path == "/drawings/changes" { return (404, Data()) }
        let r = try await raw(method, path, query, body, type)
        if method == "PUT", !path.hasSuffix("/text") {
            uploads += 1
            if let f = during { during = nil; await f() }
            if loseNext { loseNext = false; throw URLError(.networkConnectionLost) }
        }
        return r
    }
    @discardableResult func api(_ m: String, _ p: String, _ j: [String: Any]? = nil) async throws -> [String: Any] {
        let r = try await raw(m, p, [:], try j.map { try JSONSerialization.data(withJSONObject: $0) })
        guard r.status < 300 else { throw NoteFailure(message: "\(m) \(p) \(r.status) \(String(decoding: r.data, as: UTF8.self))") }
        return (try JSONSerialization.jsonObject(with: r.data)) as? [String: Any] ?? [:]
    }
}

func ink(_ s: String) -> Data { Data(s.utf8) }

@MainActor final class Device {
    let link: Link, dir: URL, name: String
    var store: HandStore
    init(_ link: Link, _ name: String) { self.link = link; self.name = name; dir = work.appendingPathComponent(UUID().uuidString); store = Device.make(link, dir, name) }
    static func make(_ l: Link, _ d: URL, _ n: String, quiet: Double = 60) -> HandStore {
        let s = HandStore(server: l, folder: d, client: n, delay: 60, quiet: quiet)
        s.render = { ink, paper in (Data("%PDF \(paper) ".utf8) + ink, ink.isEmpty || ink == Data("-".utf8)) }
        s.read = { "read " + String(decoding: $0, as: UTF8.self) }
        s.keepsInk = true
        return s
    }
    /// The app being killed and opened again: only what's on the disk is left.
    func reopen() async { await store.settled(); store = Device.make(link, dir, name) }
    func shown(_ id: String) async throws -> String? { try await store.open(id).map { String(decoding: $0, as: UTF8.self) } }
}

@MainActor func run() async throws {
    let link = Link(), away = Link()
    let u = "u" + UUID().uuidString.prefix(8)
    try await link.api("POST", "/auth/register", ["username": u, "name": u, "password": "secret123"])
    link.token = try await link.api("POST", "/auth/token", ["username": u, "password": "secret123"])["token"] as! String
    away.token = link.token
    try await link.api("PUT", "/terms/Winter 2027", ["start_date": "2027-01-06", "end_date": "2027-01-15"])
    let bio = try await link.api("POST", "/classes", ["name": "Bio", "term": "Winter 2027", "meeting_days": "MWF"])["id"] as! String
    let a = Device(link, "ipad"), b = Device(away, "mini")
    func there(_ id: String, _ ext: String = "ink") async throws -> String { String(decoding: try await link.raw("GET", "/drawings/\(id)/\(ext)").data, as: UTF8.self) }
    func count() async throws -> Int { (try await link.api("GET", "/drawings")["drawings"] as! [Any]).count }

    // A server from before handwriting. Once pages have loaded, the same answer only means it can't be reached.
    link.old = true; let early = Device(link, "early"); await early.store.refresh()
    eq(early.store.unsupported, true); eq(early.store.make(classId: nil, term: "Winter 2027", date: "2027-01-07"), nil)
    link.old = false; await early.store.refresh(); eq(early.store.unsupported, false)
    link.old = true; await early.store.refresh(); eq(early.store.unsupported, false); eq(early.store.unreachable, true); link.old = false

    // Nothing is kept until something's written.
    await a.store.refresh()
    let gone = a.store.make(classId: bio, term: "Winter 2027", date: "2027-01-07")!
    eq(try await a.shown(gone), nil); eq(a.store.all.count, 0); eq(a.store.page(gone)?.name, "Untitled")
    a.store.forget(gone); eq(a.store.page(gone), nil)

    // Named before writing, saved, and read.
    let id = a.store.make(classId: bio, term: "Winter 2027", date: "2027-01-07")!
    try await a.store.rename(id, "Mechanisms"); _ = try await a.shown(id)
    a.store.write(id, ink("one"))
    eq(a.store.state(id), .saving); eq(a.store.all.map(\.name), ["Mechanisms"])
    await a.store.flush()
    eq(a.store.state(id), .saved); eq(try await there(id), "one"); eq(try await there(id, "pdf"), "%PDF grid one"); eq(a.store.pages[id]?.title, "Mechanisms"); eq(a.store.pages[id]?.class_id, bio)
    await a.store.readAll()
    eq(a.store.pages[id]?.text, "read one"); eq(try await link.api("GET", "/drawings/\(id)")["text"] as? String, "read one")

    // Checking for changes while it waits to be read doesn't put the reading off.
    let c = Device.make(link, work.appendingPathComponent(UUID().uuidString), "third", quiet: 0.8)
    await c.refresh(); _ = try await c.open(id); c.write(id, ink("one.")); await c.flush()
    for _ in 0..<6 { try await Task.sleep(nanoseconds: 300_000_000); await c.refresh() }
    eq(try await link.api("GET", "/drawings/\(id)")["text"] as? String, "read one.", "read while refreshing")
    await a.store.refresh(); _ = try await a.shown(id)

    // Killed right after a stroke, with no signal: it's all there.
    link.down = true
    a.store.write(id, ink("one two")); a.store.write(id, ink("one two three"))
    let made = a.store.make(classId: nil, term: "Winter 2027", date: "2027-01-07")!
    a.store.write(made, ink("offline page")); try await a.store.rename(made, "Ideas")
    await a.reopen()
    eq(try await a.shown(id), "one two three"); eq(try await a.shown(made), "offline page"); eq(a.store.pages[made]?.title, "Ideas")
    await a.store.flush(); eq(a.store.state(id), .waiting)
    link.down = false
    await a.store.refresh(); await a.store.flush()
    eq(try await there(id), "one two three"); eq(try await there(made), "offline page"); eq(try await link.api("GET", "/drawings/\(made)")["title"] as? String, "Ideas"); eq(a.store.drafts.count, 0)

    // Another device gets it, and it opens there with no signal afterward.
    await b.store.refresh(); away.down = true
    eq(try await b.shown(id), "one two three"); away.down = false

    // An answer that got lost: no copies.
    link.loseNext = true
    a.store.write(id, ink("4")); await a.store.flush(); a.store.write(id, ink("4 5")); await a.store.flush()
    eq(try await there(id), "4 5"); eq(try await count(), 2)
    link.loseNext = true
    let twice = a.store.make(classId: nil, term: "Winter 2027", date: "2027-01-07")!
    a.store.write(twice, ink("t")); await a.store.flush(); await a.store.refresh(); a.store.write(twice, ink("t2")); await a.store.flush()
    eq(try await there(twice), "t2"); eq(try await count(), 3); eq(a.store.moved.count, 0)

    // Writing while an upload is on its way isn't lost.
    let s = a.store
    link.during = { await MainActor.run { s.write(id, ink("4 5 6")) } }
    a.store.write(id, ink("4 5 .")); await a.store.flush()
    eq(a.store.state(id), .saving); await a.reopen(); eq(try await a.shown(id), "4 5 6")
    await a.store.flush(); eq(try await there(id), "4 5 6"); eq(try await count(), 3)

    // Changed on both: both kept, and writing goes on in the copy, though the screen still says the old id.
    await b.store.refresh(); _ = try await b.shown(id); _ = try await a.shown(id)
    b.store.write(id, ink("theirs")); await b.store.flush()
    let s2 = a.store
    link.during = { await MainActor.run { s2.write(id, ink("mine, and more")) } }
    a.store.write(id, ink("mine")); await a.store.flush()
    let copy = a.store.moved[id]!
    a.store.write(id, ink("mine, and more!")); await a.store.flush()
    eq(try await there(id), "theirs"); eq(try await there(copy), "mine, and more!"); eq(try await count(), 4)
    eq(try await a.shown(id), "theirs"); eq(a.store.moved[id], nil)

    // The other device sees new writing when it isn't in the middle of its own.
    await b.store.refresh(); _ = try await b.shown(copy)
    _ = try await a.shown(copy); a.store.write(copy, ink("newer")); await a.store.flush()
    eq(b.store.isStale(copy), false); await b.store.refresh(); eq(b.store.isStale(copy), true); eq(try await b.shown(copy), "newer"); eq(b.store.isStale(copy), false)
    // An old version opened with no signal, then written on: a clash, never a replacement.
    a.store.write(copy, ink("newest")); await a.store.flush()
    b.store.write(copy, ink("from the old one")); await b.store.flush()
    eq(try await there(copy), "newest"); eq(try await count(), 5)

    // Paper changes the PDF without any writing.
    a.store.setPaper(copy, "dotted", ink: ink("newest")); await a.store.flush()
    eq(try await there(copy, "pdf"), "%PDF dotted newest"); eq(a.store.pages[copy]?.paper, "dotted")

    // Deleting, restoring, and writing over a deletion.
    try await a.store.delete(copy); eq(a.store.pages[copy] == nil, true)
    eq(try await a.store.recentlyDeleted().map(\.id), [copy])
    try await a.store.restore(copy); eq(try await a.shown(copy), "newest")
    try await link.api("DELETE", "/drawings/\(copy)")
    a.store.write(copy, ink("still writing")); await a.store.refresh(); await a.store.flush()
    eq(try await there(copy), "still writing"); eq(try await link.api("GET", "/drawings/\(copy)")["deleted_at"] is NSNull, true)
    link.down = true
    let never = a.store.make(classId: nil, term: "Winter 2027", date: "2027-01-07")!
    a.store.write(never, ink("x")); try await a.store.delete(never); eq(a.store.pages[never] == nil, true); link.down = false
    let total = try await count()
    await a.store.refresh(); await a.store.flush(); eq(try await count(), total)

    // Its class was deleted while it waited: it's kept, in General.
    link.down = true
    let chem = try await away.api("POST", "/classes", ["name": "Chem", "term": "Winter 2027"])["id"] as! String
    let lost = a.store.make(classId: chem, term: "Winter 2027", date: "2027-01-07")!
    a.store.write(lost, ink("chem")); try await away.api("DELETE", "/classes/\(chem)"); link.down = false
    await a.store.flush(); await a.store.flush()
    eq(try await there(lost), "chem"); eq(a.store.pages[lost]?.class_id, nil); eq(a.store.drafts.count, 0)

    // Moving and naming.
    try await a.store.move(lost, classId: bio, term: ""); eq(a.store.pages[lost]?.class_id, bio)
    try await a.store.rename(lost, "Renamed"); eq(try await link.api("GET", "/drawings/\(lost)")["title"] as? String, "Renamed")

    // A lecture has one handwritten page, beside its typed note.
    eq(a.store.lecture(bio, "2027-01-08")?.id, nil)
    let class2 = a.store.make(kind: "lecture", classId: bio, term: "Winter 2027", date: "2027-01-08", number: 2)!
    eq(a.store.page(class2)?.name, "Lecture 2"); eq(a.store.lecture(bio, "2027-01-08")?.id, nil, "nothing's written yet"); eq(a.store.drawn(bio), [])
    a.store.write(class2, ink("sn1")); eq(a.store.lecture(bio, "2027-01-08")?.id, class2); eq(a.store.drawn(bio), ["2027-01-08"])
    await a.store.flush(); await b.store.refresh()
    eq(b.store.lecture(bio, "2027-01-08")?.id, class2); eq(b.store.page(class2)?.name, "Lecture 2"); eq(b.store.lecture(bio, "2027-01-11")?.id, nil)
    // Two iPads with no signal each start one: both are kept, and the lecture has the first.
    let one = a.store.make(kind: "lecture", classId: bio, term: "Winter 2027", date: "2027-01-11", number: 3)!, two = b.store.make(kind: "lecture", classId: bio, term: "Winter 2027", date: "2027-01-11", number: 3)!
    a.store.write(one, ink("first")); b.store.write(two, ink("second")); await a.store.flush(); await b.store.flush(); await b.store.refresh()
    eq(b.store.lecture(bio, "2027-01-11")?.id, one); eq(b.store.page(two)?.kind, "page"); eq(try await there(one), "first"); eq(try await there(two), "second")
    b.store.write(two, ink("second, more")); await b.store.flush(); eq(try await there(two), "second, more")
    // Wiped clean, it no longer counts as notes, but it's still the page that opens.
    a.store.write(one, ink("-")); await a.store.flush(); eq(a.store.drawn(bio), ["2027-01-08"]); eq(a.store.lecture(bio, "2027-01-11")?.id, one)
    await b.store.refresh(); await a.store.refresh()

    // Moved to the other side of a lecture mid-stroke: it opens with the last stroke, which was still being packed up.
    a.store.hold(class2)
    Task { try? await Task.sleep(nanoseconds: 300_000_000); a.store.write(class2, ink("sn1 and sn2")); a.store.letGo(class2) }
    eq(try await a.shown(class2), "sn1 and sn2", "opened while saving"); await a.store.flush()

    // The server went back to an old backup that doesn't have these pages: they're sent again.
    await a.store.refresh()
    let mine = Set(a.store.pages.keys)
    let user2 = "v" + UUID().uuidString.prefix(8)
    _ = user2
    let wiped = Process(); wiped.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    wiped.arguments = [work.appendingPathComponent("data/homework.db").path, "PRAGMA busy_timeout=3000; DELETE FROM drawings; UPDATE users SET drawings_rev = 1;"]
    wiped.standardOutput = FileHandle.nullDevice
    try wiped.run(); wiped.waitUntilExit()
    await a.store.refresh(); await a.store.flush(); await a.store.flush()
    let back = try await link.api("GET", "/drawings")["drawings"] as! [[String: Any]]
    eq(Set(back.map { $0["id"] as! String }), mine, "after a restored backup"); eq(try await there(lost), "chem")

    // Signing out: writing that was never sent waits for the same person.
    link.down = true; a.store.write(lost, ink("chem 2")); a.store.signedOut(); eq(a.store.all.count, 0); link.down = false
    await a.store.refresh(); await a.store.flush(); eq(try await there(lost), "chem 2")

    // One device never leaves old versions lying around.
    await a.store.refresh(); await a.store.settled()
    let left = try FileManager.default.contentsOfDirectory(atPath: a.dir.appendingPathComponent("hand").path).filter { $0.hasSuffix(".ink") }
    eq(left.count, a.store.pages.count, "files")
}

for _ in 0..<60 {
    if (try? await Link().raw("GET", "/auth/me")) != nil { break }
    try await Task.sleep(nanoseconds: 250_000_000)
}
do { try await run() } catch { failures += 1; print("THREW \(error.localizedDescription) \(error)") }
print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
