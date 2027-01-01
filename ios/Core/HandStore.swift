import Combine
import Foundation

// Handwritten pages: kept on the device so they open with no signal, saved after every stroke, and
// uploaded when you pause. It works like NoteStore.swift. No screens and no drawing in here (that's
// App/B/HandInk.swift), so ios/tools/hand-tests can run it against a real server.

struct HandPage: Codable, Identifiable, Hashable {
    let id: String
    var kind = "page"
    var class_id: String?
    var term: String
    var date: String
    var number: Int?
    var title: String
    var paper = "grid"
    var blank = false
    var file_kind: String?
    var file_id: String?
    var file_page: Int?
    var text = ""  // what the handwriting says, as far as it could be read
    var text_rev = 0
    var ink_rev = 0
    var updated_at: String?
    var deleted_at: String?

    var name: String { kind == "lecture" && title.isEmpty ? number.map { "Lecture \($0)" } ?? "Lecture notes" : title.isEmpty ? "Untitled" : title }
}

/// What the store needs from the server. Throws only when the server can't be reached.
protocol HandServer: Sendable {
    func send(_ method: String, _ path: String, query: [String: String], body: Data?, type: String?) async throws -> (status: Int, data: Data)
}

@MainActor
final class HandStore: ObservableObject {
    /// Writing the server doesn't have yet. The drawing itself is in <id>.draft.
    struct Draft: Codable, Equatable {
        struct New: Codable, Equatable { var kind: String; var class_id: String?; var term: String; var date: String; var title: String }
        var user: String
        var base: Int  // the version it was drawn on top of
        var new: New?  // a page made here that the server hasn't seen
    }
    private struct Saved: Codable { var user: String, rev: Int, pages: [HandPage], unread: [String: Int] }
    enum SaveState: Equatable { case saved, saving, waiting, refused(String) }

    @Published private(set) var pages: [String: HandPage] = [:]
    @Published private(set) var drafts: [String: Draft] = [:]
    /// After a clash, writing carries on in the other copy: old page -> copy.
    @Published private(set) var moved: [String: String] = [:]
    @Published private(set) var refused: [String: String] = [:]
    @Published private(set) var unreachable = false
    @Published private(set) var loaded = false
    /// The server is from before handwriting.
    @Published private(set) var unsupported = false

    /// Makes the PDF everything else shows, and says whether the page is empty. Without it nothing can be sent.
    var render: (@Sendable (_ ink: Data, _ paper: String) async throws -> (pdf: Data, blank: Bool))?
    /// Reads the handwriting. Nil if this device can't.
    var read: (@Sendable (_ ink: Data) async -> String?)?
    /// Keep every page's drawing here, so it opens with no signal.
    var keepsInk = false

    private var fresh: [String: HandPage] = [:]  // opened, but nothing written yet
    private var showing: [String: Int] = [:]  // the version on screen here
    private var strokes: [String: Int] = [:]  // goes up with every save, to notice writing during an upload
    private var unread: [String: Int] = [:]  // versions sent from here that haven't been read yet
    private var user = ""
    private var rev = 0
    private var session = 0
    private var fails = 0
    private var waitingSince: Date?
    private var held: [String: Int] = [:]  // pages whose newest stroke is still being packed up
    private var sending: Task<Void, Never>?
    private var sendingId: String?
    private var refreshing: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var reading: Task<Void, Never>?
    private let server: HandServer
    private let folder: URL
    private let client: String
    private let delay: Double
    private let quiet: Double
    private let disk = DispatchQueue(label: "courseload.hand", qos: .userInitiated)

