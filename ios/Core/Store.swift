import Foundation
import Network
import SwiftUI
#if os(iOS)
import WidgetKit
#endif

/// Everything the native screens show, loaded from the server, kept on the phone
/// for offline use, and changed optimistically: a change shows at once, goes to the
/// server, and is undone with a message if the server refuses it.
/// (The web app's DataContext, frontend/src/context/DataContext.jsx.)
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published private(set) var classes: [ClassInfo] = []
    @Published private(set) var assignments: [Assignment] = []
    @Published private(set) var templates: [AssignmentTemplate] = []
    @Published private(set) var terms: [TermInfo] = []
    /// Things to do outside school (Todos.swift).
    @Published private(set) var todos: [Todo] = []
    /// Work blocks for the days loaded so far (Day planner), by id.
    @Published private(set) var blocks: [String: WorkBlock] = [:]

    @Published private(set) var loading = false
    @Published private(set) var loadedAt: Date?
    /// The last load failed because the server couldn't be reached; showing the saved copy.
    @Published private(set) var offline = false
    /// A short message for the toast at the bottom of the screen.
    @Published var notice: Notice?

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var isError = false
        /// A button on the toast, like "Undo".
        var action: (label: String, run: () -> Void)?
        static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
    }

    /// Which semester the screens show: "current" (not archived), "all", "archived" or "term:<name>".
    @Published var semesterFilter: String = AppGroup.defaults.string(forKey: "semesterFilter") ?? "current" {
        didSet { AppGroup.defaults.set(semesterFilter, forKey: "semesterFilter") }
    }

    private var api: APIClient? { APIClient.shared }

    init() {
        restoreCache()
        watchNetwork()
    }

    // MARK: reachability

    private let pathMonitor = NWPathMonitor()
    private var hadPath = true

    /// No Wi-Fi or cellular at all shows the offline banner at once, and coming
    /// back online reloads.
    private func watchNetwork() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                defer { self.hadPath = up }
                if !up { self.offline = true }
                else if !self.hadPath { await self.load() }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "courseload.path"))
    }

    /// A quick look at whether the server answers (3 seconds at most), so an
    /// unreachable server shows the offline banner right away instead of after
    /// the slower full load gives up. Any answer at all counts as reachable.
    func probe() async {
        guard let api, SharedStore.signedIn else { return }
        var req = api.makeRequest("GET", "/terms")
        req.timeoutInterval = 3
        do {
            _ = try await Self.probeSession.data(for: req)
        } catch {
            offline = true
        }
    }

    /// Its own connections, so the probe doesn't wait behind the app's other
    /// requests to a server that isn't answering.
    private static let probeSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 3
        c.timeoutIntervalForResource = 4
        c.waitsForConnectivity = false
        c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c)
    }()

    // MARK: what the screens read

    var classById: [String: ClassInfo] { Dictionary(classes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    func klass(_ id: String?) -> ClassInfo? { id.flatMap { id in classes.first { $0.id == id } } }
    func assignment(_ id: String?) -> Assignment? { id.flatMap { id in assignments.first { $0.id == id } } }

    /// Term names used on classes, newest semester first (the semester picker's list).
    var termNames: [String] {
        Array(Set(classes.compactMap { $0.term }.filter { !$0.isEmpty })).sorted { termSortKey($0) > termSortKey($1) }
    }

    var visibleClasses: [ClassInfo] {
        let f = semesterFilter
        if f == "all" { return classes }
        if f == "archived" { return classes.filter { $0.archived == true } }
        if f.hasPrefix("term:") { let t = String(f.dropFirst(5)); return classes.filter { $0.term == t } }
        return classes.filter { $0.archived != true }
    }

    var visibleAssignments: [Assignment] {
        let ids = Set(visibleClasses.map(\.id))
        return assignments.filter { ids.contains($0.class_id) }
    }

    func blocks(on day: String) -> [WorkBlock] {
        blocks.values.filter { $0.date == day }.sorted { $0.start < $1.start }
    }

    /// One assignment as a list row (TouchRow's data).
    func row(_ a: Assignment, dateField: KeyPath<Assignment, String> = \.due_date, showDate: Bool = true) -> AssignmentRowData {
        let c = klass(a.class_id)
        let subs = a.subtasks ?? []
        return AssignmentRowData(
            id: a.id, title: a.title, kind: a.kind, status: a.workStatus,
            className: c?.name, classColor: c?.color,
            dateText: showDate ? Day.pretty(a[keyPath: dateField]) : nil,
            timeText: Day.time(a.due_time),
            countdown: Store.countdown(a),
            subtasksDone: subs.filter(\.done).count, subtasksTotal: subs.count,
            files: a.file_count ?? 0, progress: a.effectiveProgress)
    }

    /// "Exam in 4 days" for tests that aren't done (lib/studyplan.js countdown).
    static func countdown(_ a: Assignment, today: String = Day.today) -> AssignmentRowData.Countdown? {
        guard a.kind == .exam || a.kind == .quiz, !a.isDone else { return nil }
        let take = (a.scheduled_date.map { $0 <= a.due_date ? $0 : a.due_date }) ?? a.due_date
        let days = Day.between(today, take)
        guard days >= 0 else { return nil }
        let flexible = take != a.due_date
        let word = flexible ? "Taking" : a.kind == .quiz ? "Quiz" : "Exam"
        let when = days == 0 ? "today" : days == 1 ? "tomorrow"
            : flexible ? "\(Day.format(take, "EEE")) (in \(days) days)" : "in \(days) days"
        return .init(short: days == 0 ? "Today" : days == 1 ? "Tomorrow" : "\(days)d",
                     tone: days <= 1 ? .urgent : days <= 3 ? .soon : .calm,
                     label: "\(word) \(when)")
    }

    // MARK: loading

    func load() async {
        guard let api, SharedStore.signedIn else { return }
        Task { await probe() }
        loading = true
        defer { loading = false }
        do {
            async let c = api.get("/classes", as: [ClassInfo].self)
            async let a = api.get("/assignments", as: [Assignment].self)
            async let t = api.get("/terms", as: [TermInfo].self)
            async let tp = (try? await api.get("/templates", as: [AssignmentTemplate].self)) ?? []
            async let td = try? await api.get("/todos", as: [Todo].self) // a server from before to-dos has none
            let (classes, assignments, terms, templates, todos) = try await (c, a, t, tp, td)
            if let todos { self.todos = todos }
            self.classes = classes
            self.assignments = assignments
            self.terms = terms
            self.templates = templates
            // A term that's gone (renamed or merged elsewhere) falls back to current classes.
            if semesterFilter.hasPrefix("term:"), !termNames.contains(String(semesterFilter.dropFirst(5))) {
                semesterFilter = "current"
            }
            loadedAt = Date()
            offline = false
            saveCache()
            shareWithRecorder()
            Task { await MacOwner.refresh() }
            #if os(iOS)
            if DigestScheduler.on { Task { await DigestScheduler.refresh() } }
            #endif
        } catch APIError.offline {
            offline = true
        } catch {
            offline = false
            say(error.localizedDescription, error: true)
        }
    }

    /// The recorder, widgets and Action button read classes and terms from AppModel.
    private func shareWithRecorder() {
        #if os(iOS)
        AppModel.shared.classes = classes
        AppModel.shared.terms = terms
        #endif
        SharedStore.classes = classes
        SharedStore.terms = terms
    }

    func reloadTerms() async {
        if let t = try? await api?.get("/terms", as: [TermInfo].self) {
            terms = t
            saveCache()
            shareWithRecorder()
        }
    }

    func loadBlocks(from start: String, to end: String) async {
        guard let api else { return }
        guard let list = try? await api.get("/blocks", query: ["start": start, "end": end], as: [WorkBlock].self) else { return }
        var next = blocks.filter { $0.value.date < start || $0.value.date > end }
        for b in list { next[b.id] = b }
        blocks = next
    }

    func signedOut() {
        MacOwner.name = ""
        NoteStore.shared.signedOut()
        HandStore.shared.signedOut()
        classes = []; assignments = []; templates = []; terms = []; blocks = [:]; todos = []
        loadedAt = nil
        try? FileManager.default.removeItem(at: cacheURL)
    }

    // MARK: assignments

    /// Change some fields of an assignment. It changes on screen first; if the server
    /// says no, it goes back and a message explains.
    @discardableResult
    func update(_ id: String, _ patch: Patch) async -> Bool {
        guard let i = assignments.firstIndex(where: { $0.id == id }) else { return false }
        let before = assignments[i]
        assignments[i] = WeekPlan.applied(patch, to: before)
        // Celebrated right away, like the change itself. Waiting for the server made it start late.
        let done = !before.isDone && assignments[i].isDone
        if done { finished = assignments[i] } else if before.isDone, !assignments[i].isDone, finished?.id == id { finished = nil }
        // Changes to one assignment go to the server one at a time, in the order they were made.
        var line = lines[id] ?? Line(saved: before)
        let earlier = line.last
        let turn = Task { () -> Result<Assignment, Error> in
            _ = await earlier?.value
            do { return .success(try await send("PUT", "/assignments/\(id)", JSONPatch.body(patch), as: Assignment.self)) } catch { return .failure(error) }
        }
        line.last = turn; line.waiting += 1; lines[id] = line
        let answer = await turn.value
        if case .success(let a) = answer { lines[id]?.saved = a }
        lines[id]?.waiting -= 1
        // Only the last answer is shown, so an earlier one can't undo a newer tap.
        if let l = lines[id], l.waiting == 0 { lines[id] = nil; replace(l.saved) }
        switch answer {
        case .success(let saved):
            // Finishing a study session moves its exam's progress.
            if let parent = saved.study_for_id, patch["status"] != nil,
               let p = try? await api?.get("/assignments/\(parent)", as: Assignment.self), lines[parent] == nil {
                replace(p)
            }
            saveCache()
            return true
        case .failure(let error):
            if done, finished?.id == id { finished = nil }
            say(error.localizedDescription, error: true)
            return false
        }
    }
    /// Changes to one assignment that are still on their way, and how it was last saved.
    private struct Line { var saved: Assignment, last: Task<Result<Assignment, Error>, Never>? = nil, waiting = 0 }
    private var lines: [String: Line] = [:]

    /// The last assignment you finished, for a small celebration. Empty again if it couldn't be saved.
    @Published var finished: Assignment?

    func setStatus(_ id: String, _ status: WorkStatus) async {
        guard let a = assignment(id), let patch = WeekPlan.status(a, status) else { return }
        await update(id, patch)
    }

    func create(classId: String, _ body: [String: Any]) async -> Assignment? {
        do {
            let a = try await send("POST", "/assignments/class/\(classId)", body, as: Assignment.self)
            assignments.append(a)
            saveCache()
            return a
        } catch {
            say(error.localizedDescription, error: true)
            return nil
        }
    }

    /// A repeating assignment: one per date until `repeat.until`.
    func createSeries(classId: String, _ body: [String: Any]) async -> [Assignment] {
        do {
            let list = try await send("POST", "/assignments/class/\(classId)/series", body, as: [Assignment].self)
            assignments += list
            saveCache()
            return list
        } catch {
            say(error.localizedDescription, error: true)
            return []
        }
    }

    func applyTemplate(_ templateId: String, classId: String, _ body: [String: Any]) async -> Assignment? {
        var b = body
        b["class_id"] = classId
        do {
            let a = try await send("POST", "/templates/\(templateId)/apply", b, as: Assignment.self)
            assignments.append(a)
            saveCache()
            return a
        } catch {
            say(error.localizedDescription, error: true)
            return nil
        }
    }

    func delete(_ id: String, withSessions: Bool = false) async -> Bool {
        let before = assignments
        let parent = assignment(id)?.study_for_id
        assignments.removeAll { $0.id == id || (withSessions && $0.study_for_id == id) }
        do {
            try await api?.ok("DELETE", "/assignments/\(id)", query: withSessions ? ["with_sessions": "true"] : [:])
            if !withSessions {
                // The exam's sessions stay, as ordinary items.
                for i in assignments.indices where assignments[i].study_for_id == id { assignments[i].study_for_id = nil }
            }
            if let parent, let p = try? await api?.get("/assignments/\(parent)", as: Assignment.self) { replace(p) }
            saveCache()
            return true
        } catch {
            assignments = before
            say(error.localizedDescription, error: true)
            return false
        }
    }

    func updateSeries(_ seriesId: String, from day: String, _ body: [String: Any]) async {
        do {
            let list = try await send("PUT", "/assignments/series/\(seriesId)?from_date=\(day)", body, as: [Assignment].self)
            list.forEach(replace)
            saveCache()
        } catch { say(error.localizedDescription, error: true) }
    }

    func deleteSeries(_ seriesId: String, from day: String?) async {
        let before = assignments
        assignments.removeAll { $0.series_id == seriesId && (day == nil || $0.due_date >= day!) }
        do {
            try await api?.ok("DELETE", "/assignments/series/\(seriesId)", query: day.map { ["from_date": $0] } ?? [:])
            saveCache()
        } catch {
            assignments = before
            say(error.localizedDescription, error: true)
        }
    }

    // MARK: subtasks (each answer is the whole assignment again)

    func addSubtask(_ assignmentId: String, title: String) async {
        await subtaskCall("POST", "/assignments/\(assignmentId)/subtasks", ["title": title])
    }

    func updateSubtask(_ assignmentId: String, _ subtaskId: String, _ patch: Patch) async {
        if let i = assignments.firstIndex(where: { $0.id == assignmentId }),
           let j = assignments[i].subtasks?.firstIndex(where: { $0.id == subtaskId }) {
            let before = assignments[i]
            assignments[i].subtasks![j] = JSONPatch.apply(patch, to: assignments[i].subtasks![j])
            if !(await subtaskCall("PUT", "/subtasks/\(subtaskId)", JSONPatch.body(patch))) {
                if let k = assignments.firstIndex(where: { $0.id == assignmentId }) { assignments[k] = before }
            }
        }
    }

    func deleteSubtask(_ assignmentId: String, _ subtaskId: String) async {
        if let i = assignments.firstIndex(where: { $0.id == assignmentId }) {
            let before = assignments[i]
            assignments[i].subtasks?.removeAll { $0.id == subtaskId }
            if !(await subtaskCall("DELETE", "/subtasks/\(subtaskId)", nil)) {
                if let k = assignments.firstIndex(where: { $0.id == assignmentId }) { assignments[k] = before }
            }
        }
    }

    func reorderSubtasks(_ assignmentId: String, ids: [String]) async {
        if let i = assignments.firstIndex(where: { $0.id == assignmentId }) {
            let before = assignments[i]
            let byId = Dictionary(uniqueKeysWithValues: (assignments[i].subtasks ?? []).map { ($0.id, $0) })
            assignments[i].subtasks = ids.compactMap { byId[$0] }
            if !(await subtaskCall("PUT", "/assignments/\(assignmentId)/subtasks/order", ["ids": ids])) {
                if let k = assignments.firstIndex(where: { $0.id == assignmentId }) { assignments[k] = before }
            }
        }
    }

    @discardableResult
    private func subtaskCall(_ method: String, _ path: String, _ body: [String: Any]?) async -> Bool {
        do {
            replace(try await send(method, path, body, as: Assignment.self))
            saveCache()
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    func files(_ assignmentId: String) async -> [AssignmentFile] {
        let list = (try? await api?.get("/assignments/\(assignmentId)/files", as: [AssignmentFile].self)) ?? []
        setFileCount(assignmentId, list.count)
        return list
    }

    /// A file to attach: its name, type and bytes.
    struct Upload { var filename: String; var contentType: String; var data: Data }

    /// Files and plain fields as one form upload.
    nonisolated static func form(_ fields: [String: String] = [:], files: [Upload], named: String = "files") -> (body: Data, type: String) {
        let boundary = "CourseLoad-\(UUID().uuidString)"
        var body = Data()
        for (k, v) in fields.sorted(by: { $0.key < $1.key }) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n".utf8))
        }
        for u in files {
            let name = u.filename.replacingOccurrences(of: "\"", with: "'")
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(named)\"; filename=\"\(name)\"\r\nContent-Type: \(u.contentType)\r\n\r\n".utf8))
            body.append(u.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return (body, "multipart/form-data; boundary=\(boundary)")
    }

    /// Attaches files to an assignment (one multipart POST, like the web's).
    func uploadFiles(_ assignmentId: String, _ uploads: [Upload]) async -> Bool {
        guard let api, !uploads.isEmpty else { return false }
        let form = Store.form(files: uploads)
        do {
            let r = try await api.send("POST", "/assignments/\(assignmentId)/files", body: form.body, contentType: form.type)
            guard r.ok else { throw APIError.http(r.status, r.detail) }
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    /// Imports a CSV or XML file of assignments into one class (the class page's
    /// "Import file"), then reloads. Returns the server's summary, or its error.
    /// With no class, a CSV whose "class" column names each row's class (Settings > Import).
    func importFile(classId: String?, filename: String, data: Data) async -> Result<[String: Any], Error> {
        guard let api else { return .failure(APIError.offline) }
        let isCsv = ["csv", "tsv", "txt"].contains((filename as NSString).pathExtension.lowercased())
        let boundary = "CourseLoad-\(UUID().uuidString)"
        var body = Data()
        let name = filename.replacingOccurrences(of: "\"", with: "'")
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(isCsv ? "text/csv" : "text/xml")\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        do {
            let path = classId.map { "/import/class/\($0)/\(isCsv ? "csv" : "xml")" } ?? "/import/csv"
            let r = try await api.send("POST", path, body: body,
                                       contentType: "multipart/form-data; boundary=\(boundary)")
            guard r.ok else { throw APIError.http(r.status, r.detail) }
            await load()
            return .success(r.dict)
        } catch {
            return .failure(error)
        }
    }

    /// A class's recordings, for its lecture list.
    func recordings(classId: String) async -> [ClassRecording]? {
        try? await api?.get("/recordings", query: ["class_id": classId], as: [ClassRecording].self)
    }

    func deleteFile(_ file: AssignmentFile) async -> Bool {
        do {
            try await api?.ok("DELETE", "/files/\(file.id)")
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    /// Downloads a file into a temporary folder under its own name, for Quick Look.
    func download(_ file: AssignmentFile) async -> URL? {
        guard let api else { return nil }
        do {
            let r = try await api.send("GET", "/files/\(file.id)", query: ["download": "true"])
            guard r.ok else { throw APIError.http(r.status, r.detail) }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("files/\(file.id)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.filename.isEmpty ? "file" : file.filename)
            try r.data.write(to: url, options: .atomic)
            return url
        } catch {
            say(error.localizedDescription, error: true)
            return nil
        }
    }

    private func setFileCount(_ id: String, _ n: Int) {
        if let i = assignments.firstIndex(where: { $0.id == id }), assignments[i].file_count != n {
            assignments[i].file_count = n
        }
    }

    /// Whether an exam has study sessions planned for it.
    func hasStudyPlan(_ id: String) -> Bool { assignments.contains { $0.study_for_id == id } }

    // MARK: study plans

    func saveStudyPlan(_ examId: String, _ plan: [String: Any]) async -> Bool {
        do {
            merge(try await send("POST", "/assignments/\(examId)/study-plan", plan, as: AssignmentsChanged.self))
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    func merge(_ changed: AssignmentsChanged) {
        let gone = Set(changed.deleted ?? [])
        assignments.removeAll { gone.contains($0.id) }
        for a in changed.assignments ?? [] {
            if assignments.contains(where: { $0.id == a.id }) { replace(a) } else { assignments.append(a) }
        }
        saveCache()
    }

    private func replace(_ a: Assignment) {
        if let i = assignments.firstIndex(where: { $0.id == a.id }) { assignments[i] = a }
    }

    // MARK: classes

    func createClass(_ body: [String: Any]) async -> ClassInfo? {
        do {
            let c = try await send("POST", "/classes", body, as: ClassInfo.self)
            classes.append(c)
            saveCache(); shareWithRecorder()
            return c
        } catch {
            say(error.localizedDescription, error: true)
            return nil
        }
    }

    /// Classes are saved whole (the server's ClassIn), so this sends every field.
    @discardableResult
    func updateClass(_ c: ClassInfo) async -> Bool {
        guard let i = classes.firstIndex(where: { $0.id == c.id }) else { return false }
        let before = classes[i]
        classes[i] = c
        do {
            var body = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(c))) as? [String: Any] ?? [:]
            body.removeValue(forKey: "id")
            body = body.mapValues { $0 is NSNull ? "" : $0 }
            if c.archived == nil { body.removeValue(forKey: "archived") }
            let saved = try await send("PUT", "/classes/\(c.id)", body, as: ClassInfo.self)
            if let j = classes.firstIndex(where: { $0.id == c.id }) { classes[j] = saved }
            saveCache(); shareWithRecorder()
            return true
        } catch {
            if let j = classes.firstIndex(where: { $0.id == c.id }) { classes[j] = before }
            say(error.localizedDescription, error: true)
            return false
        }
    }

    func deleteClass(_ id: String) async -> Bool {
        do {
            try await api?.ok("DELETE", "/classes/\(id)")
            classes.removeAll { $0.id == id }
            assignments.removeAll { $0.class_id == id }
            saveCache(); shareWithRecorder()
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    func archiveSemester(_ term: String, archived: Bool = true) async {
        let before = classes
        for i in classes.indices where classes[i].term == term { classes[i].archived = archived }
        do {
            try await api?.ok("POST", "/classes/archive-term", json: ["term": term, "archived": archived])
            saveCache(); shareWithRecorder()
        } catch {
            classes = before
            say(error.localizedDescription, error: true)
        }
    }

    // MARK: terms

    enum TermError: Error { case exists(String), other(String) }

    /// Create, edit or rename a term (PUT /api/terms/{name}). A rename moves its
    /// classes too, and the semester picker follows it. Renaming onto a term you
    /// already have throws .exists unless `merge` is set in the body.
    func saveTerm(_ name: String, _ body: [String: Any]) async throws -> TermInfo {
        guard let api else { throw TermError.other(APIError.notSignedIn.localizedDescription) }
        // APIClient.url escapes the path itself (appendingPathComponent), so the name goes in as it is.
        let path = "/terms/" + name
        let r = try await api.send("PUT", path, json: body)
        if r.status == 409 { throw TermError.exists(body["name"] as? String ?? name) }
        guard r.ok else {
            let detail = r.dict["detail"]
            let text = (detail as? String) ?? ((detail as? [[String: Any]])?.first?["msg"] as? String)?
                .replacingOccurrences(of: "Value error, ", with: "") ?? "Couldn't save the term."
            throw TermError.other(text)
        }
        let saved = try r.decode(TermInfo.self)
        let moved = Set(body["class_ids"] as? [String] ?? [])
        for i in classes.indices where classes[i].term == name || moved.contains(classes[i].id) { classes[i].term = saved.name }
        if semesterFilter == "term:\(name)" { semesterFilter = "term:\(saved.name)" }
        await reloadTerms()
        return saved
    }

    func deleteTermDates(_ name: String) async {
        // APIClient.url escapes the path itself (appendingPathComponent), so the name goes in as it is.
        let path = "/terms/" + name
        do {
            try await api?.ok("DELETE", path)
            await reloadTerms()
        } catch { say(error.localizedDescription, error: true) }
    }

    // MARK: templates

    func saveTemplate(id: String?, _ body: [String: Any]) async -> AssignmentTemplate? {
        do {
            let t = try await send(id == nil ? "POST" : "PUT", id.map { "/templates/\($0)" } ?? "/templates", body, as: AssignmentTemplate.self)
            if let i = templates.firstIndex(where: { $0.id == t.id }) { templates[i] = t } else { templates.append(t) }
            saveCache()
            return t
        } catch {
            say(error.localizedDescription, error: true)
            return nil
        }
    }

    func deleteTemplate(_ id: String) async {
        do {
            try await api?.ok("DELETE", "/templates/\(id)")
            templates.removeAll { $0.id == id }
            saveCache()
        } catch { say(error.localizedDescription, error: true) }
    }

    // MARK: work blocks

    func createBlock(_ body: [String: Any]) async -> WorkBlock? {
        do {
            let b = try await send("POST", "/blocks", body, as: WorkBlock.self)
            blocks[b.id] = b
            return b
        } catch {
            say(error.localizedDescription, error: true)
            return nil
        }
    }

    func updateBlock(_ id: String, _ patch: Patch) async {
        guard let before = blocks[id] else { return }
        blocks[id] = JSONPatch.apply(patch, to: before)
        do {
            blocks[id] = try await send("PUT", "/blocks/\(id)", JSONPatch.body(patch), as: WorkBlock.self)
        } catch {
            blocks[id] = before
            say(error.localizedDescription, error: true)
        }
    }

    func deleteBlock(_ id: String) async {
        let before = blocks[id]
        blocks[id] = nil
        do {
            try await api?.ok("DELETE", "/blocks/\(id)")
        } catch {
            blocks[id] = before
            say(error.localizedDescription, error: true)
        }
    }

    // MARK: to-dos

    func createTodo(_ title: String, date: String?) async -> Bool {
        do {
            var body: [String: Any] = ["title": title]
            if let date { body["date"] = date }
            todos.append(try await send("POST", "/todos", body, as: Todo.self))
            saveCache()
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    @discardableResult
    func updateTodo(_ id: String, _ patch: Patch) async -> Bool {
        guard let i = todos.firstIndex(where: { $0.id == id }) else { return false }
        let before = todos[i]
        todos[i] = JSONPatch.apply(patch, to: before)
        do {
            let saved = try await send("PUT", "/todos/\(id)", JSONPatch.body(patch), as: Todo.self)
            if let j = todos.firstIndex(where: { $0.id == id }) { todos[j] = saved }
            saveCache()
            return true
        } catch {
            if let j = todos.firstIndex(where: { $0.id == id }) { todos[j] = before }
            say(error.localizedDescription, error: true)
            return false
        }
    }

    /// Puts one to-do in front of another (or last), on every device, and on a day if you give one.
    func moveTodo(_ id: String, before other: String?, day: String? = nil) async {
        var was = todos
        let new = Todo.moving(id, before: other, day: day, in: was)
        guard new != was, let old = was.first(where: { $0.id == id }), let now = new.first(where: { $0.id == id }) else { return }
        todos = new
        do {
            // The day first: it's saved even if the order can't be.
            if now.date != old.date {
                _ = try await send("PUT", "/todos/\(id)", ["date": now.date ?? NSNull()], as: Todo.self)
                if let i = was.firstIndex(where: { $0.id == id }) { was[i].date = now.date }
            }
            if new.map(\.id) != was.map(\.id) { _ = try await send("PUT", "/todos/order", ["ids": new.map(\.id)], as: [Todo].self) }
            saveCache()
        } catch {
            todos = was
            saveCache()
            // A server from before ordering takes "order" for a to-do it doesn't have.
            if case APIError.http(404, _) = error { say("Update the server to change the order of to-dos.", error: true) } else { say(error.localizedDescription, error: true) }
        }
    }

    /// Deletes a to-do and offers to put it back where it was.
    func removeTodo(_ t: Todo) async {
        guard let i = todos.firstIndex(where: { $0.id == t.id }) else { return }
        let next = i + 1 < todos.count ? todos[i + 1].id : nil
        guard await deleteTodo(t.id) else { return }
        say("Deleted \(t.title).", action: "Undo") { [weak self] in
            Task {
                guard let self, await self.createTodo(t.title, date: t.date), let new = self.todos.last else { return }
                if t.isDone { await self.updateTodo(new.id, ["status": t.status]) }
                guard let next, let i = self.todos.firstIndex(where: { $0.id == next }) else { return }
                var ids = self.todos.map(\.id).filter { $0 != new.id }; ids.insert(new.id, at: i)
                if let list = try? await self.send("PUT", "/todos/order", ["ids": ids], as: [Todo].self) { self.todos = list; self.saveCache() }
            }
        }
    }

    func deleteTodo(_ id: String) async -> Bool {
        do {
            try await api?.ok("DELETE", "/todos/\(id)")
            todos.removeAll { $0.id == id }
            saveCache()
            return true
        } catch {
            say(error.localizedDescription, error: true)
            return false
        }
    }

    // MARK: plumbing

    func say(_ text: String, error: Bool = false) {
        notice = Notice(text: text, isError: error)
    }

    /// A toast with a button (it stays up longer, to give time to tap it).
    func say(_ text: String, action label: String, _ run: @escaping () -> Void) {
        notice = Notice(text: text, action: (label, run))
    }

    private func send<T: Decodable>(_ method: String, _ path: String, _ body: [String: Any]?, as: T.Type) async throws -> T {
        guard let api else { throw APIError.notSignedIn }
        var p = path, q: [String: String] = [:]
        // A query written into the path ("?from_date=...") goes in as a query item.
        if let mark = path.firstIndex(of: "?") {
            p = String(path[..<mark])
            for pair in path[path.index(after: mark)...].split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1).map(String.init)
                if kv.count == 2 { q[kv[0]] = kv[1] }
            }
        }
        let r = try await api.send(method, p, query: q, json: body)
        guard r.ok else {
            let detail = r.dict["detail"]
            let text = (detail as? String) ?? ((detail as? [[String: Any]])?.first?["msg"] as? String) ?? ""
            throw APIError.http(r.status, text.replacingOccurrences(of: "Value error, ", with: ""))
        }
        return try r.decode(T.self)
    }

    // MARK: offline copy

    private struct Cache: Codable {
        var classes: [ClassInfo]
        var assignments: [Assignment]
        var templates: [AssignmentTemplate]
        var terms: [TermInfo]
        var loadedAt: Date?
        var todos: [Todo]?
    }

    private var cacheURL: URL { AppGroup.folder.appendingPathComponent("native-cache.json") }

    private func saveCache() {
        let c = Cache(classes: classes, assignments: assignments, templates: templates, terms: terms, loadedAt: loadedAt, todos: todos)
        let url = cacheURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(c) { try? data.write(to: url, options: .atomic) }
        }
        #if os(iOS)
        // Something changed, so the widgets that list it fetch again.
        for kind in ["app.courseload.ios.today", "app.courseload.ios.due"] { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
        #endif
    }

    private func restoreCache() {
        guard SharedStore.signedIn, let data = try? Data(contentsOf: cacheURL),
              let c = try? JSONDecoder().decode(Cache.self, from: data) else {
            classes = SharedStore.classes
            terms = SharedStore.terms
            return
        }
        classes = c.classes; assignments = c.assignments; templates = c.templates; terms = c.terms; loadedAt = c.loadedAt; todos = c.todos ?? []
    }
}
