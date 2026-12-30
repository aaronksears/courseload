import SwiftUI

/// What one sync brought in.
struct SyncResult: Decodable {
    var ok: Bool
    var error: String?
    var added: Int?
    var updated: Int?
    var skipped: Int?
    var classes_created: [String]?
    var summary: String {
        guard ok else { return error ?? "That link didn't work." }
        var s = "Synced: \(added ?? 0) new, \(updated ?? 0) updated."
        if let c = classes_created, !c.isEmpty { s += " New classes: \(c.joined(separator: ", "))." }
        if let k = skipped, k > 0 { s += " \(k) skipped." }
        return s
    }
}

struct SyncSource: Decodable, Identifiable {
    struct Course: Decodable, Identifiable {
        var course: String
        var class_id: String?
        var skip: Bool
        var count: Int
        var in_feed: Int
        var id: String { course }
    }
    struct LastRun: Decodable {
        var added: Int?
        var updated: Int?
        var skipped: Int?
        var new_courses: [String]?
    }
    var id: String
    var kind: String
    var label: String
    var class_id: String?
    var last_synced_at: String?
    var last_status: String?
    var include_new: Bool
    var last_run: LastRun?
    var courses: [Course]
    var name: String { label.isEmpty ? FeedKind(rawValue: kind)?.name ?? kind : label }
}

enum FeedKind: String, CaseIterable, Identifiable {
    case canvas = "canvas_feed", learningSuite = "learning_suite_feed", canvasAPI = "canvas_api"
    var id: String { rawValue }
    var name: String { switch self { case .canvas: "Canvas calendar feed"; case .learningSuite: "Learning Suite course feed"; case .canvasAPI: "Canvas access token" } }
    var symbol: String { self == .canvasAPI ? "key" : "link" }
    var help: String {
        switch self {
        case .canvas: "In Canvas, open Calendar and click Calendar Feed at the bottom right, then copy the link. One feed covers all your Canvas courses."
        case .learningSuite: "In Learning Suite, open a course, go to Schedule, click Get iCalendar Feed and copy the link. Add one for each course. Learning Suite refreshes it once a day."
        case .canvasAPI: "Optional. It adds points and marks work you've submitted as done. In Canvas, go to Account, Settings, New Access Token. Your school may not allow student tokens."
        }
    }
    var hint: String { switch self { case .canvas: "https://byu.instructure.com/feeds/calendars/user_...ics"; case .learningSuite: "https://learningsuite.byu.edu/..."; case .canvasAPI: "https://byu.instructure.com" } }

    /// Connects one and syncs it for the first time. The link is a secret: it's sent to your server and nowhere else.
    @MainActor static func connect(_ kind: FeedKind, url: String, token: String = "", label: String, classId: String?) async throws -> SyncResult {
        guard let api = APIClient.shared else { throw APIError.offline }
        let body: [String: Any] = ["kind": kind.rawValue, "url": url.trimmingCharacters(in: .whitespaces), "token": token, "label": label.trimmingCharacters(in: .whitespaces), "class_id": classId ?? NSNull()]
        let r = try await api.ok("POST", "/sync/sources", json: body)
        return try JSONDecoder().decode(SyncResult.self, from: JSONSerialization.data(withJSONObject: r.dict["result"] ?? [:]))
    }
}

/// Canvas and Learning Suite: what's connected, which courses come in, and where they go.
struct FeedsPanel: View {
    @ObservedObject private var store = Store.shared
    @State private var sources: [SyncSource]?
    @State private var opened: String?
    @State private var busy: String?
    @State private var note: (ok: Bool, text: String)?
    @State private var adding = false
    @State private var removing: SyncSource?
    @State private var skipping: (source: SyncSource, course: SyncSource.Course)?