    init(server: HandServer, folder: URL, client: String, delay: Double = 3, quiet: Double = 12) {
        self.server = server
        self.folder = folder.appendingPathComponent("hand", isDirectory: true)
        self.client = client
        self.delay = delay
        self.quiet = quiet
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        func load<T: Decodable>(_ name: String) -> T? { (try? Data(contentsOf: file(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        if let s: Saved = load("pages.json") {
            user = s.user; rev = s.rev; unread = s.unread
            pages = Dictionary(s.pages.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            loaded = true
        }
        // One whose drawing never reached the disk has nothing in it to send.
        drafts = (load("drafts.json") ?? [:]).filter { FileManager.default.fileExists(atPath: file($0.key + ".draft").path) }
    }

    // MARK: on the device

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

    private func save<T: Encodable>(_ value: T, _ name: String) {
        guard let d = try? JSONEncoder().encode(value) else { return }
        let url = file(name)
        disk.async { try? d.write(to: url, options: .atomic) }
    }
    private func saveDrafts() { save(drafts, "drafts.json") }
    private func savePages() { save(Saved(user: user, rev: rev, pages: Array(pages.values), unread: unread), "pages.json") }

    /// Reads and writes happen in the order they were asked for.
    private func onDisk<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { c in disk.async { c.resume(returning: work()) } }
    }

    /// Signing out clears the pages. Writing that was never sent stays, and goes when that person signs in again.
    func signedOut() {
        session += 1
        timer?.cancel(); reading?.cancel(); reading = nil
        pages = [:]; fresh = [:]; moved = [:]; refused = [:]; showing = [:]; unread = [:]
        user = ""; rev = 0; loaded = false
        let keep = Set(drafts.keys.map { $0 + ".draft" } + ["drafts.json"]), folder = folder
        disk.async { for f in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !keep.contains(f) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f)) } }
    }

    // MARK: what the screens read

    private func mine(_ id: String) -> Draft? { drafts[id].flatMap { $0.user == user ? $0 : nil } }
    var all: [HandPage] { Array(pages.values) }
    func page(_ id: String) -> HandPage? { pages[id] ?? fresh[id] }
    /// A page opened here that nothing has been written on.
    func isFresh(_ id: String) -> Bool { pages[id] == nil && fresh[id] != nil }
    /// The handwriting for one class meeting.
    func lecture(_ classId: String, _ date: String) -> HandPage? { pages.values.filter { $0.kind == "lecture" && $0.class_id == classId && $0.date == date }.min { $0.id < $1.id } }
    /// The days of a class that have handwriting.
    func drawn(_ classId: String) -> Set<String> { Set(pages.values.filter { $0.kind == "lecture" && $0.class_id == classId && !$0.blank }.map(\.date)) }
    /// The ones listed by themselves: your own pages, and a lecture's when it has no typed note to share a row with.
    static func loose(_ pages: [HandPage], beside notes: [NoteItem]) -> [HandPage] {
        let typed = Set(notes.filter { $0.kind == "lecture" }.map { ($0.class_id ?? "") + $0.date })
        return pages.filter { $0.kind == "page" || $0.kind == "lecture" && !$0.blank && !typed.contains(($0.class_id ?? "") + $0.date) }
    }
    func state(_ id: String) -> SaveState {
        if let r = refused[id] { return .refused(r) }
        guard mine(id) != nil else { return .saved }
        return unreachable ? .waiting : .saving
    }
    /// A newer version than the one on screen is here, and nothing written here would be lost by showing it.
    func isStale(_ id: String) -> Bool {
        guard let p = pages[id], let s = showing[id], mine(id) == nil, sendingId != id else { return false }
        return p.ink_rev != s
    }

    // MARK: loading

    private struct Changes: Decodable { var user: String, rev: Int, reset: Bool, full: Bool, drawings: [HandPage] }
    private struct Listing: Decodable { var drawings: [HandPage] }

    func refresh() async {
        if let r = refreshing { await r.value; return }
        let t = Task { await self.load() }
        refreshing = t
        await t.value
        refreshing = nil
        if !drafts.isEmpty { schedule(0) }
        if !unread.isEmpty, reading == nil { readSoon() }
        if keepsInk { await fetchAll() }
    }

    private func ask(_ method: String, _ path: String, query: [String: String] = [:], json: [String: Any]? = nil) async throws -> (status: Int, data: Data) {
        try await server.send(method, path, query: query, body: try json.map { try JSONSerialization.data(withJSONObject: $0) }, type: json == nil ? nil : "application/json")
    }

    private func load() async {
        let started = session
        do {
            var r = try await ask("GET", "/drawings/changes", query: ["since": "\(rev)"])
            guard started == session else { return }
            // Once pages have loaded, the server has them: something in between is answering.
            unsupported = r.status == 404 && !loaded
            unreachable = r.status == 404 && loaded
            guard r.status == 200, var c = try? JSONDecoder().decode(Changes.self, from: r.data) else { return }
            if c.user != user {
                if rev != 0 {
                    pages = [:]; unread = [:]; rev = 0
                    r = try await ask("GET", "/drawings/changes", query: ["since": "0"])
                    guard started == session, r.status == 200, let again = try? JSONDecoder().decode(Changes.self, from: r.data) else { return }
                    c = again
                }
                user = c.user
            }
            var next = c.full ? pages.filter { mine($0.key) != nil } : pages
            for p in c.drawings {
                // One being written on stays open; saving it brings it back.
                if p.deleted_at == nil || mine(p.id) != nil { next[p.id] = p } else { next[p.id] = nil }
            }
            if c.reset {  // an old backup was put back: pages it doesn't have are sent again from here
                let there = Set(c.drawings.map(\.id))
                for p in pages.values where !there.contains(p.id) && mine(p.id) == nil {
                    guard let ink = await cached(p.id) else { continue }
                    var p = p
                    p.ink_rev = 0
                    next[p.id] = p
                    begin(p.id, base: 0, new: .init(kind: p.kind, class_id: p.class_id, term: p.term, date: p.date, title: p.title))
                    put(ink.data, p.id)
                }
            }
            // Fields this device changed and hasn't sent yet.
            for id in drafts.keys { if let was = pages[id], next[id] != nil, mine(id) != nil { next[id]?.paper = was.paper } }
            if next != pages { pages = next }
            rev = c.rev
            loaded = true
            savePages()
            prune()
        } catch {
            if started == session { unreachable = true }
        }
    }

    /// Lecture numbers move when the semester's dates do, without the pages changing.
    func refreshNames() async {
        let started = session
        guard let r = try? await ask("GET", "/drawings"), started == session, r.status == 200, let l = try? JSONDecoder().decode(Listing.self, from: r.data) else { return }
        for p in l.drawings where pages[p.id].map({ $0.number != p.number || $0.term != p.term }) == true { pages[p.id]?.number = p.number; pages[p.id]?.term = p.term }
    }

    // MARK: drawings and PDFs

    /// The newest drawing kept here, and which version it is.
    private func cached(_ id: String) async -> (data: Data, rev: Int)? {
        let folder = folder
        return await onDisk {
            let all = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(id + ".") && $0.hasSuffix(".ink") }
                .compactMap { n in Int(n.dropFirst(id.count + 1).dropLast(4)).map { (n, $0) } }.sorted { $0.1 > $1.1 }
            for (n, rev) in all { if let d = try? Data(contentsOf: folder.appendingPathComponent(n)) { return (d, rev) } }
            return nil
        }
    }
    private func exact(_ id: String, _ rev: Int, _ ext: String) async -> Data? { let u = file("\(id).\(rev).\(ext)"); return await onDisk { try? Data(contentsOf: u) } }

