import SwiftUI
import PhotosUI
import QuickLook
import UniformTypeIdentifiers

// The pieces the assignment sheet and page share: progress, checklist,
// description, files and the "plan a day" sheet. Each matches a web component
// (components/ProgressSlider, Checklist, RichDescription, AssignmentFiles and
// touch/MoveSheet).

// MARK: progress

/// A slider that saves when you let go. With a checklist or a study plan the
/// progress comes from those, and it's a read-only bar instead.
struct ProgressControl: View {
    var assignment: Assignment
    @EnvironmentObject var store: Store
    @State private var value: Double = 0
    @State private var dragging = false

    var body: some View {
        let saved = assignment.effectiveProgress
        let plan = store.hasStudyPlan(assignment.id)
        let hasList = !(assignment.subtasks ?? []).isEmpty
        let source: String? = hasList ? (plan ? "checklist and study plan" : "checklist") : plan ? "study plan" : nil

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let source {
                    Text("Progress ").fontWeight(.semibold) + Text("· set by \(source)").foregroundStyle(Theme.muted)
                } else {
                    Text("Progress").fontWeight(.semibold)
                }
                Spacer()
                Text("\(source == nil ? Int(value) : saved)%").fontWeight(.semibold).monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(Theme.ink.opacity(0.65))

            if source != nil {
                GeometryReader { g in
                    Capsule().fill(Theme.wash)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.accent).frame(width: g.size.width * CGFloat(saved) / 100)
                        }
                }
                .frame(height: 8)
                .accessibilityElement()
                .accessibilityLabel("Progress")
                .accessibilityValue("\(saved) percent")
            } else {
                Slider(value: $value, in: 0...100, step: 5) { editing in
                    dragging = editing
                    if !editing { commit(saved) }
                }
                .tint(Theme.accent)
                .accessibilityLabel("Progress")
                .accessibilityValue("\(Int(value)) percent")
            }
        }
        .onAppear { value = Double(saved) }
        .onChange(of: saved) { _, new in if !dragging { value = Double(new) } }
        .sensoryFeedback(.selection, trigger: Int(value) / 25)
    }

    /// progressPatch in lib/progress.js: 100% is done, more than 0 is started,
    /// back to 0 after done is not started.
    private func commit(_ saved: Int) {
        let p = Int(value)
        guard p != saved else { return }
        var patch: Patch = ["progress": p]
        if p == 100 { patch["status"] = "done" }
        else if p > 0 && assignment.status != "in_progress" { patch["status"] = "in_progress" }
        else if p == 0 && assignment.status == "done" { patch["status"] = "not_started" }
        Task { await store.update(assignment.id, patch) }
    }
}

// MARK: checklist

/// Steps inside an assignment. Ticking them sets the progress (2 of 5 = 40%).
/// Tap a step to rename it; its menu moves or deletes it.
struct ChecklistView: View {
    var assignment: Assignment
    var compact = false
    @EnvironmentObject var store: Store
    @State private var draft = ""
    @State private var renaming: String?
    @State private var renameText = ""
    @FocusState private var focus: Field?

    enum Field: Hashable { case add, rename }

