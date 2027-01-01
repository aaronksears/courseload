// Two-way vault sync against a real server. Run: mac/tools/vault-tests/run.sh
import Foundation

let base = ProcessInfo.processInfo.environment["SERVER"]!, work = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WORK"]!)
let fm = FileManager.default
var checks = 0, failures = 0
func check(_ ok: Bool, _ what: String, line: Int = #line) {
    checks += 1
    if !ok { failures += 1; print("  FAILED line \(line): \(what)") }
}
func eq<T: Equatable>(_ a: T, _ b: T, _ what: String = "", line: Int = #line) { check(a == b, "\(what)\n    got  \(a)\n    want \(b)", line: line) }
struct Stop: Error {}
/// Stands in for the Trash, so nothing lands in yours.
let bin: @Sendable (URL) throws -> Void = { u in
    let d = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WORK"]!).appendingPathComponent("trash")
    try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    try FileManager.default.moveItem(at: u, to: d.appendingPathComponent(UUID().uuidString + " " + u.lastPathComponent))
}
/// No cookies: each account sends only its own token.
let plain: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false
    c.httpCookieAcceptPolicy = .never
    return URLSession(configuration: c)
}()

/// One account's connection. It can go down, or lose the answer to a request.
final class Account: VaultServer, @unchecked Sendable {
    var token = "", down = false, loseNext = false, calls: [String] = []
    func raw(_ method: String, _ path: String, _ body: Data?) async throws -> VaultReply {
        var q = URLRequest(url: URL(string: base + "/api" + path.replacingOccurrences(of: " ", with: "%20"))!)
        q.httpMethod = method
        q.httpBody = body
        if !token.isEmpty { q.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (d, r) = try await plain.data(for: q)
        return VaultReply(status: (r as! HTTPURLResponse).statusCode, data: d)
    }
    func send(_ method: String, _ path: String, body: Data?) async throws -> VaultReply {
        if down { throw URLError(.notConnectedToInternet) }
        calls.append(method + " " + path)
        let r = try await raw(method, path, body)
        if loseNext && method != "GET" { loseNext = false; throw URLError(.networkConnectionLost) }
        return r
    }
    /// The app's side of things: the website or phone.
    @discardableResult func api(_ method: String, _ path: String, _ json: [String: Any]? = nil) async throws -> [String: Any] {
        let r = try await raw(method, path, try json.map { try JSONSerialization.data(withJSONObject: $0) })
        guard r.status < 300 else { throw VaultError(message: "\(method) \(path): \(r.status) \(String(decoding: r.data, as: UTF8.self))") }
        return (try JSONSerialization.jsonObject(with: r.data)) as? [String: Any] ?? [:]
    }
    func notes() async throws -> [[String: Any]] { try await api("GET", "/notes")["notes"] as! [[String: Any]] }
    func find(_ title: String) async throws -> [String: Any]? {
        guard let n = try await notes().first(where: { $0["title"] as? String == title }) else { return nil }
        return try await api("GET", "/notes/\(n["id"]!)")
    }
    func body(_ title: String) async throws -> String? { try await find(title)?["body"] as? String }
    func edit(_ title: String, _ body: String) async throws {
        let n = try await find(title)!
        try await api("PATCH", "/notes/\(n["id"]!)", ["body": body, "base_rev": n["body_rev"]!, "client": "phone"])
    }
}

/// An account with a class, and a Mac with a vault.
final class World {
    let me = Account()
    var classId = "", vault: URL, dir: URL, engine: VaultEngine
    static var made = 0
    var bio: String { "Winter 2027/Biology 210" }

    init(classes: Bool = true) async throws {
        World.made += 1
        dir = work.appendingPathComponent("w\(World.made)")
        vault = dir.appendingPathComponent("vault")
        try fm.createDirectory(at: vault, withIntermediateDirectories: true)
        engine = VaultEngine(server: me, stateURL: dir.appendingPathComponent("state.json"), settle: 0, goneAfter: 0, trash: bin)
        let name = "u\(World.made)-\(UUID().uuidString.prefix(6))"
        try await me.api("POST", "/auth/register", ["username": name, "name": name, "password": "secret123"])
        me.token = try await me.api("POST", "/auth/token", ["username": name, "password": "secret123"])["token"] as! String
        try await dates("2027-01-06", "2027-01-15")
        if classes { classId = try await me.api("POST", "/classes", ["name": "Biology 210", "term": "Winter 2027", "meeting_days": "MWF"])["id"] as! String }
        try await engine.use(folder: vault.path)
    }
    func dates(_ a: String, _ b: String) async throws { try await me.api("PUT", "/terms/Winter 2027", ["start_date": a, "end_date": b]) }

