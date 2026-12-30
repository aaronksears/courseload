import SwiftUI

struct ObsidianTab: View {
    /// Both kinds of sync tell the app when something changes, and the app tells this.
    @ObservedObject private var app = AppModel.shared
    @ObservedObject private var store = Store.shared
    @State private var term = ""
    @State private var transcripts = false

    var body: some View {
        let v = VaultSync.shared.snapshot(), folder = str(v["folder"]), on = v["enabled"] as? Bool ?? false
        Panel(title: "Your notes, both ways") {
            Say("Pick a vault, and it gets a folder for each semester and class, with a note for every lecture. Write there or here and it shows up in both while CourseLoad is open. The rest of the vault is never read or changed.")
            if let folder {
                SetSwitch("Sync with \(name(folder))", state(v), on: Binding(get: { on }, set: { x in run { try await VaultSync.shared.set(enabled: x, transcripts: nil) } }))
                SetSwitch("Include full transcripts", on: Binding(get: { v["transcripts"] as? Bool ?? false }, set: { x in run { try await VaultSync.shared.set(enabled: nil, transcripts: x) } }))
                HStack {
                    Button("Show in Finder") { VaultSync.shared.reveal() }
                    Button("Change Vault...") { run { try await VaultSync.shared.choose() } }
                    if on { Button("Sync Now") { Task { await VaultSync.shared.sync(asked: true) } }.disabled(v["running"] as? Bool ?? false) }
                    Spacer()
                }.padding(.top, 2)
            } else { HStack(spacing: 10) { Button { run { try await VaultSync.shared.choose() } } label: { MainLabel("Choose Your Vault...") }.modifier(MainButton()); Spacer() } }
            if on, let p = v["paused"] as? [String: Any] { paused(p) }
            if on, let s = v["skipped"] as? [[String: Any]], !s.isEmpty {
                Text("\(Settle.many(s.count, "file")) not synced").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 4)
                ForEach(Array(s.enumerated()), id: \.offset) { _, x in Say("\(x["path"] as? String ?? ""): \(x["reason"] as? String ?? "")") }
            }
        }
        .task { await VaultSync.shared.findAccount(); app.objectWillChange.send() }
        let o = ObsidianSync.shared.snapshot(), place = ObsidianSync.folder
        Panel(title: "Lectures only, one way") {
            Say("Writes your summaries and topics into a CourseLoad folder every 15 minutes. You don't need this if you use the one above. Notes you change there are left alone.")
            if let place {
                SetSwitch("Sync to \(name(place))/CourseLoad", oneWay(o), on: Binding(get: { ObsidianSync.enabled }, set: { ObsidianSync.enabled = $0; app.objectWillChange.send(); if $0 { Task { await ObsidianSync.shared.sync() } } }))
                SetSwitch("Include full transcripts", on: Binding(get: { ObsidianSync.transcripts }, set: { ObsidianSync.transcripts = $0; app.objectWillChange.send(); if ObsidianSync.enabled { Task { await ObsidianSync.shared.sync() } } }))
            }
            HStack {
                Button(place == nil ? "Choose a Folder..." : "Change Folder...") { Task { if await ObsidianSync.shared.chooseFolder() != nil { ObsidianSync.enabled = true; app.objectWillChange.send(); await ObsidianSync.shared.sync(force: true) } } }
                if place != nil, ObsidianSync.enabled { Button("Sync Now") { Task { await ObsidianSync.shared.sync(force: true) } }.disabled(ObsidianSync.shared.running) }
                Spacer()
            }.padding(.top, 2)
        }
        Panel(title: "Download as a vault") {
            Say("One note for each lecture, topic and class, linked together, ready to unzip into a vault. Downloading again later replaces the same notes.")
            SetRow(title: "Which classes") { FormMenu(name: "Which classes", items: [("", "Every class", "square.stack")] + store.termNames.map { ($0, $0, "calendar") }, choice: term, wide: true) { term = $0 }.frame(width: 190) }
            SetSwitch("Include full transcripts", on: $transcripts)
            HStack(spacing: 10) { Button("Download...") { var q: [String: String] = [:]; if !term.isEmpty { q["term"] = term }; if transcripts { q["transcripts"] = "true" }; Task { await Settle.save("/obsidian.zip", q, name: term.isEmpty ? "CourseLoad vault.zip" : "CourseLoad \(term).zip") } }; Spacer() }.padding(.top, 5)
        }
    }

    @ViewBuilder private func paused(_ p: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch p["kind"] as? String {
            case "vanished":
                let n = p["count"] as? Int ?? 0
                Text("Paused: \(Settle.many(n, "note")) disappeared from the vault at once. Did you mean to delete \(n == 1 ? "it" : "them")?").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) { Button("Put Them Back") { resume("restore") }; Button("Delete Them", role: .destructive) { resume("delete") } }
            case "existing":
                let n = p["names"] as? [String] ?? []
                Text("Paused: your vault already has \(n.joined(separator: ", ")). Use \(n.count == 1 ? "that folder" : "those folders")? Notes already inside are read and synced too.").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) { Button(n.count == 1 ? "Use It" : "Use Them") { resume("use") }; Button("Pick Another Vault...") { run { try await VaultSync.shared.choose() } } }
            default: Text(p["text"] as? String ?? "Syncing is paused.").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 11))
    }
    private func resume(_ c: String) { run { try await VaultSync.shared.resume(c) } }
    private func run(_ work: @escaping @MainActor () async throws -> Void) { Task { do { try await work() } catch { store.say(error.localizedDescription, error: true) }; app.objectWillChange.send() } }
    /// Values come wrapped, since the same snapshot goes to the website's page.
    private func str(_ v: Any?) -> String? { let p = Bridge.plain(v); return p as? String }
    private func name(_ path: String) -> String { URL(fileURLWithPath: path).lastPathComponent }
    private func when(_ v: Any?) -> String { Settle.ago(Settle.date(Bridge.plain(v) as? String)) }
    private func state(_ v: [String: Any]) -> String {
        if let e = str(v["lastError"]) { return "Not synced: \(e)" }
        let t = when(v["lastSync"]); return t.isEmpty ? "" : "In step \(t), \(Settle.many(v["notes"] as? Int ?? 0, "note"))"
    }
    private func oneWay(_ o: [String: Any]) -> String {
        if let e = str(o["lastError"]) { return "The last sync didn't work: \(e)" }
        let t = when(o["lastSync"]), kept = (o["keptEdits"] as? [String])?.count ?? 0
        return t.isEmpty ? "" : "Synced \(t), \(Settle.many(o["notes"] as? Int ?? 0, "note"))" + (kept > 0 ? ". Kept your changes to \(kept)." : "")
    }
}