    var body: some View {
        Panel(title: "Canvas and Learning Suite") {
            Say("New and changed assignments come in on their own every few hours. Your progress and planned days are never overwritten.")
            if let sources { ForEach(sources) { row($0) } } else { ProgressView().controlSize(.small) }
            HStack(spacing: 10) { Button("Connect a Feed...") { adding = true }; Spacer() }.padding(.top, 5)
            if let note { Say(note.text, bad: !note.ok) }
        }
        .task { await load() }
        .sheet(isPresented: $adding) { ConnectFeed { r in note = (r.ok, r.summary); Task { await load(); await store.load() } } }
        .confirmationDialog("Stop syncing from \(removing?.name ?? "this")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { s in
            Button("Stop Syncing", role: .destructive) { Task { await Settle.run { try await $0.ok("DELETE", "/sync/sources/\(s.id)") }; await load() } }
        } message: { _ in Text("Assignments it already added stay.") }
        .confirmationDialog("Stop syncing \(skipping?.course.course ?? "")?", isPresented: Binding(get: { skipping != nil }, set: { if !$0 { skipping = nil } }), presenting: skipping) { p in
            Button("Remove Its \(Settle.many(p.course.count, "Assignment"))", role: .destructive) { Task { await set(p.source, p.course, ["skip": true, "remove_existing": true]) } }
            Button("Keep Them") { Task { await set(p.source, p.course, ["skip": true, "remove_existing": false]) } }
        } message: { _ in Text("Anything you've started, finished or attached files to is kept either way.") }
    }

    private func row(_ s: SyncSource) -> some View {
        let open = opened == s.id, bad = s.last_status?.hasPrefix("Error") == true
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name + (store.klass(s.class_id).map { $0.name == s.name ? "" : ", \($0.name)" } ?? "")).fontWeight(.semibold).foregroundStyle(Ink.ink)
                    Text(status(s)).font(.callout).foregroundStyle(bad ? Ink.late : Ink.quiet)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(open ? "Done" : "Courses...") { withAnimation(.snappy(duration: 0.25)) { opened = open ? nil : s.id } }
                Button(busy == s.id ? "Syncing..." : "Sync Now") { Task { await sync(s) } }.disabled(busy != nil)
                Button("Stop", role: .destructive) { removing = s }
            }
            if open {
                if let l = last(s) { Text(l).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                ForEach(s.courses) { c in
                    HStack(spacing: 12) {
                        Toggle(c.course, isOn: Binding(get: { !c.skip }, set: { on in if !on, c.count > 0 { skipping = (s, c) } else { Task { await set(s, c, ["skip": !on]) } } })).labelsHidden().toggleStyle(.switch).tint(Ink.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.course).fontWeight(.medium).foregroundStyle(c.skip ? Ink.quiet : Ink.ink).lineLimit(2)
                            Text(c.skip ? "Skipped" + (c.in_feed > 0 ? ", \(c.in_feed) in the feed" : "") : "\(Settle.many(c.count, "assignment")) brought in").font(.callout).foregroundStyle(Ink.quiet)
                        }
                        Spacer(minLength: 8)
                        if !c.skip { FormMenu(name: "Class for \(c.course)", items: store.classes.map { ($0.id, $0.name + ($0.archived == true ? " (archived)" : ""), "book.closed") }, choice: c.class_id ?? "", wide: true) { id in Task { await set(s, c, ["class_id": id]) } }.frame(width: 220) }
                    }.disabled(busy == "\(s.id)|\(c.course)")
                }
                if s.kind != FeedKind.learningSuite.rawValue {
                    HStack { Text("Include courses that show up later").foregroundStyle(Ink.ink); Spacer(minLength: 8); Toggle("Include courses that show up later", isOn: Binding(get: { s.include_new }, set: { v in Task { await Settle.run { replace(try await $0.ok("PATCH", "/sync/sources/\(s.id)", json: ["include_new": v]).decode(SyncSource.self)) } } })).labelsHidden().toggleStyle(.switch).tint(Ink.accent) }
                }
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 11))
    }
    private func status(_ s: SyncSource) -> String {
        guard let d = Settle.date(s.last_synced_at) else { return "Not synced yet" }
        let said = (s.last_status ?? "").replacingOccurrences(of: "^(OK|Error): ", with: "", options: .regularExpression)
        return "Synced \(Settle.ago(d))" + (said.isEmpty ? "" : ". \(said)")
    }
    /// What the line above it doesn't already say.
    private func last(_ s: SyncSource) -> String? {
        guard let r = s.last_run else { return "Sync it to see which courses this link brings in." }
        let said = [(r.skipped ?? 0) > 0 ? "Skipped \(r.skipped!)." : "", (r.new_courses ?? []).isEmpty ? "" : "First seen: \(r.new_courses!.joined(separator: ", "))."].filter { !$0.isEmpty }.joined(separator: " ")
        return said.isEmpty ? nil : said
    }
    private func load() async { sources = (try? await APIClient.shared?.get("/sync/sources", as: [SyncSource].self)) ?? sources ?? [] }
    private func replace(_ s: SyncSource) { if let i = sources?.firstIndex(where: { $0.id == s.id }) { sources?[i] = s } }
    private func part<T: Decodable>(_ r: APIClient.Response, _ k: String, _ t: T.Type) -> T? {
        guard let v = r.dict[k] as? [String: Any], let d = try? JSONSerialization.data(withJSONObject: v) else { return nil }
        return try? JSONDecoder().decode(t, from: d)
    }
    private func sync(_ s: SyncSource) async {
        busy = s.id; note = nil; defer { busy = nil }
        await Settle.run { api in
            let r = try await api.ok("POST", "/sync/sources/\(s.id)/run")
            if let n = part(r, "source", SyncSource.self) { replace(n) }
            if let x = part(r, "result", SyncResult.self) { note = (x.ok, x.summary) }
            await store.load()
        }
    }
    private func set(_ s: SyncSource, _ c: SyncSource.Course, _ change: [String: Any]) async {
        busy = "\(s.id)|\(c.course)"; note = nil; defer { busy = nil }
        await Settle.run { api in
            let r = try await api.ok("PATCH", "/sync/sources/\(s.id)/course", json: change.merging(["course": c.course]) { a, _ in a })
            if let n = part(r, "source", SyncSource.self) { replace(n) }
            if let x = part(r, "result", SyncResult.self) { note = (x.ok, x.summary) }
            else if let n = r.dict["moved"] as? Int, n > 0 { note = (true, "Moved \(Settle.many(n, "assignment")).") }
            else if let gone = r.dict["removed"] as? Int, let kept = r.dict["kept"] as? Int, gone + kept > 0 { note = (true, "Removed \(gone), kept \(kept) you'd already worked on.") }
            await store.load()
        }
    }
}