    private func fetch(_ id: String, _ ext: String) async throws -> (data: Data, rev: Int) {
        for _ in 0..<3 {
            guard let p = pages[id] else { break }
            if let d = await exact(id, p.ink_rev, ext) { return (d, p.ink_rev) }
            let r = try await ask("GET", "/drawings/\(id)/\(ext)", query: ["rev": "\(p.ink_rev)"])
            unreachable = false
            if r.status == 200 {
                let u = file("\(id).\(p.ink_rev).\(ext)")
                disk.async { try? r.data.write(to: u, options: .atomic) }
                return (r.data, p.ink_rev)
            }
            guard r.status == 409 else { break }
            await load()  // it was changed a moment ago
        }
        throw NoteFailure(message: "This page couldn't be opened.")
    }

    /// The drawing to show and write on: what was written here last, else the server's. Nil for a new page.
    func open(_ id: String) async throws -> Data? {
        for _ in 0..<250 where held[id] != nil { try? await Task.sleep(nanoseconds: 20_000_000) }
        moved[id] = nil
        if let d = mine(id) {
            let u = file(id + ".draft")
            if let data = await onDisk({ try? Data(contentsOf: u) }) { showing[id] = d.base; return data }
        }
        guard pages[id] != nil else { showing[id] = 0; return nil }
        do {
            let r = try await fetch(id, "ink")
            showing[id] = r.rev
            return r.data
        } catch {
            // An older version is better than nothing. Writing on it can't replace the newer one: that would be a clash.
            if let old = await cached(id) { showing[id] = old.rev; return old.data }
            throw error is NoteFailure ? error : NoteFailure(message: "Can't reach your CourseLoad server right now.")
        }
    }

    /// The PDF, for everywhere that only shows the page.
    func pdf(_ id: String) async throws -> Data {
        do { return try await fetch(id, "pdf").data } catch { throw error is NoteFailure ? error : NoteFailure(message: "Can't reach your CourseLoad server right now.") }
    }

