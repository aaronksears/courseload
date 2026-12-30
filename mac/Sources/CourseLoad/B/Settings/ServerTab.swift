import SwiftUI

struct ServerTab: View {
    @ObservedObject private var updater = AppModel.shared.updater
    @ObservedObject private var app = AppModel.shared
    @State private var h: Health?
    @State private var up: Status?
    @State private var found: Found?
    @State private var following: String?
    /// The version an update just finished on, so leftovers of that update don't look like a new one.
    @State private var settled: String?
    @State private var saying = ""
    @State private var busy = false
    @State private var asking = false

    struct Health: Decodable {
        struct Disk: Decodable { struct Part: Decodable { var id: String, label: String, bytes: Int64 }; var total: Int64, used: Int64, free: Int64, percent: Double, low: Bool, parts: [Part] }
        struct Backup: Decodable { var name: String, kind: String, size: Int64, at: String }
        struct Backups: Decodable { var last: Backup?; var ok: Bool, recent: [Backup], nightly_hour: Int, keep_nightly: Int }
        struct Tunnel: Decodable { var state: String, connections: Int? }
        struct App: Decodable { var version: String?; var uptime_sec: Double }
        var disk: Disk, backups: Backups, tunnel: Tunnel, app: App
    }
    struct Status: Decodable { struct State: Decodable { var state: String?; var message: String?; var backup: String? }
        var can_update: Bool, version: String?; var updater_installed: Bool?; var pending: Bool?; var stalled: Bool?; var status: State? }
    struct Found: Decodable { var up_to_date: Bool, behind_by: Int?; var changes: [String]?; var latest_message: String? }