    private var items: [Subtask] { assignment.subtasks ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !items.isEmpty {
                Text("\(items.filter(\.done).count) of \(items.count) done")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                    .padding(.bottom, 4)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { i, s in
                row(s, index: i)
            }
            HStack(spacing: 10) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.4))
                    .frame(width: 24)
                TextField("", text: $draft, prompt: Text(items.isEmpty ? "Break it into steps" : "Add a step")
                    .foregroundStyle(Theme.ink.opacity(0.4)))
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .focused($focus, equals: .add)
                    .submitLabel(.next)
                    .onSubmit(add)
                    .accessibilityLabel("Add a checklist step")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 42)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(focus == .add ? Theme.accent.opacity(0.6) : Theme.line))
            .padding(.top, 4)
        }
        .animation(.snappy(duration: 0.2), value: items)
    }

    /// The checkbox's color: the same as a to-do's in Liquid Glass.
    private var tick: Color { PaletteStore.isGlass ? Theme.accent : Theme.success }
    private func row(_ s: Subtask, index i: Int) -> some View {
        HStack(spacing: 10) {
            Button {
                Task { await store.updateSubtask(assignment.id, s.id, ["done": !s.done]) }
            } label: {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(s.done ? tick : .clear)
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(s.done ? tick : Theme.ink.opacity(0.3), lineWidth: 2))
                    // Paper, not white: on dark palettes the green is light, so the tick goes dark.
                    .overlay { if s.done { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(Theme.paper) } }
                    .frame(width: 22, height: 22)
                    .frame(width: 24, height: compact ? 38 : 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .sensoryFeedback(.impact(weight: .light), trigger: s.done)
            .accessibilityLabel(s.title)
            .accessibilityValue(s.done ? "Done" : "Not done")
            .accessibilityAddTraits(.isToggle)

            if renaming == s.id {
                TextField("", text: $renameText)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .focused($focus, equals: .rename)
                    .submitLabel(.done)
                    .onSubmit { rename(s) }
                    .onChange(of: focus) { _, f in if f != .rename && renaming == s.id { rename(s) } }
            } else {
                Button {
                    renameText = s.title
                    renaming = s.id
                    focus = .rename
                } label: {
                    Text(s.title)
                        .font(.subheadline)
                        .foregroundStyle(s.done ? Theme.ink.opacity(0.45) : Theme.ink)
                        .strikethrough(s.done, color: Theme.ink.opacity(0.45))
                        .frame(maxWidth: .infinity, minHeight: compact ? 38 : 44, alignment: .leading)
                        .multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Double-tap to rename")
            }

            Menu {
                Button { renameText = s.title; renaming = s.id; focus = .rename } label: { Label("Rename", systemImage: "pencil") }
                if i > 0 { Button { move(i, by: -1) } label: { Label("Move up", systemImage: "arrow.up") } }
                if i < items.count - 1 { Button { move(i, by: 1) } label: { Label("Move down", systemImage: "arrow.down") } }
                Button(role: .destructive) {
                    Task { await store.deleteSubtask(assignment.id, s.id) }
                } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.35))
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(s.title)")
        }
        .padding(.leading, 2)
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        draft = ""
        focus = .add // stay in the field to add the next one
        Task { await store.addSubtask(assignment.id, title: t) }
    }

    private func rename(_ s: Subtask) {
        let t = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        if !t.isEmpty && t != s.title { Task { await store.updateSubtask(assignment.id, s.id, ["title": t]) } }
    }

    private func move(_ i: Int, by d: Int) {
        var ids = items.map(\.id)
        ids.swapAt(i, i + d)
        Task { await store.reorderSubtasks(assignment.id, ids: ids) }
    }
}

// MARK: description

/// The description as formatted text, with an editor and a small formatting bar.
/// It's stored as Markdown, the same as on the web.
struct DescriptionView: View {
    var assignment: Assignment
    var compact = false
    @EnvironmentObject var store: Store
    @State private var editing = false
    @State private var draft = ""
    @State private var selection: TextSelection?
    @State private var saving = false
    @State private var linkOpen = false
    @State private var linkURL = ""
    @FocusState private var focused: Bool

    private var value: String { assignment.description ?? "" }

    var body: some View {
        if editing { editor } else { published }
    }

