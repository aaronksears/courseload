import QuickLook
import SwiftUI

/// The files kept with one lecture: slides, handouts, anything. They open here, not in another app.
struct LectureFilesPart: View {
    var classId: String, date: String
    /// Beside a lecture on iPad, a file opens right there instead of over the page.
    var pick: ((Materials.File) -> Void)?
    @State private var files: [Materials.File]?
    @State private var problem: String?
    @State private var picking = false
    @State private var adding = false
    @State private var opening: String?
    @State private var shown: URL?
    @State private var renaming: Materials.File?
    @State private var name = ""
    @State private var removing: Materials.File?
    var body: some View {
        VStack(spacing: 0) {
            if let problem { Text(problem).font(.subheadline).foregroundStyle(Ink.late).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
            ForEach(files ?? []) { f in row(f); Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 62) }
            Button { picking = true } label: {
                HStack(spacing: 14) {
                    Group { if adding { ProgressView() } else { Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Ink.accent) } }.frame(width: 34)
                    VStack(alignment: .leading, spacing: 2) { Text(adding ? "Adding..." : "Add files").fontWeight(.semibold).foregroundStyle(Ink.ink); if (files ?? []).isEmpty { Text("Slides or handouts. Study guides can use them too.").font(.subheadline).foregroundStyle(Ink.quiet) } }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 14).frame(minHeight: 60).contentShape(.rect)
            }.buttonStyle(.plain).disabled(adding)
        }
        .background(Ink.row, in: .rect(cornerRadius: 20))
        .task(id: classId + date) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == classId { Task { await load() } } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in
            guard case .success(let urls) = r else { return }
            adding = true; Task { await Materials.add(classId, urls, date: date); adding = false }
        }
        .quickLookPreview($shown)
        .alert("Rename file", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { f in
            TextField("Name", text: $name)
            Button("Rename") { if !name.trimmingCharacters(in: .whitespaces).isEmpty { Materials.change(classId, f, ["title": name]) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(removing?.title ?? "this file")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { f in
            Button("Delete", role: .destructive) { Materials.remove(classId, f) }
        } message: { _ in Text("It's removed from the class and from any study guide that uses it. This can't be undone.") }
    }
    private func load() async { do { files = try await Materials.of(classId, date); problem = nil } catch { if !Task.isCancelled { problem = error.localizedDescription } } }
    private func row(_ f: Materials.File) -> some View {
        HStack(spacing: 0) {
            Button { open(f) } label: {
                HStack(spacing: 14) {
                    Group { if opening == f.id { ProgressView() } else { Image(systemName: Materials.symbol(f.kind)).foregroundStyle(Ink.accent) } }.frame(width: 34, height: 34).background(Ink.accent.opacity(0.13), in: .rect(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 2) { Text(f.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1).truncationMode(.middle); Text(f.kind_label).font(.subheadline).foregroundStyle(Ink.quiet) }
                    Spacer(minLength: 0)
                }.padding(.leading, 14).frame(minHeight: 60).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint("Opens it")
            Menu {
                Button("Rename", systemImage: "pencil") { name = f.title; renaming = f }
                Menu("Kind") { ForEach(Materials.kinds, id: \.0) { k, t in Button { Materials.change(classId, f, ["kind": k]) } label: { if f.kind == k { Label(t, systemImage: "checkmark") } else { Text(t) } } } }
                Button("Take Off This Lecture", systemImage: "minus.circle") { Materials.change(classId, f, ["lecture_date": NSNull()]) }
                Divider()
                Button("Delete", systemImage: "trash", role: .destructive) { removing = f }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Ink.quiet).frame(width: 48, height: 60).contentShape(.rect) }.accessibilityLabel("Options for \(f.title)")
        }
    }
    private func open(_ f: Materials.File) {
        if let pick { pick(f); return }
        opening = f.id
        Task { do { shown = try await FileCache.url(FileSpot(f, classId)) } catch { Store.shared.say(error.localizedDescription, error: true) }; opening = nil }
    }
}
