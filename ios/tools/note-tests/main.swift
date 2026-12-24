// The phone's notes against a real server. Run: ios/tools/note-tests/run.sh
import Foundation

let base = ProcessInfo.processInfo.environment["SERVER"]!, work = URL(fileURLWithPath: ProcessInfo.processInfo.environment["WORK"]!)
var checks = 0, failures = 0
func eq<T: Equatable>(_ a: T, _ b: T, _ what: String = "", line: Int = #line) {
    checks += 1
    if a != b { failures += 1; print("  FAILED line \(line): \(what) got \(a), want \(b)") }
}

final class Link: NoteServer, @unchecked Sendable {
    var token = "", down = false, loseNext = false
    var during: (() async -> Void)?
    static let plain: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c)
    }()
    func raw(_ method: String, _ path: String, _ query: [String: String] = [:], _ json: Data? = nil) async throws -> (status: Int, data: Data) {
        var u = URLComponents(string: base + "/api" + path.replacingOccurrences(of: " ", with: "%20"))!
        if !query.isEmpty { u.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var q = URLRequest(url: u.url!)
        q.httpMethod = method
        q.httpBody = json
        q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { q.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (d, r) = try await Link.plain.data(for: q)
        return ((r as! HTTPURLResponse).statusCode, d)
    }
    func call(_ method: String, _ path: String, query: [String: String], json: Data?) async throws -> (status: Int, data: Data) {
        if down { throw URLError(.notConnectedToInternet) }
        let r = try await raw(method, path, query, json)
        if method != "GET", let f = during { during = nil; await f() }
        if method != "GET", loseNext { loseNext = false; throw URLError(.networkConnectionLost) }
        return r
    }
    @discardableResult func api(_ m: String, _ p: String, _ j: [String: Any]? = nil) async throws -> [String: Any] {
        let r = try await raw(m, p, [:], try j.map { try JSONSerialization.data(withJSONObject: $0) })
        guard r.status < 300 else { throw NoteFailure(message: "\(m) \(p) \(r.status) \(String(decoding: r.data, as: UTF8.self))") }
        return (try JSONSerialization.jsonObject(with: r.data)) as? [String: Any] ?? [:]
    }
}

@MainActor final class World {
    let link = Link(), dir: URL
    var classId = "", store: NoteStore
    init() async throws {
        dir = work.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = NoteStore(server: link, folder: dir, client: "phone", delay: 60)
        let u = "u" + UUID().uuidString.prefix(8)
        try await link.api("POST", "/auth/register", ["username": u, "name": u, "password": "secret123"])
        link.token = try await link.api("POST", "/auth/token", ["username": u, "password": "secret123"])["token"] as! String
        try await link.api("PUT", "/terms/Winter 2027", ["start_date": "2027-01-06", "end_date": "2027-01-15"])
        classId = try await link.api("POST", "/classes", ["name": "Bio", "term": "Winter 2027", "meeting_days": "MWF"])["id"] as! String
        await store.refresh()
    }
    /// The app closing and opening again.
    func reopen() async {
        try? await Task.sleep(nanoseconds: 150_000_000)
        store = NoteStore(server: link, folder: dir, client: "phone", delay: 60)
    }
    func there(_ id: String) async throws -> [String: Any] { try await link.api("GET", "/notes/\(id)") }
    func elsewhere(_ id: String, _ body: String) async throws {
        try await link.api("PATCH", "/notes/\(id)", ["body": body, "base_rev": try await there(id)["body_rev"]!, "client": "mac"])
    }
}

@MainActor func run() async throws {
    // Reading, typing, and changes from Obsidian.
    var w = try await World()
    eq(w.store.inClass(w.classId).count, 5)
    let id = w.store.lecture(w.classId, "2027-01-06")!.id
    eq(w.store.notes[id]!.name, "Lecture 1")
    w.store.type(id, "typed")
    eq(w.store.state(id), .saving)
    await w.store.flush()
    eq(w.store.state(id), .saved)
    eq(try await w.there(id)["body"] as? String, "typed")
    try await w.elsewhere(id, "from Obsidian")
    await w.store.refresh()
    eq(w.store.text(id), "from Obsidian")

    // Numbers follow the semester's dates.
    try await w.link.api("PUT", "/terms/Winter 2027", ["start_date": "2027-01-04", "end_date": "2027-01-15"])
    await w.store.refresh()
    eq(w.store.notes[id]!.name, "Lecture 2")

    // No signal: reading, typing and new notes still work, through a restart.
    w.link.down = true
    w.store.type(id, "typed offline")
    let new = w.store.create(classId: w.classId, term: "Winter 2027", today: "2027-01-06")!
    w.store.type(new, "made offline")
    try await w.store.rename(new, "Exam ideas")
    await w.store.flush()
    eq(w.store.state(id), .waiting)
    await w.reopen()
    await w.store.refresh()
    eq(w.store.text(id), "typed offline"); eq(w.store.text(new), "made offline")
    w.link.down = false
    await w.store.refresh()
    await w.store.flush()
    eq(try await w.there(id)["body"] as? String, "typed offline")
    eq(try await w.there(new)["title"] as? String, "Exam ideas"); eq(try await w.there(new)["body"] as? String, "made offline")
    eq(w.store.drafts.count, 0)

    // An answer that got lost: no copies.
    w.link.loseNext = true
    w.store.type(id, "one")
    await w.store.flush()
    w.store.type(id, "one two")
    await w.store.flush()
    eq(try await w.there(id)["body"] as? String, "one two")
    w.link.loseNext = true
    let twice = w.store.create(classId: nil, term: "Winter 2027", title: "Twice", today: "2027-01-06")!
    await w.store.flush()
    w.store.type(twice, "text")
    await w.store.flush()
    await w.store.refresh()
    eq(w.store.all.filter { $0.title.hasPrefix("Twice") }.map(\.title), ["Twice"]); eq(try await w.there(twice)["body"] as? String, "text")
    eq(w.store.moved.count, 0)

    // Changed in both places, still typing while it's sent: both kept, and typing goes on in the copy.
    try await w.elsewhere(id, "theirs")
    w.store.type(id, "mine")
    let s = w.store
    w.link.during = { await MainActor.run { s.type(id, "mine, and more") } }
    await w.store.flush()
    let copy = w.store.moved[id]!
    eq(w.store.text(id), "theirs"); eq(w.store.text(copy), "mine, and more")
    await w.store.flush()
    eq(try await w.there(copy)["body"] as? String, "mine, and more"); eq(try await w.there(id)["body"] as? String, "theirs")

    // Deleted in Obsidian while typing here: writing brings it back.
    w.store.type(id, "still writing")
    try await w.link.api("DELETE", "/notes/\(id)")
    await w.store.refresh()
    await w.store.flush()
    eq(try await w.there(id)["body"] as? String, "still writing"); eq(try await w.there(id)["deleted_at"] is NSNull, true)

    // Delete, restore, move.
    try await w.store.delete(id)
    eq(w.store.notes[id] == nil, true)
    eq(try await w.store.recentlyDeleted().map(\.id), [id])
    try await w.store.restore(id)
    eq(w.store.text(id), "still writing")
    try await w.store.move(new, classId: nil, term: "Winter 2027")
    eq(w.store.notes[new]!.class_id, nil); eq(w.store.notes[new]!.folder, "")
    try await w.link.api("DELETE", "/notes/\(new)")
    await w.store.refresh()
    eq(w.store.notes[new] == nil, true)

    // Too big: kept here, and it says why.
    w.store.type(id, String(repeating: "x", count: 1_100_000))
    await w.store.flush()
    if case .refused = w.store.state(id) {} else { eq("not refused", "refused") }
    w.store.type(id, "small again")
    await w.store.flush()
    eq(w.store.state(id), .saved)

    // Someone else signs in on this phone: they see theirs, and unsent typing waits for its owner.
    w.link.down = true
    w.store.type(id, "private")
    await w.store.flush()
    w.store.signedOut()
    let x = try await World()
    let mine = w.link.token
    w.link.token = x.link.token
    w.link.down = false
    await w.store.refresh()
    await w.store.flush()
    eq(w.store.notes[id] == nil, true); eq(w.store.text(id), "")
    w.store.signedOut()
    w.link.token = mine
    await w.store.refresh()
    await w.store.flush()
    eq(try await w.there(id)["body"] as? String, "private")

    // Buttons, matching the website's.
    func f(_ t: String, _ a: Int, _ n: Int, _ k: NoteMarkdown.Tool) -> String { NoteMarkdown.format(t, NSRange(location: a, length: n), k).text }
    eq(f("one two", 4, 3, .bold), "one **two**"); eq(f("one **two**", 6, 3, .bold), "one two")
    eq(f("**a**", 2, 1, .italic), "***a***"); eq(f("a\nb", 0, 3, .number), "1. a\n2. b"); eq(f("- a\n- b", 0, 7, .bullet), "a\nb")
    eq(f("🧬 cell", 3, 0, .heading), "## 🧬 cell"); eq(f("- a", 3, 0, .task), "- [ ] a"); eq(f("", 0, 0, .bullet), "- ")
    eq(NoteMarkdown.continueList("- a", at: 3)?.text, "- a\n- "); eq(NoteMarkdown.continueList("9. a", at: 4)?.text, "9. a\n10. ")
    eq(NoteMarkdown.continueList("- a\n- ", at: 6)?.text, "- a\n"); eq(NoteMarkdown.continueList("- [x] a", at: 7)?.text, "- [x] a\n- [ ] ")
    eq(NoteMarkdown.continueList("plain", at: 5) == nil, true)
    eq(NoteMarkdown.moveCursor("abc", "Xabc", 2), 3); eq(NoteMarkdown.moveCursor("abc", "abcd", 2), 2)
    noteText()
}

/// The same cases as the website's frontend/tests/noteText.test.mjs.
@MainActor func noteText() {
    let green = "<mark style=\"background: #BBFABBA6;\">"
    func reads(_ s: String) -> String {
        NoteText.runs(s).map { r in r.inside.reversed().reduce(r.text) { "\($1.kind)\($1.color.map { ":\($0)" } ?? "")(\($0))" } }.joined()
    }
    eq(reads("a **b** c *d* e"), "a bold(b) c italic(d) e")
    eq(reads("***both***"), "bold(italic(both))"); eq(reads("**a *b***"), "bold(a )bold(italic(b))")
    eq(reads("*it **b** x* y"), "italic(it )italic(bold(b))italic( x) y"); eq(reads("*it **b***"), "italic(it )italic(bold(b))")
    eq(reads("__b__ _i_ snake_case_name"), "bold(b) italic(i) snake_case_name")
    eq(reads("==**y** z== ~~s~~"), "highlight:yellow(bold(y))highlight:yellow( z) strike(s)")
    eq(reads("\(green)a **b**</mark>c"), "highlight:green(a )highlight:green(bold(b))c")
    eq(reads("2 * 3 * 4 and a == b"), "2 * 3 * 4 and a == b"); eq(reads("** a ** *"), "** a ** *")
    eq(reads(#"`**a**` \*b\* $x_1 * y_2$ $5 and $6"#), "code(**a**) *b* math(x_1 * y_2) $5 and $6")
    eq(reads("[[Cells|the *cell*]] ![[pic.png|200]] %%hid%%"), "wiki(the *cell*) embed(pic.png)embed( (in Obsidian)) ")
    eq(NoteText.spans("[x](javascript:alert(1))")[0].href == nil, true)
    eq(NoteText.spans("see https://a.com/b_c.")[0].href, "https://a.com/b_c")
    eq(reads("🧬 **b** é *i*"), "🧬 bold(b) é italic(i)")
    eq(NoteText.Highlight.from(" class=\"hltr-purple\""), .purple); eq(NoteText.Highlight.from(" style=\"background:#ABF7F7A6\""), .blue)
    eq(NoteText.Highlight.from(""), .yellow)

    func press(_ marked: String, _ style: NoteText.Style) -> String {
        let s = marked as NSString, a = s.range(of: "[").location, b = s.range(of: "]").location - 1
        let r = NoteText.toggle(marked.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: ""), NSRange(location: a, length: b - a), style)
        let t = r.text as NSString
        return t.substring(to: r.selection.location) + "[" + t.substring(with: r.selection) + "]" + t.substring(from: NSMaxRange(r.selection))
    }
    eq(press("a [word]", .bold), "a **[word]**"); eq(press("a [word ]b", .bold), "a **[word]** b"); eq(press("a w[]ord", .bold), "a **w[]ord**")
    eq(press("a [] b", .italic), "a *[]* b"); eq(press("[- one\n- two]", .bold), "- **[one**\n- **two]**")
    eq(press("[a b] c", .highlight(.yellow)), "==[a b]== c"); eq(press("[a b] c", .highlight(.green)), "\(green)[a b]</mark> c")
    eq(press("a [] b", .highlight(.green)), "a [] b"); eq(press("🧬 [b🧬]", .bold), "🧬 **[b🧬]**")
    eq(press("a **[word]**", .bold), "a [word]"); eq(press("a **wo[]rd** b", .bold), "a wo[]rd b")
    eq(press("***[a]***", .bold), "*[a]*"); eq(press("***[a]***", .italic), "**[a]**"); eq(press("**[a]**", .italic), "***[a]***")
    eq(press("==[a]==", .highlight(.yellow)), "[a]"); eq(press("==[a]==", .highlight(.green)), "\(green)[a]</mark>")
    eq(press("\(green)[a]</mark>", .highlight(.green)), "[a]"); eq(press("[**a**]", .bold), "[a]")
    eq(press("- **[one**\n- **two]**", .bold), "- [one\n- two]")
    eq(press("a **word[]**", .bold), "a **word**[]"); eq(press("a **word**[]", .bold), "a **word[]**")
    eq(press("a **[]**", .bold), "a []"); eq(press("a *[]*", .italic), "a []"); eq(press("a **[]**", .italic), "a ***[]***")
    eq(press("**a b[c** d]", .italic), "*[**a bc** d]*"); eq(press("[a **b** c]", .bold), "**[a b c]**"); eq(press("`co[de]`", .bold), "**[`code`]**")
    let on = NoteText.active("a ==**b**==", NSRange(location: 6, length: 1))
    eq(on.bold && !on.italic && on.highlight == .yellow, true)

    func cut(_ marked: String) -> String? {
        let at = (marked as NSString).range(of: "|").location, t = marked.replacingOccurrences(of: "|", with: "")
        return NoteText.deleteNearTags(t, at).map { (t as NSString).replacingCharacters(in: $0, with: "") }
    }
    eq(cut("x\(green)ab</mark>|c"), "x\(green)a</mark>c"); eq(cut("xy\(green)|ab</mark>"), "x\(green)ab</mark>")
    eq(cut("x\(green)a|</mark>c"), "xc"); eq(cut("one\n\(green)|a</mark>"), "one\(green)a</mark>")
    eq(cut("x\(green)ab|</mark>"), nil); eq(cut("ab|"), nil); eq(cut("x\(green)a🧬</mark>|"), "x\(green)a</mark>")

    func types(_ s: String) -> String {
        NoteText.blocks(s).map { b -> String in
            switch b {
            case .heading: return "h"
            case .para: return "p"
            case .list(let l): return "l" + l.map { "\($0.depth)\($0.number.map { "#\($0)" } ?? "")\($0.checked.map { $0 ? "x" : "o" } ?? "")@\($0.line)=\($0.text)" }.joined(separator: ",")
            case .code(let c): return "c(\(c))"
            case .rule: return "r"
            case .quote(let t, let inner): return "q[\(t ?? "")]\(inner.count)"
            case .table(let h, let r): return "t\(h)\(r)"
            }
        }.joined(separator: " ")
    }
    eq(types("---\ntags: a\n---\n# Hi\ntext\nmore\n\n- a\n- b\n\n---\n> q\n```\n# no\n```"), "h p l0@7=a,0@8=b r q[]1 c(# no)")
    eq(types("---\nnot closed"), "r p"); eq(types("a\n\n- x\n  - y\n    wrapped\n1. [x] z"), "p l0@2=x,1@3=y\nwrapped,0#1x@5=z")
    eq(types("> [!tip] On the exam\n> know *this*\n> - [ ] do"), "q[On the exam]2"); eq(types("> [!warning]\n> x"), "q[Warning]1")
    eq(types("a | b\n--|--\n1 | 2\n3"), "t[\"a\", \"b\"][[\"1\", \"2\"]] p"); eq(types("a\n%%hid\nden%%\nb"), "p p"); eq(types(""), "")
    eq(NoteText.toggleTask("a\n- [ ] b\n- [x] c", line: 1), "a\n- [x] b\n- [x] c"); eq(NoteText.toggleTask("> - [x] c\r\nz", line: 0), "> - [ ] c\r\nz")
}

for _ in 0..<60 {
    if (try? await Link().raw("GET", "/auth/me")) != nil { break }
    try await Task.sleep(nanoseconds: 250_000_000)
}
do { try await run() } catch { failures += 1; print("THREW \(error.localizedDescription) \(error)") }
print("\(checks) checks, \(failures) failed")
exit(failures == 0 ? 0 : 1)