    @ViewBuilder private var published: some View {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Button { start() } label: {
                if PaletteStore.isGlass { Label("Add a description", systemImage: "pencil").modifier(GlassWide()) } else { Label("Add a description", systemImage: "pencil")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink.opacity(0.55))
                    .frame(maxWidth: .infinity, minHeight: compact ? 48 : 64)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle()) }
            }
            .buttonStyle(PressableStyle())
        } else {
            VStack(alignment: .leading, spacing: 10) {
                MarkdownText(text: value)
                Button { start() } label: {
                    Label("Edit", systemImage: "pencil").font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                        .frame(minHeight: 32)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    tool("bold", "Bold") { wrap("**") }
                    tool("italic", "Italic") { wrap("*") }
                    tool("strikethrough", "Strikethrough") { wrap("~~") }
                    tool("textformat.size", "Heading") { prefix { _ in "## " } }
                    tool("list.bullet", "Bulleted list") { prefix { _ in "- " } }
                    tool("list.number", "Numbered list") { prefix { "\($0 + 1). " } }
                    tool("link", "Link") { linkURL = ""; linkOpen = true }
                }
                .padding(.horizontal, 6)
            }
            .frame(height: 44)
            .background(Theme.wash.opacity(0.6))
            Divider().overlay(Theme.line)
            TextEditor(text: $draft, selection: $selection)
                .focused($focused)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .scrollContentBackground(.hidden)
                .frame(minHeight: compact ? 140 : 200)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("Instructions, links, chapters to read, what done looks like...")
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.4))
                            .padding(.horizontal, 13).padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }
                }
            Divider().overlay(Theme.line)
            HStack {
                Text("Markdown").font(.caption).foregroundStyle(Theme.muted)
                Spacer()
                Button("Cancel") { editing = false }.buttonStyle(.ghost)
                Button(saving ? "Saving…" : "Save") { Task { await save() } }.buttonStyle(.primary).disabled(saving)
            }
            .padding(10)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent.opacity(0.5)))
        .alert("Add a link", isPresented: $linkOpen) {
            TextField("Address", text: $linkURL)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Add") { insertLink() }
        } message: {
            Text("The selected words become the link.")
        }
    }

    private func tool(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink.opacity(0.7))
                .frame(width: 40, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }

    private func start() {
        draft = value
        selection = nil
        editing = true
        focused = true
    }

    private func save() async {
        saving = true
        if draft != value { await store.update(assignment.id, ["description": draft]) }
        saving = false
        editing = false
    }

    // Offsets of the selection in characters (the end when there's none).
    private var selected: (Int, Int) {
        if let sel = selection, case .selection(let r) = sel.indices,
           r.lowerBound >= draft.startIndex, r.upperBound <= draft.endIndex {
            return (draft.distance(from: draft.startIndex, to: r.lowerBound),
                    draft.distance(from: draft.startIndex, to: r.upperBound))
        }
        return (draft.count, draft.count)
    }

    private func select(_ a: Int, _ b: Int) {
        let s = draft.index(draft.startIndex, offsetBy: min(a, draft.count))
        let e = draft.index(draft.startIndex, offsetBy: min(b, draft.count))
        selection = TextSelection(range: s..<e)
    }

    private func wrap(_ mark: String, placeholder: String = "text") {
        let (a, b) = selected
        let chars = Array(draft)
        let inner = a < b ? String(chars[a..<b]) : placeholder
        draft = String(chars[..<a]) + mark + inner + mark + String(chars[b...])
        select(a + mark.count, a + mark.count + inner.count)
    }

    /// A prefix at the start of every selected line (lists, headings).
    private func prefix(_ make: (Int) -> String) {
        let (a, b) = selected
        let chars = Array(draft)
        var start = a
        while start > 0 && chars[start - 1] != "\n" { start -= 1 }
        var end = b
        while end < chars.count && chars[end] != "\n" { end += 1 }
        let lines = String(chars[start..<end]).components(separatedBy: "\n")
        let replaced = lines.enumerated().map { i, l in
            make(i) + l.replacing(/^\s*([-*]|\d+[.)]|#{1,3})\s+/, with: "")
        }.joined(separator: "\n")
        draft = String(chars[..<start]) + replaced + String(chars[end...])
        select(start, start + replaced.count)
    }

    private func insertLink() {
        let raw = linkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        let url = raw.firstMatch(of: /^(?i)(https?:\/\/|mailto:)/) != nil ? raw : "https://\(raw)"
        let (a, b) = selected
        let chars = Array(draft)
        let text = a < b ? String(chars[a..<b]) : raw.replacing(/^(?i)https?:\/\//, with: "")
        let md = "[\(text)](\(url))"
        draft = String(chars[..<a]) + md + String(chars[b...])
        select(a + md.count, a + md.count)
    }
}

// MARK: files

/// Files attached to an assignment: open in Quick Look, add from Photos or
/// Files, remove.
struct FilesView: View {
    var assignmentId: String
    var compact = false
    @EnvironmentObject var store: Store
    @State private var files: [AssignmentFile]?
    @State private var busy = false
    @State private var opening: String?
    @State private var preview: URL?
    @State private var pickingFiles = false
    @State private var pickingPhotos = false
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var removing: AssignmentFile?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let files, !files.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(files.enumerated()), id: \.element.id) { i, f in
                        if i > 0 { Divider().overlay(Theme.line) }
                        fileRow(f)
                    }
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
            } else if files == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            }

            Menu {
                Button { pickingPhotos = true } label: { Label("Photo Library", systemImage: "photo.on.rectangle") }
                Button { pickingFiles = true } label: { Label("Choose File", systemImage: "folder") }
            } label: {
                let name = HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small) } else { Image(systemName: "paperclip") }
                    Text(busy ? "Uploading..." : "Attach files")
                }
                if PaletteStore.isGlass { name.modifier(GlassWide()) } else { name
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink.opacity(0.55))
                .frame(maxWidth: .infinity, minHeight: compact ? 48 : 64)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                .contentShape(Rectangle()) }
            }
            .disabled(busy)
        }
        .task(id: assignmentId) { files = await store.files(assignmentId) }
        .quickLookPreview($preview)
        .photosPicker(isPresented: $pickingPhotos, selection: $photoItems, matching: .any(of: [.images, .screenshots]))
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            photoItems = []
            Task { await uploadPhotos(items) }
        }
        .fileImporter(isPresented: $pickingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await uploadFiles(urls) } }
        }
        .confirmationDialog("Remove \(removing?.filename ?? "this file")?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let f = removing { Task { if await store.deleteFile(f) { files = await store.files(assignmentId) } } }
            }
        }
    }

    private func fileRow(_ f: AssignmentFile) -> some View {
        HStack(spacing: 12) {
            Button { Task { await open(f) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol(f.content_type))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .frame(width: 34, height: 34)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.filename).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(size(f.size)).font(.caption).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 0)
                    if opening == f.id { ProgressView().controlSize(.small) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the file")
            Button { removing = f } label: {
                Image(systemName: "trash").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink.opacity(0.4))
                    .frame(width: 40, height: 40).contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .accessibilityLabel("Remove \(f.filename)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
    }

    private func open(_ f: AssignmentFile) async {
        opening = f.id
        preview = await store.download(f)
        opening = nil
    }

    private func uploadPhotos(_ items: [PhotosPickerItem]) async {
        busy = true
        var uploads: [Store.Upload] = []
        let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash))
        for (i, item) in items.enumerated() {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            // HEIC doesn't open everywhere; send a JPEG like a browser would.
            if let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.85) {
                uploads.append(.init(filename: "Photo \(stamp)\(items.count > 1 ? " \(i + 1)" : "").jpg", contentType: "image/jpeg", data: jpg))
            }
        }
        await finish(uploads)
    }

    private func uploadFiles(_ urls: [URL]) async {
        busy = true
        var uploads: [Store.Upload] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            uploads.append(.init(filename: url.lastPathComponent, contentType: type, data: data))
        }
        await finish(uploads)
    }

    private func finish(_ uploads: [Store.Upload]) async {
        if !uploads.isEmpty, await store.uploadFiles(assignmentId, uploads) {
            files = await store.files(assignmentId)
            store.say(uploads.count == 1 ? "Attached \(uploads[0].filename)" : "Attached \(uploads.count) files")
        }
        busy = false
    }

    private func symbol(_ type: String) -> String {
        if type.hasPrefix("image/") { return "photo" }
        if type == "application/pdf" || type.hasPrefix("text/") { return "doc.text" }
        return "doc"
    }

    private func size(_ n: Int) -> String {
        n < 1024 ? "\(n) B" : n < 1024 * 1024 ? "\(n / 1024) KB" : String(format: "%.1f MB", Double(n) / 1024 / 1024)
    }
}

