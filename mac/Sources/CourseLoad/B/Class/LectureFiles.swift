import SwiftUI

/// The Files button on a lecture's page: what's kept with that lecture, and a way to add more.
struct LectureFilesButton: View {
    @Environment(Navigator.self) private var nav
    var classId: String, date: String
    @State private var open = false
    @State private var files: [Materials.File] = []
    @State private var problem: String?
    var body: some View {
        RoundButton("Files", "paperclip", help: files.isEmpty ? "Add files" : "This lecture's files") { open = true }
            .overlay(alignment: .topTrailing) {
                if !files.isEmpty { Text("\(files.count)").font(.system(size: 10, weight: .bold).monospacedDigit()).foregroundStyle(Ink.onAccent).padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17).background(Ink.accent, in: .capsule).offset(x: 4, y: -4).allowsHitTesting(false) }
            }
            .accessibilityValue(files.isEmpty ? "None" : "\(files.count)")
            .popover(isPresented: $open, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Files for this lecture").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink).padding(.bottom, 4)
                    if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
                    FileList(classId: classId, files: files) { f in open = false; nav.fileBeside = f }
                    DropSlot(hint: "Or drop them here") { Materials.choose(classId, date: date) }
                }
                .buttonStyle(ClearGlass()).padding(22).frame(width: 380).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
            }
            .task(id: classId + date) { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == classId { Task { await load() } } }
    }
    private func load() async { do { files = try await Materials.of(classId, date); problem = nil } catch { files = []; problem = error.localizedDescription } }
}

/// Files dropped anywhere on a lecture's page are kept with it.
struct TakesFiles: ViewModifier {
    var classId: String?, date: String?
    @State private var over = false
    func body(content: Content) -> some View {
        content
            .dropDestination(for: URL.self) { urls, _ in
                let files = urls.filter(\.isFileURL); guard !files.isEmpty else { return false }
                guard let classId else { Store.shared.say("Give this recording a class first, in Edit Details.", error: true); return false }
                Task { await Materials.add(classId, files, date: date) }; return true
            } isTargeted: { over = $0 }
            .modifier(DropGlow(on: over, words: "Add to this lecture"))
    }
}