    private func fetchAll() async {
        let started = session
        for p in pages.values.sorted(by: { $0.date > $1.date }) where mine(p.id) == nil {
            guard started == session, !unreachable else { return }
            let u = file("\(p.id).\(p.ink_rev).ink")
            if await onDisk({ FileManager.default.fileExists(atPath: u.path) }) { continue }
            do { _ = try await fetch(p.id, "ink") } catch is NoteFailure { continue } catch { return }
        }
    }

    /// Remove versions that have been replaced, and pages that are gone.
    private func prune() {
        let now = pages.mapValues(\.ink_rev), folder = folder
        disk.async {
            let all = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [], names = Set(all)
            for f in all where f.hasSuffix(".ink") || f.hasSuffix(".pdf") {
                let part = f.split(separator: ".").map(String.init)
                guard part.count == 3 else { continue }
                if let r = now[part[0]], part[1] == "\(r)" || !names.contains("\(part[0]).\(r).\(part[2])") { continue }
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(f))
            }
        }
    }

    // MARK: writing

    private func begin(_ id: String, base: Int, new: Draft.New?) {
        drafts[id] = Draft(user: user, base: base, new: new)
        saveDrafts()  // before the drawing: a drawing nobody knows about would be lost
    }
    private func put(_ ink: Data, _ id: String) {
        strokes[id, default: 0] += 1
        let u = file(id + ".draft")
        disk.async { try? ink.write(to: u, options: .atomic) }
    }

    /// A stroke is about to be saved. Opening the page somewhere else waits for it.
    func hold(_ id: String) { held[id, default: 0] += 1 }
    func letGo(_ id: String) { if let n = held[id] { held[id] = n > 1 ? n - 1 : nil } }

    /// A new page, not kept until something is written on it.
    func make(kind: String = "page", classId: String?, term: String, date: String, number: Int? = nil) -> String? {
        guard !user.isEmpty, !unsupported else { return nil }
        let id = UUID().uuidString.lowercased()
        fresh[id] = HandPage(id: id, kind: kind, class_id: classId, term: term, date: date, number: number, title: "")
        return id
    }

    /// Called after every stroke.
    func write(_ given: String, _ ink: Data) {
        let id = moved[given] ?? given
        if let f = fresh[id], pages[id] == nil {
            pages[id] = f
            fresh[id] = nil
            savePages()
        }
        guard let p = pages[id] else { return }
        refused[id] = nil
        if mine(id) == nil {
            let isNew = p.ink_rev == 0
            begin(id, base: showing[id] ?? p.ink_rev, new: isNew ? .init(kind: p.kind, class_id: p.class_id, term: p.term, date: p.date, title: p.title) : nil)
        }
        put(ink, id)
        pages[id]?.updated_at = ISO8601DateFormatter().string(from: Date())
        reading?.cancel()
        reading = nil
        let since = waitingSince ?? Date()
        waitingSince = since
        // Someone who never pauses is still sent about once a minute.
        schedule(Date().timeIntervalSince(since) > 45 ? 0 : delay)
    }

    private func schedule(_ seconds: Double) {
        if seconds == 0, sending != nil { return }  // it carries on by itself
        timer?.cancel()
        timer = Task {
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
            if !Task.isCancelled { await self.flush() }
        }
    }

    /// Send everything that's waiting, one page at a time.
    func flush() async {
        // Whoever asks while one is on its way gets another after it, with the newest writing.
        while let s = sending { await s.value }
        let t = Task { await self.sendAll(); self.sending = nil }
        sending = t
        await t.value
        waitingSince = nil
        if drafts.keys.contains(where: { mine($0) != nil && refused[$0] == nil }), render != nil {
            schedule(unreachable ? [3, 10, 30][min(fails, 2)] : delay)
            if unreachable { fails += 1 }
        } else { fails = 0 }
        if !unread.isEmpty { readSoon() }
    }

    private struct Reply: Decodable { var drawing: HandPage; var copy: HandPage? }

    private static func form(_ fields: [String: String], _ files: [(name: String, data: Data)]) -> (body: Data, type: String) {
        let edge = "courseload-" + UUID().uuidString
        var d = Data()
        for (k, v) in fields { d.append(Data("--\(edge)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8)) }
        for f in files {
            d.append(Data("--\(edge)\r\nContent-Disposition: form-data; name=\"\(f.name)\"; filename=\"\(f.name)\"\r\nContent-Type: application/octet-stream\r\n\r\n".utf8))
            d.append(f.data)
            d.append(Data("\r\n".utf8))
        }
        d.append(Data("--\(edge)--\r\n".utf8))
        return (d, "multipart/form-data; boundary=" + edge)
    }

    private func sendAll() async {
        guard let render else { return }
        let started = session
        for id in drafts.keys.sorted() {
            guard let d = mine(id), refused[id] == nil else { continue }
            sendingId = id
            defer { sendingId = nil }
            let at = strokes[id] ?? 0, paper = pages[id]?.paper ?? "grid", u = file(id + ".draft")
            guard let ink = await onDisk({ try? Data(contentsOf: u) }) else { continue }
            let pdf: Data, blank: Bool
            do { (pdf, blank) = try await render(ink, paper) } catch {
                refused[id] = "This page couldn't be saved. It's still on this device."
                continue
            }
            guard started == session else { return }
            var f = ["base_rev": "\(d.base)", "client": client, "paper": paper, "blank": blank ? "true" : "false"]
            if let n = d.new {
                f["kind"] = n.kind; f["term"] = n.term; f["date"] = n.date; f["title"] = n.title
                if let c = n.class_id { f["class_id"] = c }
            }
            let form = Self.form(f, [("ink", ink), ("pdf", pdf)])
            let result: (status: Int, data: Data)
            do { result = try await server.send("PUT", "/drawings/\(id)", query: [:], body: form.body, type: form.type) } catch {
                if started == session { unreachable = true }
                return
            }
            guard started == session else { return }
            unreachable = false
            guard (200..<300).contains(result.status), let r = try? JSONDecoder().decode(Reply.self, from: result.data) else {
                if (400..<500).contains(result.status), ![401, 408, 429].contains(result.status) {
                    if result.status == 400, d.new?.class_id != nil, await classIsGone(d.new?.class_id) {
                        // The class was deleted while this was waiting. The page goes to General.
                        drafts[id]?.new?.class_id = nil; pages[id]?.class_id = nil
                        if d.new?.kind == "lecture" { drafts[id]?.new?.kind = "page"; pages[id]?.kind = "page" }
                        saveDrafts()
                        continue
                    }
                    let detail = (try? JSONSerialization.jsonObject(with: result.data)) as? [String: Any]
                    refused[id] = detail?["detail"] as? String ?? "The server didn't accept it."
                    continue
                }
                unreachable = true  // it has a problem of its own; try again later
                return
            }
            let more = (strokes[id] ?? 0) != at, saved = r.copy ?? r.drawing, title = drafts[id]?.new?.title
            var kept = r.drawing
            if more { kept.paper = pages[id]?.paper ?? kept.paper }
            pages[id] = kept
            showing[id] = r.drawing.ink_rev
            if r.copy != nil {
                // Changed somewhere else too. That version kept the page; this writing is beside it.
                pages[saved.id] = saved
                moved[id] = saved.id
                showing[saved.id] = saved.ink_rev
                strokes[saved.id] = 0
                drafts[id] = nil
                if more { drafts[saved.id] = Draft(user: d.user, base: saved.ink_rev) }
                let from = file(id + ".draft"), to = file(saved.id + ".draft")
                disk.async { if more { try? FileManager.default.removeItem(at: to); try? FileManager.default.moveItem(at: from, to: to) } else { try? FileManager.default.removeItem(at: from) } }
            } else if more {
                drafts[id] = Draft(user: d.user, base: r.drawing.ink_rev)
            } else {
                drafts[id] = nil
                disk.async { try? FileManager.default.removeItem(at: u) }
            }
            if !more, r.copy == nil || saved.id != id {
                let a = file("\(saved.id).\(saved.ink_rev).ink"), b = file("\(saved.id).\(saved.ink_rev).pdf")
                disk.async { try? ink.write(to: a, options: .atomic); try? pdf.write(to: b, options: .atomic) }
            }
            if !blank || !saved.text.isEmpty { unread[saved.id] = saved.ink_rev }
            saveDrafts()
            savePages()
            // Named while it was on its way.
            if let sent = d.new?.title, let title, title != sent { try? await rename(id, title) }
        }
        prune()
    }

    private func classIsGone(_ id: String?) async -> Bool {
        guard let id, let r = try? await ask("GET", "/classes/\(id)") else { return false }
        return r.status == 404
    }

    // MARK: reading the handwriting

    private func readSoon() {
        reading?.cancel()
        guard read != nil else { unread = [:]; return }
        reading = Task {
            if quiet > 0 { try? await Task.sleep(nanoseconds: UInt64(quiet * 1e9)) }
            guard !Task.isCancelled else { return }
            await self.readAll()
            if !Task.isCancelled { self.reading = nil }
        }
    }

    /// Read what was written here since last time, and send the words for searching.
    func readAll() async {
        guard let read else { return }
        let started = session
        for (id, rev) in unread {
            guard mine(id) == nil, pages[id]?.ink_rev == rev else {
                if mine(id) == nil { unread[id] = nil }  // changed somewhere else since; that device reads it
                continue
            }
            guard let ink = await exact(id, rev, "ink") else { unread[id] = nil; continue }
            guard let text = await read(ink), started == session else { unread[id] = nil; continue }
            guard let r = try? await ask("PUT", "/drawings/\(id)/text", json: ["text": text, "ink_rev": rev]), started == session else { return }  // no signal: next time
            guard r.status < 500 else { return }
            unread[id] = nil
            if let p = try? JSONDecoder().decode(Reply.self, from: r.data).drawing, pages[id]?.ink_rev == rev { pages[id]?.text = p.text; pages[id]?.text_rev = p.text_rev }
        }
        savePages()
    }

    // MARK: naming, paper, moving and deleting

    private func change(_ method: String, _ path: String, _ json: [String: Any]? = nil) async throws -> HandPage {
        let r: (status: Int, data: Data)
        do { r = try await ask(method, path, json: json) } catch { throw NoteFailure(message: "Can't reach your CourseLoad server right now.") }
        guard (200..<300).contains(r.status), let reply = try? JSONDecoder().decode(Reply.self, from: r.data) else {
            let d = (try? JSONSerialization.jsonObject(with: r.data)) as? [String: Any]
            throw NoteFailure(message: d?["detail"] as? String ?? "That didn't work. Try again.")
        }
        return reply.drawing
    }

    private func patch(_ id: String, _ json: [String: Any]) async throws {
        if mine(id)?.new != nil { await flush() }
        guard mine(id)?.new == nil else { throw NoteFailure(message: "Can't reach your CourseLoad server right now.") }
        let p = try await change("PATCH", "/drawings/\(id)", json)
        guard var now = pages[id] else { return }
        now.title = p.title; now.class_id = p.class_id; now.term = p.term; now.kind = p.kind  // not the drawing: one may be on its way
        pages[id] = now
        savePages()
    }

    func rename(_ id: String, _ title: String) async throws {
        if fresh[id] != nil { fresh[id]?.title = title; objectWillChange.send(); return }
        if mine(id)?.new != nil {  // the server doesn't know it yet
            drafts[id]?.new?.title = title
            pages[id]?.title = title
            saveDrafts(); savePages()
            schedule(0)
            return
        }
        try await patch(id, ["title": title])
    }

    func move(_ id: String, classId: String?, term: String) async throws {
        if fresh[id] != nil { fresh[id]?.class_id = classId; fresh[id]?.term = term; objectWillChange.send(); return }
        try await patch(id, classId.map { ["class_id": $0] } ?? ["class_id": NSNull(), "term": term])
    }

    /// The PDF shows the paper, so this is saved like writing. `ink` is what's on the page now.
    func setPaper(_ id: String, _ paper: String, ink: Data) {
        if fresh[id] != nil { fresh[id]?.paper = paper; objectWillChange.send(); return }
        guard pages[id] != nil, pages[id]?.paper != paper else { return }
        pages[id]?.paper = paper
        savePages()
        write(id, ink)
    }

    func delete(_ id: String) async throws {
        if fresh[id] != nil { fresh[id] = nil; return }
        await flush()
        if mine(id)?.new == nil { _ = try await change("DELETE", "/drawings/\(id)") }  // else never sent, so there's nothing to tell the server
        drafts[id] = nil; pages[id] = nil; unread[id] = nil
        let u = file(id + ".draft")
        disk.async { try? FileManager.default.removeItem(at: u) }
        saveDrafts(); savePages(); prune()
    }

    /// Leaving a page nothing was written on.
    func forget(_ id: String) { fresh[id] = nil }

    func restore(_ id: String) async throws {
        let p = try await change("POST", "/drawings/\(id)/restore")
        pages[p.id] = p
        savePages()
    }

    func recentlyDeleted() async throws -> [HandPage] {
        guard let r = try? await ask("GET", "/drawings", query: ["deleted": "true"]), r.status == 200, let l = try? JSONDecoder().decode(Listing.self, from: r.data) else {
            throw NoteFailure(message: "Couldn't load deleted notes. Check your connection.")
        }
        return l.drawings
    }

    /// For the tests: everything asked of the disk so far is done.
    func settled() async { await onDisk {} }
}
