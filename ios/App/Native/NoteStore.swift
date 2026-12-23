import Combine
import Foundation

// Your notes, kept on the phone so they open with no signal, and saved as you type without
// losing anything (the web's lib/notes.js and lib/noteApi.js). No screens in here, so
// ios/tools/note-tests can run it against a real server.

struct NoteItem: Codable, Identifiable, Hashable {
    let id: String
    var class_id: String?
    var term: String
    var kind: String
    var date: String
    var number: Int?
    var scheduled: Bool
    var path: String
    var title: String
    var written: Bool
    var preview: String
    var body_rev: Int
    var updated_at: String?
    var deleted_at: String?
    var body: String?

    /// A lecture note you renamed shows its own name; one named by CourseLoad shows its lecture number.
    var name: String {
        guard kind == "lecture", title.hasPrefix(date) else { return title }
        return number.map { "Lecture \($0)" } ?? "Lecture notes"
    }
    /// The subfolder it's in, "Exam 1 / Ideas".
    var folder: String {
        var parts = path.split(separator: "/").dropLast().map(String.init)
        if kind == "lecture" { return "" }
        if class_id == nil, parts.first == "General" { parts.removeFirst() }
        return parts.joined(separator: " / ")
    }
}

struct NoteFolderInfo: Codable, Hashable {
    let id: String
    var kind: String
    var term: String
    var class_id: String?
}

/// What the store needs from the server. Throws only when the server can't be reached.
protocol NoteServer: Sendable {
    func call(_ method: String, _ path: String, query: [String: String], json: Data?) async throws -> (status: Int, data: Data)
}

struct NoteFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

@MainActor
final class NoteStore: ObservableObject {
    /// Typing the server doesn't have yet. It stays on the phone until it does.
    struct Draft: Codable, Equatable {
        struct New: Codable, Equatable { var class_id: String?; var term: String; var title: String }
        var user: String
        var body: String
        var base: Int  // the version it was typed on top of
        var new: New?  // a note made here that the server hasn't seen
    }
    private struct Saved: Codable {
        var user: String, rev: Int, notes: [NoteItem], folders: [NoteFolderInfo], currentTerm: String
    }
    enum SaveState: Equatable { case saved, saving, waiting, refused(String) }

    @Published private(set) var notes: [String: NoteItem] = [:]
    @Published private(set) var folders: [NoteFolderInfo] = []
    @Published private(set) var currentTerm = ""
    @Published private(set) var drafts: [String: Draft] = [:]
    /// After a clash, typing carries on in the other copy: old note -> copy.
    @Published private(set) var moved: [String: String] = [:]
    @Published private(set) var refused: [String: String] = [:]
    @Published private(set) var unreachable = false
    @Published private(set) var loaded = false
    /// The server is from before notes.
    @Published private(set) var unsupported = false

    private var user = ""
    private var rev = 0
    private let server: NoteServer
    private let folder: URL
    private let client: String
    private let disk = DispatchQueue(label: "courseload.notes")
    private var sending: Task<Void, Never>?
    private var sendingId: String?
    private var timer: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?
    private var session = 0  // goes up on sign-out, so late answers are ignored
    private let delay: Double
    private var fails = 0