/// The place to add a file, wherever files can be added: a row like the ones it adds to. Click it, or drop on it.
struct DropSlot: View {
    var title = "Add files"
    var hint = "Or drop them here"
    var symbol = "plus"
    var over = false
    var act: () -> Void
    @State private var hover = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        Button(action: act) {
            HStack(spacing: 12) {
                FileTile(symbol: over ? "arrow.down" : symbol, strong: hover || over)
                VStack(alignment: .leading, spacing: 2) {
                    Text(over ? "Let go to add" : title).font(.body.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1).truncationMode(.middle)
                    Text(hint).font(.callout).foregroundStyle(Ink.quiet).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 9).background(over ? Ink.accent.opacity(0.16) : Ink.ink.opacity(hover ? 0.09 : 0.05), in: shape).overlay { if over { shape.strokeBorder(Ink.accent, lineWidth: 2) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hover = $0 }.animation(.easeOut(duration: 0.12), value: hover).animation(.easeOut(duration: 0.15), value: over)
    }
}
/// A file's kind, as a small square.
struct FileTile: View {
    var symbol: String, strong = false
    var body: some View { Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(strong ? Ink.onAccent : Ink.accent).frame(width: 34, height: 34).background(Ink.accent.opacity(strong ? 1 : 0.13), in: .rect(cornerRadius: 9)) }
}
/// One file: click to open it, or use its menu.
struct FileRow<M: View>: View {
    var symbol: String, title: String, detail: String, open: () -> Void
    @ViewBuilder var menu: M
    var body: some View {
        HStack(spacing: 6) {
            Button(action: open) {
                HStack(spacing: 12) {
                    FileTile(symbol: symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.body.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1).truncationMode(.middle)
                        if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityHint("Opens it")
            Menu { menu } label: { Image(systemName: "ellipsis") }.menuStyle(.button).buttonStyle(QuietRound()).menuIndicator(.hidden).accessibilityLabel("Options for \(title)")
        }
        .padding(.horizontal, 11).padding(.vertical, 9).background(Ink.row, in: .rect(cornerRadius: 11)).modifier(Outline()).contextMenu { menu }
    }
}
/// Says a drop will land, over the whole page that takes it.
struct DropGlow: ViewModifier {
    var on: Bool, words: String
    func body(content: Content) -> some View {
        content.overlay {
            if on {
                RoundedRectangle(cornerRadius: 22).fill(Ink.accent.opacity(0.08)).strokeBorder(Ink.accent, lineWidth: 2.5).padding(10)
                    .overlay { Label(words, systemImage: "arrow.down.doc").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.ink).padding(.horizontal, 22).frame(height: 46).background(Ink.under, in: .capsule).glassEffect(.regular, in: .capsule) }
                    .allowsHitTesting(false).transition(.opacity)
            }
        }.animation(.easeOut(duration: 0.15), value: on)
    }
}

/// Class files as rows. `lecture` names the lecture a file is kept with, where that isn't already clear.
struct FileList: View {
    var classId: String, files: [Materials.File]
    var lecture: ((String) -> String)? = nil
    var open: (FileSpot) -> Void
    /// Where it's offered, shows the file on one side of its lecture.
    var beside: ((FileSpot, String) -> Void)? = nil
    @State private var renaming: Materials.File?
    @State private var name = ""
    @State private var removing: Materials.File?
    var body: some View {
        ForEach(files) { m in
            let detail = m.usable ? [m.kind_label, "\(m.words.formatted()) words"] : [m.kind_label, m.note.isEmpty ? "Guides can't read it" : m.note]
            FileRow(symbol: Materials.symbol(m.kind), title: m.title, detail: ((m.lecture_date.flatMap { lecture?($0) }.map { [$0] } ?? []) + detail).joined(separator: ", ")) { open(FileSpot(m, classId)) } menu: {
                    Button("Open") { open(FileSpot(m, classId)) }
                    if let beside, let d = m.lecture_date { Button("Open Beside Its Lecture") { beside(FileSpot(m, classId), d) } }
                    Button("Open in New Tab") { DesignSwitch.newWindow(.file(FileSpot(m, classId)), tab: true) }
                    Button("Open in Another App") { FileCache.openElsewhere(FileSpot(m, classId)) }
                    Button("Save a Copy…") { FileCache.save(FileSpot(m, classId)) }
                    Divider()
                    Button("Rename…") { name = m.title; renaming = m }
                    Menu("Kind") { ForEach(Materials.kinds, id: \.0) { k, t in Toggle(t, isOn: Binding(get: { m.kind == k }, set: { _ in Materials.change(classId, m, ["kind": k]) })) } }
                    if m.lecture_date != nil { Button("Take Off This Lecture") { Materials.change(classId, m, ["lecture_date": NSNull()]) } }
                    Divider()
                    Button("Delete…", role: .destructive) { removing = m }
                }
                .help(m.usable ? "Open \(m.title)" : m.note)
        }
        .alert("Rename file", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { m in
            TextField("Name", text: $name)
            Button("Rename") { if !name.trimmingCharacters(in: .whitespaces).isEmpty { Materials.change(classId, m, ["title": name]) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete \(removing?.title ?? "this file")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { m in
            Button("Delete", role: .destructive) { Materials.remove(classId, m) }
        } message: { _ in Text("Study guides lose it too. This can't be undone.") }
    }
}

/// A lecture nobody recorded: its notes and files, and a place to add a recording.
struct MissedLecture: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    @StateObject private var shelf = FileShelf()
    @ObservedObject private var hand = HandStore.shared
    /// Which notes show. Starts on the handwriting if that's all there is.
    @State private var byHand: Bool?
    /// Starts on the lecture's files if it has any.
    @State private var reading: Bool?
    var classId: String, date: String

    var body: some View {
        let k = store.klass(classId), number = k.flatMap { c in Lectures.dates(c, store.terms.first { $0.name == c.term }).first { $0.date == date }?.number }
        let title = number.map { "Lecture \($0)" } ?? "Lecture", today = date == Day.today, ahead = date > Day.today
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.system(size: 34, weight: .bold)).tracking(-0.5).foregroundStyle(Ink.ink).accessibilityAddTraits(.isHeader)
                    Text([k?.name ?? "Class", Day.format(date, "EEEEMMMMd")].joined(separator: ", ") + ".").font(.title3).foregroundStyle(Ink.quiet)
                }
                Spacer()
                LectureFilesButton(classId: classId, date: date)
                RoundMenu(name: "Lecture options") {
                    Button("Upload Audio…") { upload() }
                    Button("Go to \(k?.name ?? "the Class")") { nav.go(class: classId, .lectures) }
                    Button("Open in New Tab") { DesignSwitch.newWindow(.missed(classId, date), tab: true) }
                }
            }
            HStack(spacing: 14) {
                half {
                    let file = reading ?? !shelf.lecture.isEmpty
                    GlassMenu(label: file ? "File" : "Recording", size: 16, weight: .bold, items: [.init(id: "r", title: "Recording", symbol: "waveform", on: !file), .init(id: "f", title: "File", symbol: "doc", on: file)]) { reading = $0 == "f" }.help("Choose what's on this side").frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .trailing) { if file { FilePick(shelf: shelf).padding(.leading, 100) } }.padding(.leading, -10).padding(.trailing, -4).padding(.vertical, -7)
                } _: {
                  if reading ?? !shelf.lecture.isEmpty { FileSide(shelf: shelf) } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(ahead ? "This lecture hasn't happened yet." : today ? "Not recorded yet." : "Not recorded.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                        if !ahead {
                            HStack {
                                if today { Button { nav.recordClass = classId; nav.recording = true } label: { MainLabel("Record…") }.buttonStyle(.glassProminent).disabled(recorder.state != .idle) }
                                Button("Upload Audio…") { upload() }
                            }.controlSize(.large)
                        }
                    }
                    .frame(maxWidth: 460, alignment: .leading).padding(.horizontal, 24)
                  }
                }
                let typed = notes.lecture(classId, date), page = hand.lecture(classId, date).flatMap { $0.blank ? nil : $0 }, drawn = page != nil && (byHand ?? (typed?.written != true))
                half {
                    if page == nil { Text("Your notes").font(.system(size: 16, weight: .bold)).foregroundStyle(Ink.ink).accessibilityAddTraits(.isHeader) } else {
                        GlassMenu(label: drawn ? "Handwriting" : "Your notes", size: 16, weight: .bold, items: [.init(id: "t", title: "Your notes", symbol: "note.text", on: !drawn), .init(id: "h", title: "Handwriting", symbol: "pencil.and.scribble", on: drawn)]) { byHand = $0 == "h" }.help("Choose what's on this side").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, -10).padding(.vertical, -7)
                    }
                } _: {
                    if drawn { HandSide(classId: classId, date: date) } else if let n = notes.lecture(classId, date) { NotePane(id: n.id, bare: true) } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("No notes yet.").foregroundStyle(Ink.quiet)
                            Button("Start Notes") { Task { do { _ = try await notes.openLecture(classId, date) } catch { store.say(error.localizedDescription, error: true) } } }.controlSize(.large)
                        }.padding(.horizontal, 24)
                    }
                }
            }
        }
        .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24)
        .modifier(TakesFiles(classId: classId, date: date))
        .onAppear { nav.heading = title }
        .task { async let h: Void = hand.refresh(); await notes.refresh(); await h }.task(id: classId + date) { await shelf.load(classId, date) }
        .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == classId { Task { await shelf.load(classId, date) } } }
        .onChange(of: nav.fileBeside, initial: true) { if let f = $1 { nav.fileBeside = nil; reading = true; Task { await shelf.load(classId, date); shelf.show(f) } } }
        // Once it has a recording, this is that recording's page.
        .onChange(of: recorder.state) { if $1 == .idle, date == Day.today { nav.lecture(classId, date) } }
    }
    private func upload() { nav.uploadFor = (classId, date); nav.uploading = true }
    private func half<H: View, C: View>(@ViewBuilder _ head: () -> H, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            head().frame(height: 22).padding(.horizontal, 24).padding(.top, 21).padding(.bottom, 21)
            c().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Ink.page, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }.clipShape(.rect(cornerRadius: 18))
    }
}
