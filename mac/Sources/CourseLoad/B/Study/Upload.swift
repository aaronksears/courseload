import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Adds an audio or video file: a new recording, or another part of one.
struct UploadSheet: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    var onto: FullRecording?
    @State private var file: URL?
    @State private var length = 0.0
    @State private var klass = ""
    @State private var kind = "lecture"
    @State private var date = Date()
    @State private var title = ""
    @State private var sameDay: [ClassRecording] = []
    @State private var join = ""
    @State private var sent: Double?
    @State private var problem: String?
    /// What's already on the server after a failed try, so the next one carries on.
    @State private var started: (rec: String, part: String?)?

    private var named: String { let k = store.klass(klass); return recordingTitle(k, store.terms.first { $0.name == k?.term }, date: Day.string(date), kind: kind) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(onto == nil ? "Upload audio" : "Add audio to \(onto!.title.isEmpty ? "this recording" : onto!.title)").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            Button(action: choose) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform").font(.title2).foregroundStyle(Ink.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file?.lastPathComponent ?? "Choose an audio or video file").fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1).truncationMode(.middle)
                        Text(file == nil ? "Voice Memos, mp3, wav, mov, mp4 and more. You can also drop one here." : length > 0 ? lectureLength(length) : "Ready to upload").font(.callout).foregroundStyle(Ink.quiet)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 14)).contentShape(.rect)
            }
            .buttonStyle(.plain).modifier(Outline(radius: 14)).disabled(sent != nil || started != nil)
            if file != nil, onto == nil {
                VStack(spacing: 9) {
                    FormLine(name: "Class") { FormMenu(name: "Class", items: FormMenu.classes(store.visibleClasses, none: "No class"), choice: klass, wide: true) { klass = $0 } }
                    FormLine(name: "Date") { DatePill(date: Day.string(date)) { date = Day.date($0) ?? date } }
                    if !sameDay.isEmpty { FormLine(name: "Add to") { FormMenu(name: "Add to", items: [("", "A new recording", "plus")] + sameDay.map { ($0.id, $0.title, "waveform") }, choice: join, wide: true) { join = $0 } } }
                    if join.isEmpty {
                        FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.recordings, choice: kind, wide: true) { kind = $0 } }
                        FormLine(name: "Title") { FormField(hint: named, text: $title) }
                    }
                }
                .disabled(sent != nil || started != nil)
            }
            if let sent { VStack(alignment: .leading, spacing: 5) { ProgressView(value: sent).tint(Ink.accent); Text("Uploading, \(Int(sent * 100))%").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet) } }
            if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text("Transcribed on \(MacOwner.mac).").font(.callout).foregroundStyle(Ink.quiet)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(sent != nil)
                Button { upload() } label: { MainLabel(started == nil ? "Upload" : "Try Again") }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction).disabled(file == nil || sent != nil)
            }
            .controlSize(.large)
        }
        .padding(24).frame(width: 440).interactiveDismissDisabled(sent != nil)
        .dropDestination(for: URL.self) { u, _ in guard sent == nil, started == nil, let f = u.first else { return false }; Task { await take(f) }; return true }
        .task { if file == nil, let f = nav.uploadFile { await take(f) } }
        .task(id: "\(klass) \(Day.string(date)) \(file == nil)") {
            guard onto == nil, file != nil else { return }
            let d = Day.string(date), l = (try? await APIClient.shared?.get("/recordings", query: ["date_from": d, "date_to": d], as: [ClassRecording].self)) ?? []
            sameDay = l.filter { ($0.class_id ?? "") == klass }
            if !sameDay.contains(where: { $0.id == join }) { join = "" }
        }
    }

    private func choose() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio, .movie, .audiovisualContent]; p.allowsMultipleSelection = false
        if p.runModal() == .OK, let u = p.url { Task { await take(u) } }
    }
    /// A Voice Memo is saved when it stops, so the class is matched to when it began.
    private func take(_ u: URL) async {
        let t = (try? await AVURLAsset(url: u).load(.duration))?.seconds ?? 0
        length = t.isFinite ? max(0, t) : 0; file = u; problem = nil
        guard onto == nil else { return }
        if let f = nav.uploadFor { date = Day.date(f.date) ?? began(u); klass = f.klass } else { date = began(u); klass = ClassTime.at(date) ?? "" }
    }
    private func began(_ u: URL) -> Date { ((try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()).addingTimeInterval(-length) }

    private func upload() {
        guard let file, let api = APIClient.shared, sent == nil else { return }
        sent = 0; problem = nil
        Task {
            struct Made: Decodable { var id: String }
            do {
                if started == nil {
                    var id = onto?.id ?? join
                    if id.isEmpty { let t = title.trimmingCharacters(in: .whitespaces); id = try await api.ok("POST", "/recordings", json: ["class_id": klass.isEmpty ? NSNull() as Any : klass, "title": t.isEmpty ? named : t, "kind": kind, "date": Day.string(date)]).decode(Made.self).id }
                    started = (id, nil)
                }
                if started!.part == nil {
                    started!.part = try await api.ok("POST", "/recordings/\(started!.rec)/parts", json: ["source": "upload", "original_name": file.lastPathComponent, "content_type": UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "", "started_at": ISO8601DateFormatter().string(from: began(file))]).decode(Made.self).id
                }
                let part = started!.part!, h = try FileHandle(forReadingFrom: file), size = try h.seekToEnd(), piece: UInt64 = 8 << 20, count = max(1, Int((size + piece - 1) / piece))
                defer { try? h.close() }
                var i = 0, misses = 0
                while i < count {
                    try h.seek(toOffset: UInt64(i) * piece)
                    let r = try? await api.send("PUT", "/parts/\(part)/chunks/\(i)", body: try h.read(upToCount: Int(piece)) ?? Data())
                    if r?.status == 200 { i += 1; misses = 0; sent = Double(i) / Double(count) }
                    else if r?.status == 409, let n = r?.dict["expected"] as? Int, n != i { i = n } // a lost reply: the server says which piece it wants
                    else { misses += 1; if misses > 3 { throw APIError.http(r?.status ?? 0, r?.detail.isEmpty == false ? r!.detail : "The upload stopped. Check your connection and try again.") } }
                }
                try await api.ok("POST", "/parts/\(part)/finish", json: ["duration_sec": length > 0 ? length as Any : NSNull()])
                sent = nil; dismiss()
                if onto == nil { nav.go(.lecture(started!.rec)) } else { NotificationCenter.default.post(name: .lectureChanged, object: started!.rec) }
                store.say("Uploaded. The transcript comes next.")
            } catch { sent = nil; problem = error.localizedDescription }
        }
    }
}
extension Notification.Name { static let lectureChanged = Notification.Name("lectureChanged") }