    var body: some View {
        Panel(title: "This app") {
            SetRow(title: updater.available ? "An update is ready" : updater.latest == nil ? "Version \(updater.current)" : "Up to date", hint: updater.available ? "You have \(updater.current). Your CourseLoad folder has \(updater.latest ?? ""). \(updater.blockedBy().map { $0 + "." } ?? "")" : updater.latest == nil ? "" : "Version \(updater.current)") {
                Button("Check Again") { Task { _ = await updater.check() } }.disabled(updater.building)
                if updater.available { Button { Task { try? await updater.update() } } label: { MainLabel(updater.building ? "Building..." : "Update and Restart") }.modifier(MainButton()).disabled(updater.building || updater.blockedBy() != nil) }
            }
            if let e = updater.error { Say(e.replacingOccurrences(of: "Set it in Settings > Updates.", with: "Choose it below."), bad: true) }
            if updater.building || updater.error != nil, !updater.log.isEmpty { LogBox(text: updater.log.suffix(40).joined(separator: "\n")) }
            SetRow(title: "CourseLoad folder", hint: app.repoPath.isEmpty ? "Not set" : app.repoPath) { Button("Choose...") { choose() } }
            SetRow(title: "Server address", hint: app.serverURL?.absoluteString ?? "Not set") { Button("Change...") { NSApp.sendAction(#selector(AppDelegate.changeServer(_:)), to: nil, from: nil) } }
        }
        .task { _ = await updater.check(); await load() }
        if let up, up.can_update { serverUpdates(up) }
        if let h { disk(h.disk); backups(h.backups); online(h) }
    }

    private func serverUpdates(_ s: Status) -> some View {
        let going = following != nil
        return Panel(title: "Server updates") {
            SetRow(title: going ? "Updating the server" : found.map { $0.up_to_date ? "Up to date" : ($0.behind_by ?? 0) > 0 ? "\(Settle.many($0.behind_by!, "update")) available" : "A newer version is available" } ?? "Version \(String((s.version ?? "unknown").prefix(7)))", hint: going ? saying : "Backs up your data, downloads the latest version from GitHub and restarts. It takes a few minutes.") {
                if going { ProgressView().controlSize(.small) } else {
                    Button("Check") { busy = true; Task { await Settle.run { found = try await $0.get("/update/check", as: Found.self) }; busy = false } }.disabled(busy)
                    Button { asking = true } label: { MainLabel("Update Now") }.modifier(MainButton()).disabled(busy || s.updater_installed != true || found?.up_to_date == true)
                }
            }
            if let f = found, !f.up_to_date, !going { ForEach(Array(((f.changes ?? []).isEmpty ? [f.latest_message].compactMap { $0 } : f.changes!).enumerated()), id: \.offset) { _, c in Say(c) } }
            if s.updater_installed == false { Say("One-time setup needed. On the server, in the app's folder, run: sudo bash scripts/install-updater.sh", bad: true) }
            if !going, s.status?.state == "failed" { Say("The last update failed: \(s.status?.message ?? "no reason given")", bad: true) }
        }
        .confirmationDialog("Update the server now?", isPresented: $asking) { Button("Update Now") { start(s) } } message: { Text("CourseLoad is offline for a minute while it restarts. Your data is backed up first.") }
        .task(id: following) { if let v = following { await follow(v) } }
    }
    private func start(_ s: Status) { Task { if await Settle.run({ try await $0.ok("POST", "/update/start") }) { saying = "Waiting for the server to start..."; following = s.version ?? "" } } }
    private func follow(_ was: String) async {
        struct Alive: Decodable { var version: String? }
        var watch = UpdateWatch(was: was)
        while !Task.isCancelled, following != nil {
            try? await Task.sleep(for: .seconds(3)); guard !Task.isCancelled, let api = APIClient.shared else { return }
            let a = try? await api.get("/health", as: Alive.self), n = a == nil ? nil : try? await api.get("/update/status", as: Status.self)
            guard !Task.isCancelled else { return }
            if let n { up = n }
            switch watch.see(alive: a != nil, version: a?.version, status: n != nil, state: n?.status?.state, message: n?.status?.message, pending: n?.pending == true, stalled: n?.stalled == true) {
            case .wait(let t): saying = t
            case .done(let t): finish(t, a?.version, error: false); return
            case .failed(let t): finish(t, a?.version, error: true); return
            }
        }
    }
    /// Ending `following` cancels the task that called this, so the reload needs one of its own. Without that it was
    /// cancelled too, the old "running" status stayed, and the page followed the finished update again and again.
    private func finish(_ text: String, _ version: String?, error: Bool) {
        settled = version; following = nil; found = nil
        Store.shared.say(text, error: error)
        Task { await load(); if !error { await Store.shared.load() } }
    }

    private static let colors: [String: Color] = ["recordings": Ink.tint("#5B7FD6"), "uploads": Ink.tint("#D98A5B"), "database": Ink.tint("#4FA38A"), "backups": Ink.tint("#C9A13F")]
    private func disk(_ d: Health.Disk) -> some View {
        Panel(title: "Disk space") {
            Text("\(Settle.size(d.free)) free of \(Settle.size(d.total))").fontWeight(.semibold).foregroundStyle(d.low ? Ink.late : Ink.ink).padding(.leading, 4)
            GeometryReader { g in
                HStack(spacing: 2) { ForEach(d.parts.filter { $0.bytes > 0 }, id: \.id) { p in Rectangle().fill(Self.colors[p.id] ?? Ink.quiet.opacity(0.45)).frame(width: max(3, g.size.width * Double(p.bytes) / Double(max(1, d.total)))) }; Spacer(minLength: 0) }.background(Ink.ink.opacity(0.1)).clipShape(.capsule)
            }.frame(height: 14).padding(.horizontal, 4).accessibilityLabel("\(Settle.size(d.used)) used of \(Settle.size(d.total))")
            FlowRow(spacing: 16) { ForEach(d.parts, id: \.id) { p in HStack(spacing: 6) { Circle().fill(Self.colors[p.id] ?? Ink.quiet.opacity(0.45)).frame(width: 9, height: 9); Text(p.label).foregroundStyle(Ink.quiet); Text(Settle.size(p.bytes)).foregroundStyle(Ink.ink) }.font(.callout).fixedSize() } }.padding(.leading, 4)
            if d.low { Say("The disk is \(Int(d.percent))% full. Recordings stop uploading when it runs out. Make the server's disk bigger, or delete an old semester's audio in Recordings.", bad: true) }
        }
    }
    private func backups(_ b: Health.Backups) -> some View {
        Panel(title: "Backups") {
            SetRow(title: b.last.map { "Last one \(Settle.ago(Settle.date($0.at)))" } ?? "No backups yet", hint: b.nightly_hour >= 0 ? "Every night after \(b.nightly_hour):00. The last \(b.keep_nightly) are kept, plus one before each update." : "Nightly backups are off.") {
                Button("Back Up Now") { busy = true; Task { await Settle.run { try await $0.ok("POST", "/server/backups") }; await load(); busy = false } }.disabled(busy)
            }
            ForEach(b.recent.prefix(4), id: \.name) { r in HStack { Text(r.kind).foregroundStyle(Ink.ink); Spacer(); Text("\(Settle.ago(Settle.date(r.at))), \(Settle.size(r.size))").font(.callout).foregroundStyle(Ink.quiet) }.padding(.horizontal, 13).frame(height: 34).background(Ink.row, in: .rect(cornerRadius: 11)) }
            Say("They hold your classes, assignments, notes, transcripts and summaries. Audio and attached files need a backup of the whole server.")
        }
    }
    private func online(_ h: Health) -> some View {
        let t = h.tunnel, s = Int(h.app.uptime_sec), on = t.state == "connected"
        return Panel(title: "Web address") {
            SetRow(title: on ? "Connected" : t.state == "down" ? "Down" : t.state == "off" ? "Not checked" : "Can't tell", hint: on ? "\(Settle.many(t.connections ?? 0, "live link")) to Cloudflare." : t.state == "down" ? "The server can't reach Cloudflare, so your address won't load away from home." : t.state == "off" ? "The Cloudflare check is turned off." : "On the server, run docker compose up -d cloudflared once in the CourseLoad folder to turn this check on.") {
                Image(systemName: on ? "checkmark.circle.fill" : t.state == "down" ? "exclamationmark.triangle.fill" : "questionmark.circle").font(.system(size: 18)).foregroundStyle(on ? Ink.accent : t.state == "down" ? Ink.late : Ink.quiet)
            }
            Say("Server version \(String((h.app.version ?? "local").prefix(7))), running for \(s >= 86400 ? Settle.many(s / 86400, "day") : s >= 3600 ? Settle.many(s / 3600, "hour") : Settle.many(max(1, s / 60), "minute")).")
        }
    }
    private func load() async {
        guard let api = APIClient.shared else { return }
        // Only the owner may see these two. Everyone else just sees this app's own part.
        up = (try? await api.get("/update/status", as: Status.self)) ?? up; h = (try? await api.get("/server/health", as: Health.self)) ?? h
        if let u = up, following == nil, u.can_update, u.pending == true || u.status?.state == "running" && u.version != settled { following = u.version ?? "" }
    }
    private func choose() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.message = "Choose your copy of the CourseLoad code. The app rebuilds itself from it."; p.prompt = "Use This Folder"
        Task { if await p.begin() == .OK, let u = p.url { app.repoPath = u.path; _ = await updater.check() } }
    }
}