private struct ConnectFeed: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    var done: (SyncResult) -> Void
    @State private var kind = FeedKind.canvas
    @State private var url = ""
    @State private var token = ""
    @State private var classId = ""
    @State private var label = ""
    @State private var busy = false
    @State private var problem: String?
    var body: some View {
        SetSheet(title: "Connect a feed") {
            VStack(spacing: 9) {
                FormLine(name: "Type") { FormMenu(name: "Type", items: FeedKind.allCases.map { ($0.rawValue, $0.name, $0.symbol) }, choice: kind.rawValue, wide: true) { kind = FeedKind(rawValue: $0) ?? .canvas; problem = nil } }
                FormLine(name: kind == .canvasAPI ? "Canvas" : "Link") { FormField(hint: kind.hint, text: $url, starts: true) }
                if kind == .canvasAPI { FormLine(name: "Token") { SecretField(hint: "Paste the access token", text: $token) } }
                if kind == .learningSuite { FormLine(name: "Class") { FormMenu(name: "Class", items: FormMenu.classes(store.visibleClasses, none: "Make a new class"), choice: classId, wide: true) { classId = $0 } } }
                FormLine(name: "Name") { FormField(hint: kind == .learningSuite ? "REL A 275" : "Optional", text: $label) }
            }
            Say(kind.help)
            if let problem { Say(problem, bad: true) }
        } buttons: {
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button { connect() } label: { MainLabel(busy ? "Connecting..." : "Connect") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(busy || url.trimmingCharacters(in: .whitespaces).isEmpty || (kind == .canvasAPI && token.isEmpty))
        }
        .interactiveDismissDisabled(busy)
    }
    private func connect() {
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do { done(try await FeedKind.connect(kind, url: url, token: kind == .canvasAPI ? token : "", label: label, classId: kind == .learningSuite && !classId.isEmpty ? classId : nil)); dismiss() } catch { problem = error.localizedDescription }
        }
    }
}