// MARK: plan a day

/// Pick the day to work on it (the touch stand-in for dragging a card in the week
/// planner): a day this week, flip weeks with the arrows, back to its due date,
/// or any date.
struct MoveSheet: View {
    var assignmentId: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("week.showSunday", store: AppGroup.defaults) private var showSunday = false
    @State private var cursor = Day.today

    var body: some View {
        if let a = store.assignment(assignmentId) {
            let current = a.plannedDate
            let start = Day.weekStart(cursor)
            let days = (0..<7).map { Day.add($0, to: start) }.dropFirst(showSunday ? 0 : 1)
            NavigationStack {
                ScrollView {
                    VStack(spacing: 16) {
                        HStack {
                            arrow("chevron.left", "Previous week") { cursor = Day.add(-7, to: cursor) }
                            Spacer()
                            Text("\(Day.format(days.first!, "MMMd")) to \(Day.format(days.last!, "MMMd"))")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            Spacer()
                            arrow("chevron.right", "Next week") { cursor = Day.add(7, to: cursor) }
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(Array(days), id: \.self) { d in dayButton(d, a: a, current: current) }
                        }
                        VStack(spacing: 8) {
                            if current != a.due_date {
                                Button { move(a, to: a.due_date) } label: {
                                    Label("Back to its due date, \(Day.pretty(a.due_date))", systemImage: "arrow.uturn.backward")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.ghost(fullWidth: true))
                            }
                            HStack {
                                Text("Another date").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.8))
                                Spacer()
                                DatePicker("Another date", selection: Binding(
                                    get: { Day.date(current) ?? Date() },
                                    set: { move(a, to: Day.string($0)) }), displayedComponents: .date).labelsHidden()
                            }
                            .padding(.leading, 20).padding(.trailing, 8)
                            .frame(minHeight: 52)
                            .controlShape(Capsule())
                        }
                        .padding(.top, 12)
                        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
                    }
                    .padding(16)
                }
                .background { if !PaletteStore.isGlass { Theme.surface } }
                .navigationTitle("Move \(a.title)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .onAppear { cursor = current }
        }
    }

