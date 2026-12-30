import SwiftUI

struct RecordingsTab: View {
    @ObservedObject private var engine = AppModel.shared.engine
    @ObservedObject private var uploader = AppModel.shared.uploader
    @ObservedObject private var store = Store.shared
    @AppStorage("classReminders") private var remind = true
    @AppStorage("classReminderMinutes") private var minutes = 1
    @State private var token = ""
    @State private var rows: [Row]?
    @State private var deleting: Row?
    struct Row: Decodable, Identifiable { var term: String, bytes: Int64, parts: Int, deleted_parts: Int?; var id: String { term } }

    var body: some View {
        Panel(title: "Transcripts on this Mac") {
            if engine.isInstalled, engine.status != .setupNeeded, engine.status != .installing { working } else { setup }
            if uploader.pendingBytes > 0 {
                SetRow(title: "Uploading \(Settle.size(Int64(uploader.pendingBytes)))", hint: uploader.lastError ?? "") { Button("Try Now") { uploader.kick() } }
            }
        }
        Panel(title: "Class reminders") {
            SetSwitch("Remind me to record", on: $remind)
            if remind {
                SetRow(title: "When") {
                    FormMenu(name: "When", items: [0, 1, 2, 5, 10].map { (id: "\($0)", title: $0 == 0 ? "At the start" : "\($0) minute\($0 == 1 ? "" : "s") before", symbol: "clock") }, choice: "\(minutes)", wide: true) { minutes = Int($0) ?? 1 }.frame(width: 190)
                }
            }
        }
        Panel(title: "Audio on your server") {
            Say("Deleting audio keeps transcripts and summaries.")
            if let rows {
                if rows.isEmpty { Say("No recordings yet.") }
                ForEach(rows) { r in
                    SetRow(title: r.term, hint: "\(Settle.size(r.bytes)), \(Settle.many(r.parts, "file"))" + ((r.deleted_parts ?? 0) > 0 ? ", \(r.deleted_parts!) already deleted" : "")) {
                        Button("Download...") { Task { await Settle.save("/recordings/storage/audio.zip", ["term": r.term], name: "\(r.term) audio.zip") } }.disabled(r.parts == 0)
                        Button("Delete Audio", role: .destructive) { deleting = r }.disabled(r.parts == 0)
                    }
                }
            } else { ProgressView().controlSize(.small) }
        }
        .task { await load() }
        .confirmationDialog("Delete all the audio from \(deleting?.term ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { r in
            Button("Delete Audio", role: .destructive) { Task { await Settle.run { api in
                let d = try await api.ok("DELETE", "/recordings/storage/audio", query: ["term": r.term]).dict
                store.say("Deleted \(Settle.many(d["deleted"] as? Int ?? 0, "file")) and freed \(Settle.size((d["bytes"] as? NSNumber)?.int64Value ?? 0)).")
            }; await load() } }
        } message: { _ in Text("This can't be undone. Transcripts and summaries are kept.") }
    }
    private func load() async { rows = (try? await APIClient.shared?.get("/recordings/storage", as: [Row].self)) ?? rows ?? [] }

    @ViewBuilder private var working: some View {
        let now = engine.current, waiting = engine.queue.filter { $0["status"] as? String == "waiting" && $0["id"] as? String != now?["id"] as? String }
        if engine.status == .transcribing, let now {
            VStack(alignment: .leading, spacing: 8) {
                Text(title(now)).fontWeight(.semibold).foregroundStyle(Ink.ink)
                PartBar(part: Double(engine.progress) / 100)
                Text("Transcribing, \(engine.progress)%").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet)
            }.padding(13).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 11))
        } else if engine.status == .paused {
            SetRow(title: "Waiting", hint: engine.reason) { if !waiting.isEmpty, !engine.reason.localizedCaseInsensitiveContains("recording") { Button("Transcribe Now Anyway") { engine.processNow() } } }
        } else { SetRow(title: waiting.isEmpty ? "Nothing waiting" : "\(waiting.count) waiting") { EmptyView() } }
        ForEach(Array(waiting.enumerated()), id: \.offset) { _, q in
            // A family member's recording: this Mac transcribes it, but only they can open it.
            let id = q["owner_name"] == nil || q["owner_name"] is NSNull ? q["recording_id"] as? String : nil
            OpenRow(symbol: "waveform", title: title(q), detail: [q["owner_name"] as? String, q["class_name"] as? String].compactMap { $0 }.joined(separator: ", "), end: (q["recording_date"] as? String).map { Day.format($0, "MMMd") } ?? "") { if let id { DesignSwitch.roomy().nav.go(.lecture(id)) } }.disabled(id == nil)
        }
        if let e = engine.lastError { Say("Last problem: \(e)", bad: true) }
    }
    private func title(_ q: [String: Any]) -> String { q["recording_title"] as? String ?? "Recording" }

    @ViewBuilder private var setup: some View {
        Say("Needs a 3 GB download and a free Hugging Face account.")
        if engine.status == .installing {
            HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Setting up. This takes a few minutes.").foregroundStyle(Ink.ink) }.padding(.leading, 4)
            if let log = engine.snapshot()["setupLog"] as? String, !log.isEmpty { LogBox(text: log) }
        } else {
            step(1, "Make a free account", "Join", "https://huggingface.co/join")
            step(2, "Accept the terms of the speaker model", "Open", "https://huggingface.co/pyannote/speaker-diarization-community-1")
            step(3, "Make a token with Read access", "Open", "https://huggingface.co/settings/tokens")
            SetRow(title: "4. Paste the token") { SecretField(hint: "hf_...", text: $token).frame(width: 220); Button { install() } label: { MainLabel("Set Up") }.modifier(MainButton()).disabled(token.trimmingCharacters(in: .whitespaces).isEmpty) }
            if let e = engine.lastError { Say(e, bad: true) }
        }
    }
    private func step(_ n: Int, _ t: String, _ b: String, _ url: String) -> some View { SetRow(title: "\(n). \(t)") { Button(b) { NSWorkspace.shared.open(URL(string: url)!) } } }
    private func install() { let t = token; token = ""; Task { do { try await engine.setup(token: t) } catch { store.say(error.localizedDescription, error: true) } } }
}

struct PartBar: View {
    var part: Double, bad = false
    var body: some View {
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Ink.ink.opacity(0.1)); Capsule().fill(bad ? Ink.late : Ink.accent).frame(width: max(8, g.size.width * min(1, max(0, part)))) } }.frame(height: 8).accessibilityHidden(true)
    }
}
struct LogBox: View {
    var text: String
    var body: some View {
        ScrollView { Text(text).font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.quiet).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
            .defaultScrollAnchor(.bottom).frame(height: 130).background(Ink.row, in: .rect(cornerRadius: 11))
    }
}