    init(server: NoteServer, folder: URL, client: String, delay: Double = 0.8) {
        self.server = server
        self.folder = folder
        self.client = client
        self.delay = delay
        if let s: Saved = read("notes-cache.json") {
            user = s.user; rev = s.rev; folders = s.folders; currentTerm = s.currentTerm
            notes = Dictionary(s.notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            loaded = true
        }
        drafts = read("note-drafts.json") ?? [:]
    }

    // MARK: on the phone

    private func read<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: folder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write<T: Encodable & Sendable>(_ value: T, _ name: String) {
        let url = folder.appendingPathComponent(name)
        disk.async { if let d = try? JSONEncoder().encode(value) { try? d.write(to: url, options: .atomic) } }
    }

    private func saveCache() {
        write(Saved(user: user, rev: rev, notes: Array(notes.values), folders: folders, currentTerm: currentTerm), "notes-cache.json")
    }
    private func saveDrafts() { write(drafts, "note-drafts.json") }

    /// Signing out clears the notes. Typing that was never sent stays, and goes when that person signs in again.
    func signedOut() {
        session += 1
        timer?.cancel()
        notes = [:]; folders = []; moved = [:]; refused = [:]
        user = ""; rev = 0; currentTerm = ""; loaded = false
        let url = folder.appendingPathComponent("notes-cache.json")
        disk.async { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: what the screens read

    private func mine(_ id: String) -> Draft? { drafts[id].flatMap { $0.user == user ? $0 : nil } }
    func text(_ id: String) -> String { mine(id)?.body ?? notes[id]?.body ?? "" }
    var all: [NoteItem] { Array(notes.values) }
    func inClass(_ classId: String) -> [NoteItem] { notes.values.filter { $0.class_id == classId } }
    func lecture(_ classId: String, _ date: String) -> NoteItem? {
        notes.values.first { $0.kind == "lecture" && $0.class_id == classId && $0.date == date }
    }
    func state(_ id: String) -> SaveState {
        if let r = refused[id] { return .refused(r) }
        guard mine(id) != nil else { return .saved }
        return unreachable ? .waiting : .saving
    }

    // MARK: loading

    private struct Changes: Decodable {
        var user: String?, rev: Int, reset: Bool, full: Bool, folders: [NoteFolderInfo], notes: [NoteItem]
    }
    private struct Listing: Decodable { var notes: [NoteItem], folders: [NoteFolderInfo], current_term: String }

    /// Get what changed. `names` also refreshes lecture numbers, which move when the semester's dates do.
    func refresh(names: Bool = true) async {
        if let r = refreshing { await r.value; return }
        let t = Task { await self.load(names: names) }
        refreshing = t
        await t.value
        refreshing = nil
        if !drafts.isEmpty { schedule(0) }
    }

    private func load(names: Bool) async {
        let started = session
        do {
            var (status, data) = try await server.call("GET", "/notes/changes", query: ["since": "\(rev)"], json: nil)
            guard started == session else { return }
            unreachable = false
            unsupported = status == 404
            guard status == 200, var c = try? JSONDecoder().decode(Changes.self, from: data) else { return }
            if let who = c.user, who != user {
                if rev != 0 {
                    notes = [:]
                    rev = 0
                    (status, data) = try await server.call("GET", "/notes/changes", query: ["since": "0"], json: nil)
                    guard started == session, status == 200, let again = try? JSONDecoder().decode(Changes.self, from: data) else { return }
                    c = again
                }
                user = who
            }
            var next = c.full ? notes.filter { mine($0.key) != nil } : notes
            for n in c.notes {
                if n.deleted_at == nil { next[n.id] = n }
                // One being typed in stays open; saving it brings it back.
                else if mine(n.id) != nil { next[n.id] = n } else { next[n.id] = nil }
            }
            let changed = c.rev != rev || c.full || !loaded
            if changed { notes = next }
            if folders != c.folders { folders = c.folders }
            rev = c.rev
            loaded = true
            if names || changed {
                let (s, d) = try await server.call("GET", "/notes", query: [:], json: nil)
                guard started == session, s == 200, let l = try? JSONDecoder().decode(Listing.self, from: d) else { return }
                var named = notes
                for var n in l.notes {
                    guard let old = named[n.id], old.body_rev == n.body_rev else { continue }
                    n.body = old.body
                    named[n.id] = n
                }
                if named != notes { notes = named }
                currentTerm = l.current_term
                saveCache()
            }
        } catch {
            if started == session { unreachable = true }
        }
    }

    // MARK: typing

    func type(_ id: String, _ body: String) {
        guard let n = notes[id] else { return }
        let old = mine(id)
        guard body != (old?.body ?? n.body ?? "") else { return }
        refused[id] = nil
        if body == n.body ?? "", old?.new == nil, sendingId != id, n.deleted_at == nil {
            drafts[id] = nil
        } else {
            drafts[id] = Draft(user: user, body: body, base: old?.base ?? n.body_rev, new: old?.new)
        }
        saveDrafts()
        schedule(delay)
    }

    private func schedule(_ seconds: Double) {
        timer?.cancel()
        timer = Task {
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
            if !Task.isCancelled { await self.flush() }
        }
    }

    /// Send everything that's waiting, one note at a time.
    func flush() async {
        if let s = sending { await s.value }
        guard sending == nil else { return }
        let t = Task { await self.sendAll() }
        sending = t
        await t.value
        sending = nil
        let waiting = drafts.keys.contains { mine($0) != nil && refused[$0] == nil }
        if waiting {
            schedule(unreachable ? [3, 10, 30][min(fails, 2)] : delay)
            if unreachable { fails += 1 }
        } else {
            fails = 0
        }
    }

    private struct Reply: Decodable { var note: NoteItem; var copy: NoteItem? }

    private func sendAll() async {
        let started = session
        for id in drafts.keys.sorted() {
            guard let d = mine(id), refused[id] == nil else { continue }
            sendingId = id
            defer { sendingId = nil }
            var json: [String: Any] = ["body": d.body, "client": client]
            if let n = d.new {
                json["id"] = id
                json["title"] = n.title
                if let c = n.class_id { json["class_id"] = c } else { json["term"] = n.term }
            } else {
                json["base_rev"] = d.base
            }
            let result: (status: Int, data: Data)
            do {
                result = try await server.call(d.new == nil ? "PATCH" : "POST", d.new == nil ? "/notes/\(id)" : "/notes", query: [:],
                                               json: try JSONSerialization.data(withJSONObject: json))
            } catch {
                if started == session { unreachable = true }
                return
            }
            guard started == session else { return }
            unreachable = false
            guard (200..<300).contains(result.status), let r = try? JSONDecoder().decode(Reply.self, from: result.data) else {
                if result.status == 404, d.new == nil, let n = notes[id] {
                    // Gone for good on the server, but there's writing here: make it again.
                    drafts[id]?.new = .init(class_id: n.class_id, term: n.term, title: n.title)
                } else if (400..<500).contains(result.status), ![401, 408, 429].contains(result.status) {
                    let detail = (try? JSONSerialization.jsonObject(with: result.data)) as? [String: Any]
                    refused[id] = detail?["detail"] as? String ?? "The server didn't accept it."
                } else {
                    unreachable = true  // it has a problem of its own; try again later
                    return
                }
                saveDrafts()
                continue
            }
            let now = drafts[id]
            notes[id] = r.note
            if let copy = r.copy {
                // Changed somewhere else too. That version kept the note; this text is beside it.
                notes[copy.id] = copy
                drafts[id] = nil
                if let now, now.body != d.body { drafts[copy.id] = Draft(user: d.user, body: now.body, base: copy.body_rev) }
                moved[id] = copy.id
            } else if let now, now.body != d.body {
                drafts[id] = Draft(user: d.user, body: now.body, base: r.note.body_rev)
            } else {
                drafts[id] = nil
            }
            saveDrafts()
            saveCache()
        }
    }

    // MARK: making, naming and deleting

    /// A new note, which works with no signal: the server hears about it when it can.
    func create(classId: String?, term: String, title: String = "Untitled", today: String) -> String? {
        guard !user.isEmpty else { return nil }
        let id = UUID().uuidString.lowercased()
        notes[id] = NoteItem(id: id, class_id: classId, term: term, kind: "note", date: today, scheduled: false,
                             path: (classId == nil ? "General/" : "") + title + ".md", title: title, written: false, preview: "",
                             body_rev: 0, updated_at: nil, body: "")
        drafts[id] = Draft(user: user, body: "", base: 0, new: .init(class_id: classId, term: term, title: title))
        saveDrafts()
        saveCache()
        schedule(0)
        return id
    }

    private func ask(_ method: String, _ path: String, _ json: [String: Any]? = nil) async throws -> NoteItem {
        let r: (status: Int, data: Data)
        do { r = try await server.call(method, path, query: [:], json: try json.map { try JSONSerialization.data(withJSONObject: $0) }) } catch {
            throw NoteFailure(message: "Can't reach your CourseLoad server right now.")
        }
        guard (200..<300).contains(r.status), let reply = try? JSONDecoder().decode(Reply.self, from: r.data) else {
            let d = (try? JSONSerialization.jsonObject(with: r.data)) as? [String: Any]
            throw NoteFailure(message: d?["detail"] as? String ?? "That didn't work. Try again.")
        }
        return reply.note
    }

    /// The note for a class on a day, made if there isn't one.
    func openLecture(_ classId: String, _ date: String) async throws -> String {
        if let n = lecture(classId, date) { return n.id }
        let n = try await ask("POST", "/notes/lecture", ["class_id": classId, "date": date])
        notes[n.id] = n
        saveCache()
        return n.id
    }

    private func change(_ id: String, _ json: [String: Any]) async throws {
        await flush()
        guard mine(id)?.new == nil else { throw NoteFailure(message: "Can't reach your CourseLoad server right now.") }
        notes[id] = try await ask("PATCH", "/notes/\(id)", json)
        saveCache()
    }

    func rename(_ id: String, _ title: String) async throws {
        if mine(id)?.new != nil, sendingId != id {  // the server doesn't know it yet
            drafts[id]?.new?.title = title
            notes[id]?.title = title
            saveDrafts()
            schedule(0)
            return
        }
        try await change(id, ["title": title])
    }

    func move(_ id: String, classId: String?, term: String) async throws {
        try await change(id, classId.map { ["class_id": $0] } ?? ["class_id": NSNull(), "term": term])
    }

    func delete(_ id: String) async throws {
        await flush()
        guard mine(id)?.new == nil else {  // never sent, so there's nothing to tell the server
            drafts[id] = nil
            notes[id] = nil
            saveDrafts()
            saveCache()
            return
        }
        _ = try await ask("DELETE", "/notes/\(id)")
        drafts[id] = nil
        notes[id] = nil
        saveDrafts()
        saveCache()
    }

    func restore(_ id: String) async throws {
        let n = try await ask("POST", "/notes/\(id)/restore")
        notes[n.id] = n
        saveCache()
    }

    func recentlyDeleted() async throws -> [NoteItem] {
        guard let r = try? await server.call("GET", "/notes", query: ["deleted": "true"], json: nil), r.status == 200,
              let l = try? JSONDecoder().decode(Listing.self, from: r.data) else {
            throw NoteFailure(message: "Couldn't load deleted notes. Check your connection.")
        }
        return l.notes
    }
}

// MARK: lists

/// A class's notes in two lists (splitNotes in lib/notes.js): your own, then the lecture notes
/// with writing in them and the next class's. `blank` counts the lecture notes left out.
struct NoteGroups {
    var own: [NoteItem]
    var lectures: [NoteItem]
    var blank: Int
    var next: String?

    init(_ notes: [NoteItem], today: String, showAll: Bool = false) {
        let all = notes.filter { $0.kind == "lecture" }.sorted { ($0.date, $0.title) < ($1.date, $1.title) }
        let next = all.first { $0.date >= today }?.date
        self.next = next
        own = notes.filter { $0.kind != "lecture" }.sorted { ($0.updated_at ?? "9") > ($1.updated_at ?? "9") }
        lectures = all.filter { showAll || $0.written || $0.date == next }
        blank = all.filter { !$0.written && $0.date != next }.count
    }
}

// MARK: Markdown

enum NoteMarkdown {
    enum Tool: CaseIterable { case bold, italic, heading, bullet, number, task }

    private static let anyLine = try! NSRegularExpression(pattern: #"^(\s*)(?:#{1,6} |- \[[ xX]\] |[-*+] |\d+[.)] )"#)
    private static func has(_ line: String, _ tool: Tool) -> Bool {
        let p: String
        switch tool {
        case .heading: p = #"^#{1,6} "#
        case .number: p = #"^\s*\d+[.)] "#
        case .task: p = #"^\s*- \[[ xX]\] "#
        default: p = #"^\s*[-*+] (?!\[[ xX]\] )"#
        }
        return line.range(of: p, options: .regularExpression) != nil
    }

    /// What a formatting button does to the text and selection (format in lib/notes.js).
    static func format(_ text: String, _ sel: NSRange, _ tool: Tool) -> (text: String, selection: NSRange) {
        let s = text as NSString
        let start = sel.location, end = NSMaxRange(sel)
        func slice(_ a: Int, _ b: Int) -> String {
            let a = max(0, a), b = min(s.length, b)
            return a < b ? s.substring(with: NSRange(location: a, length: b - a)) : ""
        }
        if tool == .bold || tool == .italic {
            let mark = tool == .bold ? "**" : "*", n = mark.utf16.count
            let inBold = slice(start - 2, start) == "**" && slice(start - 3, start) != "***"
            if start >= n, slice(start - n, start) == mark, slice(end, end + n) == mark, tool == .bold || !inBold {
                return (slice(0, start - n) + slice(start, end) + slice(end + n, s.length), NSRange(location: start - n, length: end - start))
            }
            return (slice(0, start) + mark + slice(start, end) + mark + slice(end, s.length), NSRange(location: start + n, length: end - start))
        }
        let before = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: start))
        let from = before.location == NSNotFound ? 0 : before.location + 1
        let after = s.range(of: "\n", range: NSRange(location: end, length: s.length - end))
        let to = after.location == NSNotFound ? s.length : after.location
        let lines = slice(from, to).components(separatedBy: "\n")
        let used = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let off = !used.isEmpty && used.allSatisfy { has($0, tool) }
        var n = 0
        let next = lines.map { l -> String in
            if l.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 { return l }
            let bare = anyLine.stringByReplacingMatches(in: l, range: NSRange(location: 0, length: (l as NSString).length), withTemplate: "$1")
            if off { return bare }
            n += 1
            let indent = tool == .heading ? "" : String(bare.prefix { $0 == " " || $0 == "\t" })
            let mark = tool == .heading ? "## " : tool == .number ? "\(n). " : tool == .task ? "- [ ] " : "- "
            return indent + mark + bare.drop { $0 == " " || $0 == "\t" }
        }.joined(separator: "\n")
        let length = (next as NSString).length
        let out = slice(0, from) + next + slice(to, s.length)
        if sel.length == 0 { return (out, NSRange(location: max(from, start + length - (to - from)), length: 0)) }
        return (out, NSRange(location: from, length: length))
    }

    private static let listLine = try! NSRegularExpression(pattern: #"^(\s*)(- \[[ xX]\] |[-*+] |(\d+)([.)]) )(.*)$"#)

    /// Return at the end of a list line starts the next item; on an empty item it ends the list. Nil = a plain Return.
    static func continueList(_ text: String, at: Int) -> (text: String, at: Int)? {
        let s = text as NSString
        let before = s.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: at))
        let from = before.location == NSNotFound ? 0 : before.location + 1
        let line = s.substring(with: NSRange(location: from, length: at - from)) as NSString
        guard let m = listLine.firstMatch(in: line as String, range: NSRange(location: 0, length: line.length)) else { return nil }
        if line.substring(with: m.range(at: 5)).trimmingCharacters(in: .whitespaces).isEmpty {
            return (s.substring(to: from) + s.substring(from: at), from)
        }
        let old = line.substring(with: m.range(at: 2))
        var mark = old.hasPrefix("- [") ? "- [ ] " : old
        if m.range(at: 3).location != NSNotFound, let n = Int(line.substring(with: m.range(at: 3))) {
            mark = "\(n + 1)\(line.substring(with: m.range(at: 4))) "
        }
        let add = "\n" + line.substring(with: m.range(at: 1)) + mark
        return (s.substring(to: at) + add + s.substring(from: at), at + (add as NSString).length)
    }

    /// Where the cursor belongs after the text around it changed somewhere else.
    static func moveCursor(_ before: String, _ after: String, _ at: Int) -> Int {
        let a = before as NSString, b = after as NSString
        var same = 0
        while same < at, same < b.length, a.character(at: same) == b.character(at: same) { same += 1 }
        return same == at ? at : max(same, b.length - (a.length - at))
    }

    /// Obsidian's own markup, turned into what MarkdownText can show (forReading in lib/notes.js).
    static func forReading(_ md: String) -> String {
        var t = md.replacingOccurrences(of: "\r\n", with: "\n")
        func sub(_ pattern: String, _ with: String) {
            t = t.replacingOccurrences(of: pattern, with: with, options: .regularExpression)
        }
        sub(#"\A\uFEFF?---[ \t]*\n[\s\S]*?\n---[ \t]*(\n|\z)"#, "")
        sub(#"%%[\s\S]*?%%"#, "")
        sub(#"!\[\[([^\]|]+)(?:\|[^\]]*)?\]\]"#, "*$1 (in Obsidian)*")
        sub(#"\[\[(?:[^\]|]*\|)?([^\]]+)\]\]"#, "**$1**")
        sub(#"(?m)^(\s*)[-*+] \[ \] "#, "$1- ☐ ")
        sub(#"(?m)^(\s*)[-*+] \[[xX]\] "#, "$1- ☑ ")
        sub(#"(?m)^#{4,6} "#, "### ")
        sub(#"(?m)^> ?\[!\w+\][-+]? ?(.+)$"#, "**$1**")
        sub(#"(?m)^> ?\[!(\w+)\][-+]? ?$"#, "**$1**")
        sub(#"(?m)^> ?"#, "")
        sub(#"==([^=\n]+)=="#, "**$1**")
        return t
    }
}