    private func dayButton(_ d: String, a: Assignment, current: String) -> some View {
        let on = d == current
        let n = store.visibleAssignments.filter { $0.plannedDate == d }.count
        return Button { move(a, to: d) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(d == Day.today ? "Today" : Day.format(d, "EEEE"))
                    .font(.system(size: 11, weight: .semibold)).tracking(1.1).textCase(.uppercase)
                    .foregroundStyle(on ? Theme.accentInk.opacity(0.8) : Theme.ink.opacity(0.55))
                HStack {
                    Text(Day.format(d, "MMMd")).displayFont(18, relativeTo: .headline)
                    Spacer()
                    if on { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)) }
                    else if n > 0 { Text("\(n)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.5)) }
                }
                .foregroundStyle(on ? Theme.accentInk : Theme.ink)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .modifier(ChipShape(on: on, tint: Theme.accent, shape: RoundedRectangle(cornerRadius: 16, style: .continuous)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func arrow(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                .frame(width: 44, height: 44)
                .modifier(ArrowShape())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }

    private func move(_ a: Assignment, to day: String) {
        if day != a.plannedDate {
            Task {
                if await store.update(a.id, ["scheduled_date": day]) { store.say("Planned for \(Day.pretty(day))") }
            }
        }
        dismiss()
    }
}

/// A round button's edge: Classic's hairline, or glass.
private struct ArrowShape: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), PaletteStore.isGlass { content.contentShape(Circle()).glassEffect(.regular.interactive(), in: Circle()) } else { content.overlay(Circle().strokeBorder(Theme.line)).contentShape(Circle()) }
    }
}
/// A wide glass button for adding something. Classic uses a dashed box.
struct GlassWide: ViewModifier {
    func body(content: Content) -> some View {
        let c = content.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(maxWidth: .infinity, minHeight: 48).contentShape(Capsule())
        if #available(iOS 26.0, *) { c.glassEffect(.regular.interactive(), in: Capsule()) } else { c }
    }
}