    /// The app quitting and starting again.
    func restart() { engine = VaultEngine(server: me, stateURL: dir.appendingPathComponent("state.json"), settle: 0, goneAfter: 0, trash: bin) }

    @discardableResult func sync() async throws -> VaultEngine.Result {
        var r = try await engine.sync()
        var n = 0
        while r.again && r.paused == nil && n < 6 { r = try await engine.sync(); n += 1 }
        check(!r.again || r.paused != nil, "it never settled")
        return r
    }
    func at(_ p: String) -> URL { vault.appendingPathComponent(p) }
    func read(_ p: String) -> String? { (try? Data(contentsOf: at(p))).map { String(decoding: $0, as: UTF8.self) } }
    /// Saves the way Obsidian does: into the same file.
    func write(_ p: String, _ s: String) throws {
        try fm.createDirectory(at: at(p).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(s.utf8).write(to: at(p))
    }
    func move(_ a: String, _ b: String) throws {
        try fm.createDirectory(at: at(b).deletingLastPathComponent(), withIntermediateDirectories: true)
        guard rename(at(a).path, at(b).path) == 0 else { throw VaultError(message: "rename \(a)") }
    }
    func files() -> [String] {
        let all = fm.enumerator(atPath: vault.path)!.allObjects as! [String]
        return all.filter { $0.hasSuffix(".md") && !$0.contains("/CourseLoad/") }.sorted()
    }
    /// Both sides hold the same notes at the same places.
    func same(line: Int = #line) async throws {
        let d = try await me.api("GET", "/notes/changes?since=0")
        let folders = Dictionary(uniqueKeysWithValues: (d["folders"] as! [[String: Any]]).map { ($0["id"] as! String, $0["path"] as! String) })
        var there: [String: String] = [:]
        for n in d["notes"] as! [[String: Any]] { there[folders[n["folder_id"] as! String]! + "/" + (n["path"] as! String)] = n["body"] as? String }
        let terms = Set((d["folders"] as! [[String: Any]]).filter { $0["kind"] as! String == "term" }.map { $0["path"] as! String })
        let here = Dictionary(uniqueKeysWithValues: files().filter { terms.contains(String($0.split(separator: "/")[0])) }
            .map { ($0.precomposedStringWithCanonicalMapping, read($0) ?? "") })
        eq(here.keys.sorted(), there.keys.sorted(), "same places", line: line)
        for (p, t) in here where there[p] != t { check(false, "\(p) differs: here \(t.debugDescription), there \(there[p].debugDescription)", line: line) }
    }
}

var cases: [(String, () async throws -> Void)] = []
func test(_ name: String, _ f: @escaping () async throws -> Void) { cases.append((name, f)) }
let L1 = "Lecture notes/2027-01-06 Biology 210"

test("folders and a blank note per lecture appear") {
    let w = try await World()
    try await w.sync()
    eq(w.files().count, 5)
    eq(w.read("\(w.bio)/\(L1).md"), "")
    check(fm.fileExists(atPath: w.at("Winter 2027/General").path), "General")
    check(w.read("\(w.bio)/CourseLoad/Biology 210.md")?.contains("Lecture 1: [[Winter 2027/Biology 210/Lecture notes/2027-01-06 Biology 210|") == true, "index")
    try await w.same()
    w.me.calls = []
    try await w.sync()
    eq(w.me.calls.count, 1, "a quiet pass asks once")
}
test("edits go both ways") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "from Obsidian é 🧬\r\nline")
    try await w.sync()
    eq(try await w.me.body("2027-01-06 Biology 210"), "from Obsidian é 🧬\r\nline")
    try await w.me.edit("2027-01-06 Biology 210", "from the phone")
    try await w.sync()
    eq(w.read("\(w.bio)/\(L1).md"), "from the phone")
    try await w.same()
}
test("new notes go both ways, in class folders, General and loose") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/Labs/Lab 1?.md", "a")
    try w.write("Winter 2027/General/Books.md", "b")
    try w.write("Winter 2027/Loose.md", "c")
    try w.write("Winter 2027/My ideas/One.md", "d")
    try await w.me.api("POST", "/notes", ["class_id": w.classId, "title": "Phone idea", "body": "e"])
    try await w.me.api("POST", "/notes", ["title": "Phone list", "term": "Winter 2027", "body": "f"])
    try await w.sync()
    eq(w.read("\(w.bio)/Phone idea.md"), "e")
    eq(w.read("Winter 2027/General/Phone list.md"), "f")
    eq(try await w.me.find("Lab 1?")?["class_id"] as? String, w.classId)
    check(try await w.me.find("Loose")?["class_id"] is NSNull, "loose has no class")
    try await w.same()
}
test("the rest of the vault is never sent or touched") {
    let w = try await World()
    try w.write("Diary.md", "private")
    try w.write("Journal/2026.md", "private")
    try w.write(".obsidian/app.json", "{}")
    try w.write("CourseLoad/Old/x.md", "old sync")
    try await w.sync()
    try w.write("Winter 2027/.trash/x.md", "hidden")
    try w.write("\(w.bio)/CourseLoad/mine.md", "in the generated folder")
    try Data([0xff, 0xfe, 0x41]).write(to: w.at("\(w.bio)/Odd.md"))
    try w.write("\(w.bio)/picture.png", "png")
    try fm.createSymbolicLink(at: w.at("\(w.bio)/link.md"), withDestinationURL: w.at("Diary.md"))
    try fm.createSymbolicLink(at: w.at("\(w.bio)/linked"), withDestinationURL: w.at("Journal"))
    let r = try await w.sync()
    eq(r.skipped.map(\.path), ["\(w.bio)/Odd.md"])
    eq(try await w.me.notes().count, 5)
    eq(w.read("Diary.md"), "private"); eq(w.read("Journal/2026.md"), "private")
    try await w.me.api("DELETE", "/classes/\(w.classId)")
    try await w.sync()
    eq(w.read("Diary.md"), "private"); eq(w.read("Journal/2026.md"), "private"); eq(w.read("CourseLoad/Old/x.md"), "old sync")
    check(fm.fileExists(atPath: w.at("\(w.bio)/picture.png").path), "your picture stays when the class goes")
}
test("handwritten pages come over as a note and a PDF, one way") {
    let w = try await World()
    func put(_ id: String, _ ink: String, _ rev: Int, classId: String?, title: String) async throws -> Int {
        var body = Data(), form = ["base_rev": "\(rev)", "client": "ipad", "kind": "page", "term": "Winter 2027", "date": "2027-01-07", "title": title]
        if let classId { form["class_id"] = classId }
        for (k, v) in form { body.append(Data("--x\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8)) }
        for (k, v) in ["ink": ink, "pdf": "%PDF " + ink] { body.append(Data("--x\r\nContent-Disposition: form-data; name=\"\(k)\"; filename=\"\(k)\"\r\n\r\n\(v)\r\n".utf8)) }
        body.append(Data("--x--\r\n".utf8))
        var q = URLRequest(url: URL(string: base + "/api/drawings/" + id)!)
        q.httpMethod = "PUT"; q.httpBody = body
        q.setValue("Bearer \(w.me.token)", forHTTPHeaderField: "Authorization"); q.setValue("multipart/form-data; boundary=x", forHTTPHeaderField: "Content-Type")
        let j = try JSONSerialization.jsonObject(with: try await plain.data(for: q).0) as! [String: Any]
        return (j["drawing"] as! [String: Any])["ink_rev"] as! Int
    }
    let a = UUID().uuidString.lowercased(), b = UUID().uuidString.lowercased()
    let rev = try await put(a, "one", 0, classId: w.classId, title: "Mechanisms")
    _ = try await put(b, "list", 0, classId: nil, title: "Ideas")
    try await w.me.api("PUT", "/drawings/\(a)/text", ["text": "backside attack", "ink_rev": rev])
    try await w.engine.sync(force: true)
    let page = "\(w.bio)/CourseLoad/Handwriting/Mechanisms", loose = "Winter 2027/CourseLoad/Handwriting/Ideas"
    let pagePDF = "\(w.bio)/CourseLoad/Handwriting/PDFs/Mechanisms.pdf", loosePDF = "Winter 2027/CourseLoad/Handwriting/PDFs/Ideas.pdf"
    check(w.read(page + ".md")?.contains("![[\(pagePDF)]]") ?? false, "the note shows the PDF"); check(w.read(page + ".md")?.contains("backside attack") ?? false, "and the words")
    eq(w.read(pagePDF), "%PDF one"); eq(w.read(loosePDF), "%PDF list")
    eq(try fm.contentsOfDirectory(atPath: w.at("\(w.bio)/CourseLoad/Handwriting").path).sorted(), ["Mechanisms.md", "PDFs"])  // listed once
    // None of it is ever sent back as notes of yours.
    try await w.sync(); try await w.sync()
    eq(try await w.me.notes().count, 5)
    // Only what changed is fetched again.
    _ = try await put(a, "two", rev, classId: w.classId, title: "Mechanisms")
    w.me.calls = []
    try await w.engine.sync(force: true)
    eq(w.read(pagePDF), "%PDF two"); eq(w.me.calls.filter { $0.contains("/pdf") }.count, 1)
    // A PDF drawn on in another app is left alone. A file of yours in the semester's CourseLoad folder stays too.
    try w.write(pagePDF, "mine now"); try w.write("Winter 2027/CourseLoad/Own.md", "own")
    try await w.sync()
    try await w.engine.sync(force: true)
    eq(w.read(pagePDF), "mine now"); eq(w.read("Winter 2027/CourseLoad/Own.md"), "own")
    // Renamed, then deleted.
    try await w.me.api("PATCH", "/drawings/\(b)", ["title": "Plans"])
    try await w.engine.sync(force: true)
    eq(w.read(loosePDF), nil); eq(w.read("Winter 2027/CourseLoad/Handwriting/PDFs/Plans.pdf"), "%PDF list")
    try await w.me.api("DELETE", "/drawings/\(b)")
    try await w.engine.sync(force: true)
    eq(w.read("Winter 2027/CourseLoad/Handwriting/PDFs/Plans.pdf"), nil); eq(w.read("Winter 2027/CourseLoad/Handwriting/Plans.md"), nil)
}
test("settings saved before handwriting still open") {
    let w = try await World()
    try await w.sync()
    let old = try JSONEncoder().encode(await w.engine.state)
    check(!String(decoding: old, as: UTF8.self).contains("pdfs"), "nothing new is needed")
    eq(try JSONDecoder().decode(VaultEngine.State.self, from: old).notes.count, 5)
}
test("renames and moves in Obsidian keep the note") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/Ideas.md", "x")
    try await w.sync()
    let id = try await w.me.find("Ideas")!["id"] as! String
    try w.move("\(w.bio)/Ideas.md", "\(w.bio)/Exam/Better ideas.md")
    try w.write("\(w.bio)/Exam/Better ideas.md", "x and y")
    try await w.sync()
    var n = try await w.me.find("Better ideas")!
    eq(n["id"] as? String, id); eq(n["body"] as? String, "x and y"); eq(n["path"] as? String, "Exam/Better ideas.md")
    try w.move("\(w.bio)/Exam/Better ideas.md", "Winter 2027/General/better IDEAS.md")
    try await w.sync()
    n = try await w.me.find("better IDEAS")!
    eq(n["id"] as? String, id); check(n["class_id"] is NSNull, "moved out of the class")
    try w.move("Winter 2027/General/better IDEAS.md", "Winter 2027/General/Better Ideas.md")
    try await w.sync()
    eq(try await w.me.find("Better Ideas")?["id"] as? String, id)
    try await w.same()
}
test("renames in the app move the file") {
    let w = try await World()
    let id = (try await w.me.api("POST", "/notes", ["class_id": w.classId, "title": "a", "body": "A"])["note"] as! [String: Any])["id"]!
    let id2 = (try await w.me.api("POST", "/notes", ["class_id": w.classId, "title": "b", "body": "B"])["note"] as! [String: Any])["id"]!
    try await w.sync()
    try await w.me.api("PATCH", "/notes/\(id)", ["title": "A"])
    try await w.sync()
    check(w.files().contains("\(w.bio)/A.md"), "capitals only")
    // Two notes trade names between passes.
    for (i, t) in [(id, "tmp"), (id2, "A"), (id, "b")] { try await w.me.api("PATCH", "/notes/\(i)", ["title": t]) }
    try await w.sync()
    eq(w.read("\(w.bio)/A.md"), "B"); eq(w.read("\(w.bio)/b.md"), "A")
    try await w.same()
}
test("deletes go both ways, and can be undone") {
    let w = try await World()
    try w.write("Winter 2027/x", "")
    try fm.removeItem(at: w.at("Winter 2027"))
    try await w.sync()
    try w.write("\(w.bio)/One.md", "one"); try w.write("\(w.bio)/Two.md", "two")
    try await w.sync()
    let two = try await w.me.find("Two")!["id"]!
    try fm.removeItem(at: w.at("\(w.bio)/One.md"))
    try fm.removeItem(at: w.at("\(w.bio)/\(L1).md"))
    try await w.me.api("DELETE", "/notes/\(two)")
    try await w.sync()
    check(try await w.me.find("One") == nil, "One deleted there"); eq(w.read("\(w.bio)/Two.md"), nil)
    try await w.me.api("POST", "/notes/\(two)/restore")
    try await w.dates("2027-01-06", "2027-01-20")
    try await w.sync()
    eq(w.read("\(w.bio)/Two.md"), "two")
    eq(w.read("\(w.bio)/\(L1).md"), nil, "a lecture note you deleted stays deleted")
    try await w.same()
}
test("changed on both sides: both texts are kept") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "Obsidian")
    try await w.me.edit("2027-01-06 Biology 210", "phone")
    try await w.sync()
    eq(w.read("\(w.bio)/\(L1).md"), "phone"); eq(w.read("\(w.bio)/\(L1) (other copy).md"), "Obsidian")
    try await w.same()
    // Deleted there while it was edited here: the writing wins.
    try w.write("\(w.bio)/\(L1).md", "more from Obsidian")
    try await w.me.api("DELETE", "/notes/\(try await w.me.find("2027-01-06 Biology 210")!["id"]!)")
    try await w.sync()
    eq(try await w.me.body("2027-01-06 Biology 210"), "more from Obsidian")
    // Deleted here while it was edited there: the writing wins again.
    try fm.removeItem(at: w.at("\(w.bio)/\(L1).md"))
    try await w.me.edit("2027-01-06 Biology 210", "newer on the phone")
    try await w.sync()
    eq(w.read("\(w.bio)/\(L1).md"), "newer on the phone")
    try await w.same()
}
test("the same new name on both sides") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/Ideas.md", "Obsidian")
    try await w.me.api("POST", "/notes", ["class_id": w.classId, "title": "ideas", "body": "phone"])
    try await w.sync()
    eq(Set(w.files().filter { $0.lowercased().contains("ideas") }.map { w.read($0)! }), ["Obsidian", "phone"])
    try await w.same()
}
test("new dates: blank files follow, writing stays") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "week one")
    try await w.dates("2027-01-11", "2027-01-20")
    try await w.sync()
    eq(w.files().map { String($0.suffix(28).prefix(10)) }.count, 6)
    eq(w.read("\(w.bio)/\(L1).md"), "week one"); eq(w.read("\(w.bio)/Lecture notes/2027-01-08 Biology 210.md"), nil)
    eq(w.read("\(w.bio)/Lecture notes/2027-01-20 Biology 210.md"), "")
    try await w.same()
}
test("class and semester renames move the folder, pictures and all") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "keep"); try w.write("\(w.bio)/cell.png", "png")
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "keep, and typed during the rename")
    try await w.me.api("PUT", "/classes/\(w.classId)", ["name": "Cells", "term": "Winter 2027", "meeting_days": "MWF"])
    try await w.me.api("PUT", "/terms/Winter 2027", ["name": "W27"])
    try await w.sync()
    eq(w.read("W27/Cells/\(L1).md"), "keep, and typed during the rename"); eq(w.read("W27/Cells/cell.png"), "png")
    check(!fm.fileExists(atPath: w.at("Winter 2027").path), "the old folder is gone")
    try await w.same()
    try await w.me.api("PUT", "/classes/\(w.classId)", ["name": "Cells", "term": "Fall 2027", "meeting_days": "MWF"])
    try await w.sync()
    eq(w.read("Fall 2027/Cells/\(L1).md"), "keep, and typed during the rename"); eq(w.read("Fall 2027/Cells/cell.png"), "png")
    try await w.same()
    // Renamed by hand: it goes back, and nothing is lost.
    try w.move("Fall 2027/Cells", "Fall 2027/My cells")
    try await w.sync()
    eq(w.read("Fall 2027/Cells/\(L1).md"), "keep, and typed during the rename")
    try await w.same()
}
test("two classes trade names") {
    let w = try await World()
    let other = try await w.me.api("POST", "/classes", ["name": "Chem", "term": "Winter 2027"])["id"] as! String
    try w.write("x", "")
    try await w.sync()
    try w.write("\(w.bio)/B.md", "bio"); try w.write("Winter 2027/Chem/C.md", "chem")
    try await w.sync()
    for (id, n) in [(other, "tmp"), (w.classId, "Chem"), (other, "Biology 210")] { try await w.me.api("PUT", "/classes/\(id)", ["name": n, "term": "Winter 2027", "meeting_days": id == other ? "" : "MWF"]) }
    try await w.sync()
    eq(w.read("Winter 2027/Chem/B.md"), "bio"); eq(w.read("\(w.bio)/C.md"), "chem")
    try await w.same()
}
test("class deleted: writing moves to General") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "keep")
    try await w.sync()
    try await w.me.api("DELETE", "/classes/\(w.classId)")
    try await w.sync()
    eq(w.files(), ["Winter 2027/General/Biology 210/\(L1).md"])
    check(!fm.fileExists(atPath: w.at(w.bio).path), "the class's folder is gone")
    try await w.same()
}
test("a missing vault or folder isn't taken for deleting") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "keep")
    try await w.sync()
    try fm.moveItem(at: w.vault, to: w.dir.appendingPathComponent("elsewhere"))
    if case .missing? = try await w.sync().paused {} else { check(false, "should pause: no vault") }
    try fm.createDirectory(at: w.vault, withIntermediateDirectories: true)  // an empty disk in its place
    eq(try await w.sync().paused, .vanished(1))
    eq(try await w.me.body("2027-01-06 Biology 210"), "keep")
    try fm.removeItem(at: w.vault)
    try fm.moveItem(at: w.dir.appendingPathComponent("elsewhere"), to: w.vault)
    eq(try await w.sync().paused, nil)
    try await w.same()
    // Now the class's folder really is dragged away: put it back, then mean it.
    try fm.moveItem(at: w.at(w.bio), to: w.dir.appendingPathComponent("trash1"))
    eq(try await w.sync().paused, .vanished(1))
    w.restart()
    eq(try await w.sync().paused, .vanished(1), "still paused after a restart")
    try await w.engine.resume("restore", names: [])
    eq(try await w.sync().paused, nil)
    eq(w.read("\(w.bio)/\(L1).md"), "keep")
    try await w.same()
    try fm.moveItem(at: w.at(w.bio), to: w.dir.appendingPathComponent("trash2"))
    eq(try await w.sync().paused, .vanished(1))
    try await w.engine.resume("delete", names: [])
    eq(try await w.sync().paused, nil)
    eq(try await w.me.body("2027-01-06 Biology 210"), nil)
    try await w.same()
}
test("a disk with no Trash uses the vault's own") {
    let w = try await World()
    let e = VaultEngine(server: w.me, stateURL: w.dir.appendingPathComponent("state3.json"), settle: 0, goneAfter: 0, trash: { _ in throw Stop() })
    try await e.use(folder: w.vault.path)
    _ = try await e.sync()
    try await w.me.edit("2027-01-06 Biology 210", "keep")
    _ = try await e.sync()
    try await w.me.api("DELETE", "/notes/\(try await w.me.find("2027-01-06 Biology 210")!["id"]!)")
    _ = try await e.sync()
    eq(w.read(".trash/2027-01-06 Biology 210.md"), "keep")
    eq(w.read("\(w.bio)/\(L1).md"), nil)
}
test("many notes gone at once pauses") {
    let w = try await World()
    try await w.sync()
    for i in 0..<12 { try w.write("\(w.bio)/n\(i).md", "text \(i)") }
    try await w.sync()
    for i in 0..<12 { try fm.removeItem(at: w.at("\(w.bio)/n\(i).md")) }
    eq(try await w.sync().paused, .vanished(12))
    eq(try await w.me.notes().count, 17)
}
test("a folder that was already there is used only after asking") {
    let w = try await World()
    try w.write("Winter 2027/Mine.md", "already here"); try w.write("\(w.bio)/\(L1).md", "typed before")
    eq(try await w.sync().paused, .existing(["Winter 2027"]))
    eq(try await w.me.notes().filter { $0["written"] as! Bool }.count, 0)
    try await w.engine.resume("use", names: ["Winter 2027"])
    eq(try await w.sync().paused, nil)
    eq(try await w.me.body("Mine"), "already here"); eq(try await w.me.body("2027-01-06 Biology 210"), "typed before")
    try await w.same()
}
test("no signal, lost answers, and quitting partway") {
    let w = try await World()
    try await w.sync()
    w.me.down = true
    try w.write("\(w.bio)/\(L1).md", "typed offline"); try w.write("\(w.bio)/New.md", "new offline")
    do { try await w.sync(); check(false, "should say it's offline") } catch {}
    w.me.down = false
    for step in 0..<3 {
        try w.write("\(w.bio)/\(L1).md", "typed offline \(step)")
        try w.write("\(w.bio)/New \(step).md", "new \(step)")
        w.me.loseNext = true
        do { try await w.sync(); check(false, "the answer should get lost") } catch {}
        w.restart()
        try w.write("\(w.bio)/\(L1).md", "typed offline \(step), then more")
        try await w.sync()
    }
    check(!w.files().contains { $0.contains("copy") || $0.contains("(2)") }, "no needless copies: \(w.files())")
    try await w.same()
    // Quit after every few steps while a lot comes in and goes out.
    for i in 0..<8 { try await w.me.api("POST", "/notes", ["class_id": w.classId, "title": "In \(i)", "body": "in \(i)"]); try w.write("\(w.bio)/Out \(i).md", "out \(i)") }
    for stop in [1, 2, 4, 7, 11] {
        final class Count: @unchecked Sendable { var n = 0 }
        let c = Count()
        await w.engine.setCheckpoint { _ in c.n += 1; if c.n == stop { throw Stop() } }
        _ = try? await w.engine.sync()
        w.restart()
    }
    try await w.sync()
    eq(w.files().count, 5 + 1 + 3 + 16)
    try await w.same()
}
test("a second Mac, and Obsidian saving by swapping files") {
    let w = try await World()
    try await w.sync()
    let there = w.dir.appendingPathComponent("vault2")
    try fm.createDirectory(at: there, withIntermediateDirectories: true)
    let mac2 = VaultEngine(server: w.me, stateURL: w.dir.appendingPathComponent("state2.json"), settle: 0, goneAfter: 0, trash: bin)
    try await mac2.use(folder: there.path)
    _ = try await mac2.sync()
    try Data("swapped in".utf8).write(to: w.at("\(w.bio)/\(L1).md"), options: .atomic)
    try await w.sync()
    _ = try await mac2.sync()
    let other = there.appendingPathComponent("\(w.bio)/\(L1).md")
    eq(try String(contentsOf: other, encoding: .utf8), "swapped in")
    try Data("Mac 2".utf8).write(to: other)
    try w.write("\(w.bio)/\(L1).md", "Mac 1")
    _ = try await mac2.sync(); try await w.sync(); _ = try await mac2.sync()
    eq(Set(w.files().filter { $0.contains("01-06") }.map { w.read($0)! }), ["Mac 1", "Mac 2"])
    try await w.same()
}
test("the server went back to a backup") {
    let w = try await World()
    try await w.sync()
    try w.write("\(w.bio)/\(L1).md", "newest"); try w.write("\(w.bio)/After.md", "made after the backup")
    try await w.sync()
    // The Mac remembers changes the server has never heard of.
    var s = try JSONSerialization.jsonObject(with: Data(contentsOf: w.dir.appendingPathComponent("state.json"))) as! [String: Any]
    s["rev"] = 9999
    var notes = s["notes"] as! [String: [String: Any]]
    let after = notes.first { $0.value["path"] as! String == "After.md" }!
    notes[after.key] = nil
    notes["gone-from-the-backup"] = after.value
    s["notes"] = notes
    try await w.me.api("DELETE", "/notes/\(after.key)")
    try await w.me.edit("2027-01-06 Biology 210", "older")
    try JSONSerialization.data(withJSONObject: s).write(to: w.dir.appendingPathComponent("state.json"))
    w.restart()
    try await w.sync()
    eq(try await w.me.body("After"), "made after the backup")
    eq(Set(w.files().filter { $0.contains("01-06") }.map { w.read($0)! }), ["newest", "older"])
    try await w.same()
}
test("summaries you edited in Obsidian are left alone") {
    let w = try await World()
    try await w.sync()
    let p = "\(w.bio)/CourseLoad/Biology 210.md"
    try w.write(p, "my version")
    try await w.dates("2027-01-06", "2027-01-20")
    _ = try await w.engine.sync(force: true)
    eq(w.read(p), "my version")
    try fm.removeItem(at: w.at(p))
    _ = try await w.engine.sync(force: true)
    check(w.read(p)?.contains("Lecture 7") == true, "deleting it brings CourseLoad's back")
}
test("someone else signing in changes nothing") {
    let w = try await World(), x = try await World()
    let me = try await w.engine.account()
    _ = try await w.engine.sync(user: me)
    try w.write("\(w.bio)/\(L1).md", "mine")
    let mine = w.me.token
    w.me.token = x.me.token
    do { _ = try await w.engine.sync(user: me); check(false, "should stop") } catch {}
    eq(try await x.me.notes().filter { $0["written"] as! Bool }.count, 0)
    w.me.token = mine
    _ = try await w.engine.sync(user: me)
    try await w.same()
}
test("random edits on both sides always end the same, with nothing lost") {
    for seed in 1...20 {
        var rng = Seeded(UInt64(seed))
        let w = try await World()
        try await w.sync()
        var texts = Set<String>(), n = 0
        for _ in 0..<8 {
            for _ in 0..<Int.random(in: 1...4, using: &rng) {
                n += 1
                let t = "text \(seed)-\(n)"
                let files = w.files().filter { !$0.contains("other copy") }
                let f = files.randomElement(using: &rng)!
                switch Int.random(in: 0..<7, using: &rng) {
                case 0, 1: try w.write(f, (w.read(f) ?? "") + "\n" + t); texts.insert(t)
                case 2:
                    let f = "\(w.bio)/new\(Int.random(in: 0..<4, using: &rng)).md"
                    // Replacing a file's words is you deleting them, so only those stop counting.
                    let old = Set((w.read(f) ?? "").components(separatedBy: "\n"))
                    texts.subtract(old)
                    try w.write(f, t); texts.insert(t)
                case 3: try w.move(f, "Winter 2027/Moved/\(n).md")
                case 4:
                    let x = try await w.me.notes().randomElement(using: &rng)!
                    let full = try await w.me.api("GET", "/notes/\(x["id"]!)")
                    try await w.me.api("PATCH", "/notes/\(x["id"]!)", ["body": (full["body"] as! String) + "\n" + t, "base_rev": full["body_rev"]!, "client": "phone"]); texts.insert(t)
                case 5: try await w.me.api("PATCH", "/notes/\(try await w.me.notes().randomElement(using: &rng)!["id"]!)", ["title": "Renamed \(Int.random(in: 0..<3, using: &rng))"])
                default: try await w.me.api("POST", "/notes", ["class_id": w.classId, "title": "new\(Int.random(in: 0..<4, using: &rng))", "body": t]); texts.insert(t)
                }
            }
            if Bool.random(using: &rng) { eq(try await w.sync().paused, nil, "seed \(seed)") }
            if Bool.random(using: &rng) { w.restart() }
        }
        try await w.sync()
        try await w.same()
        let all = Set(w.files().compactMap { w.read($0) }.joined(separator: "\n").components(separatedBy: "\n"))
        eq(texts.subtracting(all).sorted(), [], "seed \(seed): writing lost")
    }
}
struct Seeded: RandomNumberGenerator {
    var s: UInt64
    init(_ x: UInt64) { s = x &* 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
}

for _ in 0..<60 {
    if let (_, r) = try? await URLSession.shared.data(from: URL(string: base + "/api/auth/me")!), (r as? HTTPURLResponse) != nil { break }
    try await Task.sleep(nanoseconds: 250_000_000)
}
let only = CommandLine.arguments.dropFirst().first
for (name, f) in cases where only == nil || (only!.hasPrefix("not ") ? !name.contains(only!.dropFirst(4)) : name.contains(only!)) {
    let before = failures
    do { try await f() } catch { failures += 1; print("  THREW \(error.localizedDescription) \(error)") }
    print(failures == before ? "ok    \(name)" : "FAIL  \(name)")
}
print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
