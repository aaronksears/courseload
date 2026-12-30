import SwiftUI

/// Every recording, newest first, a week at a time.
@available(iOS 26.0, *)
struct GlassLectures: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var uploader: Uploader
    @Environment(\.scenePhase) private var phase
    @State private var rows: [ClassRecording]?
    @State private var failed = false
    @State private var only = ""
    @State private var text = ""
    @State private var uploading = false

    var body: some View {
        let list = shown, weeks = Dictionary(grouping: list) { Day.weekStart($0.date) }.sorted { $0.key > $1.key }
        GlassPage(klass: store.klass(only)) {
            GlassHead(title: "Lectures", line: rows == nil ? "Loading..." : "\(list.count) \(list.count == 1 ? "recording" : "recordings")" + (store.klass(only).map { " in \($0.name)" } ?? ""))
            HStack(spacing: 10) {
                HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(Ink.quiet); TextField("Find by title", text: $text, prompt: Text("Find by title").foregroundStyle(Ink.quiet)).foregroundStyle(Ink.ink).submitLabel(.search).autocorrectionDisabled() }
                    .padding(.horizontal, 16).frame(height: 46).background(Ink.row, in: .capsule)
                Menu {
                    Picker("Class", selection: $only) { Text("All Classes").tag(""); ForEach(store.visibleClasses) { Text($0.name).tag($0.id) } }
                } label: { Image(systemName: only.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill").font(.body.weight(.semibold)).foregroundStyle(Ink.accent).frame(width: 46, height: 46).contentShape(.circle) }
                    .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Show one class")
                Button { uploading = true } label: { Image(systemName: "square.and.arrow.down").font(.body.weight(.semibold)).foregroundStyle(Ink.accent).frame(width: 46, height: 46).contentShape(.circle) }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Add an audio file")
            }
            if !uploader.journals.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "icloud.and.arrow.up").font(.title3).foregroundStyle(Ink.accent)
                    VStack(alignment: .leading, spacing: 2) { Text("\(uploader.journals.count) to upload").fontWeight(.semibold).foregroundStyle(Ink.ink); Text(uploader.status.isEmpty ? "Waiting for your server" : uploader.status).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(2) }
                    Spacer(minLength: 0)
                    Button("Try Again") { uploader.kick() }.buttonStyle(.glass).foregroundStyle(Ink.accent)
                }.padding(14).background(Ink.row, in: .rect(cornerRadius: 20))
            }
            if rows == nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
            else if list.isEmpty { GlassEmpty(failed ? "Couldn't load your lectures. Pull down to try again." : !text.isEmpty || !only.isEmpty ? "Nothing matches." : "Record a lecture, or add an audio file you already have.") }
            else {
                LazyVStack(alignment: .leading, spacing: 20) {
                    ForEach(weeks, id: \.key) { w, items in GlassPart(Day.weekName(w)) { GlassRows(items: items.sorted { $0.date > $1.date }, inset: 70) { r in Button { router.push(LectureRoute(id: r.id)) } label: { row(r) }.buttonStyle(.plain) } } }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline).toolbar { GlassTop() }
        .refreshable { await load() }
        .task(id: "\(phase == .active)|\(uploader.journals.count)") {
            guard phase == .active else { return }
            // Looks again while anything is uploading or being written down.
            repeat { await load(); guard (rows ?? []).contains(where: { FullRecording.busy.contains($0.status) }) else { return }; try? await Task.sleep(for: .seconds(15)) } while !Task.isCancelled
        }
        .sheet(isPresented: $uploading) { UploadAudioSheet(defaultClassId: only.isEmpty ? nil : only) { id in router.push(LectureRoute(id: id)) }.tint(Theme.accent) }
    }
    private var shown: [ClassRecording] {
        let seen = Set(store.visibleClasses.map(\.id)), q = text.trimmingCharacters(in: .whitespaces)
        return (rows ?? []).filter { r in (only.isEmpty ? r.class_id.map(seen.contains) ?? true : r.class_id == only) && (q.isEmpty || r.title.localizedCaseInsensitiveContains(q)) }
    }
    private func load() async {
        if let r = try? await APIClient.shared?.get("/recordings", as: [ClassRecording].self) { rows = r; failed = false } else if !Task.isCancelled { failed = true; if rows == nil { rows = [] } }
    }
    private func row(_ r: ClassRecording) -> some View {
        let k = store.klass(r.class_id)
        let more = [Day.pretty(r.date), lectureLength(r.duration_sec ?? 0), (r.parts_count ?? 0) > 1 ? "\(r.parts_count!) parts" : "", r.kind == "review" ? "Review" : r.kind == "other" ? "Other" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
        return HStack(spacing: 14) {
            if let k { GlassTile(klass: k, size: 42) } else { Image(systemName: "waveform").font(.system(size: 18, weight: .medium)).foregroundStyle(Ink.quiet).frame(width: 42, height: 42).background(Ink.line, in: .rect(cornerRadius: 12)) }
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title.isEmpty ? "Untitled recording" : r.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text(more).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1)
                if r.status != "transcribed" { Text((ClassRecording.statusLabels[r.status] ?? r.status) + (r.status == "transcribing" ? r.progress.map { ", \($0)%" } ?? "" : "")).font(.subheadline.weight(.medium)).foregroundStyle(r.status == "failed" ? Ink.late : Ink.accent) }
            }
            Spacer(minLength: 4)
            if r.summary_status == "done" { Image(systemName: "text.alignleft").font(.subheadline).foregroundStyle(Ink.quiet).accessibilityLabel("Has a summary") }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.quiet).accessibilityHidden(true)
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 66).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
