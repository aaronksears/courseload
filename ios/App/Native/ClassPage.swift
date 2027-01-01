import SwiftUI
import UniformTypeIdentifiers

// One class (the web's touch/TouchClass.jsx): its details, buttons to add or
// import work, its assignments (to do, done, or a month calendar) and every
// lecture this term with its recording and your notes (ClassLectures.jsx). The month view
// is Home's MonthCalendar.

struct ClassPage: View {
    var id: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var view = "open"
    @State private var editing = false
    @State private var adding = false
    @State private var deleting = false
    @State private var importing = false
    @State private var importBusy = false
    @State private var importMsg: (ok: Bool, text: String)?

    private static let dayLabels = ["Su": "Sun", "M": "Mon", "Tu": "Tue", "W": "Wed", "Th": "Thu", "F": "Fri", "Sa": "Sat"]

    var body: some View {
        Group {
            if let klass = store.klass(id) {
                page(klass)
            } else {
                ScrollView {
                    EmptyStateView(symbol: "questionmark.circle", title: "Class not found",
                                   message: "It may have been deleted.").card().padding(16)
                }
            }
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .paperBar()
        .onAppear { router.classOnScreen = id }
        .onDisappear { if router.classOnScreen == id { router.classOnScreen = nil } }
    }

    private var mine: [Assignment] {
        store.assignments.filter { $0.class_id == id }.sorted {
            $0.due_date != $1.due_date ? $0.due_date < $1.due_date : ($0.due_time ?? "99") < ($1.due_time ?? "99")
        }
    }

    private func page(_ klass: ClassInfo) -> some View {
        let all = mine
        let list = all.filter { view == "done" ? $0.isDone : !$0.isDone }
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.card) {
                header(klass)

                HStack(spacing: 8) {
                    Button { adding = true } label: { Label("Assignment", systemImage: "plus") }
                        .buttonStyle(.primary(fullWidth: true))
                    Button { importing = true } label: {
                        Label(importBusy ? "Importing…" : "Import file", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                    .disabled(importBusy)
                }
                if let m = importMsg {
                    Label(m.text, systemImage: m.ok ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(m.ok ? Theme.success : Theme.danger)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background((m.ok ? Theme.success : Theme.danger).opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                VStack(alignment: .leading, spacing: Space.heading) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Assignments").displayFont(24, relativeTo: .title2).foregroundStyle(Theme.ink)
                        Text("(\(all.count))").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    PillSegmented(selection: $view, options: [("open", "To do"), ("done", "Done"), ("calendar", "Calendar")])
                    if view == "calendar" {
                        MonthCalendar(assignments: all)
                    } else if list.isEmpty {
                        Text(view == "done" ? "Nothing finished yet." : "Nothing to do here.")
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                            .frame(maxWidth: .infinity).padding(.vertical, 40)
                            .card(padding: 0)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(list) { a in
                                AssignmentRow(data: store.row(a),
                                              onStatus: { s in Task { await store.setStatus(a.id, s) } },
                                              onOpen: { router.openAssignment(a.id) })
                                    .contextMenu { AssignmentMenu(assignment: a) }
                            }
                        }
                    }
                }
                .padding(.top, Space.section - Space.card)

                VStack(alignment: .leading, spacing: Space.card) {
                    LectureScheduleCard(klass: klass)
                    OtherNotesCard(klass: klass)
                }
                .padding(.top, Space.section - Space.card)
                .task(id: klass.id) { async let h: Void = HandStore.shared.refresh(); await NoteStore.shared.refresh(); await h }

                ClassTopicsSection(klass: klass)
                    .id("topics")

                ClassStudySection(klass: klass)
            }
            .pageInsets()
            .padding(.bottom, 32)
        }
        .sheet(isPresented: $editing) {
            ClassFormSheet(initial: klass, onDelete: {
                editing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { deleting = true }
            })
        }
        .sheet(isPresented: $adding) { AssignmentFormSheet(defaultClassId: klass.id) }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .xml, .plainText]) { result in
            if case .success(let url) = result { Task { await importFile(url) } }
        }
        .confirmationDialog("Delete \(klass.name)?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete the class", role: .destructive) {
                Task {
                    if await store.deleteClass(klass.id) {
                        store.say("Deleted \(klass.name)")
                        dismiss()
                    }
                }
            }
        } message: {
            Text("This deletes the class and all \(all.count) of its assignments. It can't be undone.")
        }
    }

    private func header(_ klass: ClassInfo) -> some View {
        let color = Color(hex: klass.color)
        let days = (klass.meeting_days ?? "").split(separator: ",").map { Self.dayLabels[String($0)] ?? String($0) }
        let place = [klass.location, klass.room.flatMap { $0.isEmpty ? nil : "Rm \($0)" }].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
        var when = days.joined(separator: "/")
        if let s = Day.time(klass.start_time) {
            when += (when.isEmpty ? "" : " · ") + s + (Day.time(klass.end_time).map { " to \($0)" } ?? "")
        }
        let site = siteHref(klass.site_url)
        let number = [klass.class_number, klass.section.flatMap { $0.isEmpty ? nil : "· Sec \($0)" }].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(color).frame(height: PaletteStore.isGlass ? 0 : 8)
            VStack(alignment: .leading, spacing: Space.subtitle) {
                VStack(alignment: .leading, spacing: Space.eyebrow) {
                    if !number.isEmpty { Eyebrow(number, color: color) }
                    Text(klass.name).displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                FlowRow(spacing: 14, lineSpacing: 6) {
                    if let p = klass.professor, !p.isEmpty { meta("person", p) }
                    if !place.isEmpty { meta("mappin", place) }
                    if !when.isEmpty { meta("clock", when) }
                    if let c = klass.credits, !c.isEmpty { meta("number", "\(c) credits") }
                    if let t = klass.term, !t.isEmpty { Text(t).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)) }
                }
                if let n = klass.notes, !n.isEmpty {
                    Text(n).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                }
                if klass.archived == true {
                    Text("Archived")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5))
                }
                HStack(spacing: 8) {
                    if let site {
                        Button { openURL(site) } label: { Label("Site", systemImage: "globe").lineLimit(1) }
                            .buttonStyle(.ghost(fullWidth: true))
                    }
                    Button {
                        var c = klass
                        c.archived = !(klass.archived ?? false)
                        Task {
                            if await store.updateClass(c) {
                                store.say(c.archived == true ? "Archived \(klass.name)" : "Unarchived \(klass.name)")
                            }
                        }
                    } label: {
                        Label(klass.archived == true ? "Unarchive" : "Archive", systemImage: klass.archived == true ? "archivebox.fill" : "archivebox")
                            .lineLimit(1)
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil").lineLimit(1) }
                        .buttonStyle(.ghost(fullWidth: true))
                }
                .padding(.top, Space.actions - Space.subtitle)
            }
            .padding(20)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .card(padding: 0)
    }

    private func meta(_ symbol: String, _ text: String) -> some View {
        Label(text, systemImage: symbol)
            .labelStyle(TightLabel())
            .font(.subheadline)
            .foregroundStyle(Theme.ink.opacity(0.6))
    }

    private func importFile(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            importMsg = (false, "Couldn't read that file.")
            return
        }
        importBusy = true
        importMsg = nil
        switch await store.importFile(classId: id, filename: url.lastPathComponent, data: data) {
        case .success(let r):
            let created = r["created"] as? Int ?? 0
            let dupes = r["duplicates_skipped"] as? Int ?? 0
            let errors = r["errors"] as? [String] ?? []
            var text = "Imported \(created) assignment\(created == 1 ? "" : "s")."
            if dupes > 0 { text += " \(dupes) already existed." }
            if !errors.isEmpty { text += " \(errors.count) row(s) skipped: " + errors.joined(separator: " ") }
            importMsg = (true, text)
        case .failure(let e):
            let msg = (e as? LocalizedError)?.errorDescription ?? ""
            importMsg = (false, msg.isEmpty ? "Import failed. Check the file format." : msg)
        }
        importBusy = false
    }
}

// MARK: lectures

/// Every meeting of a class this term, with its recording and your notes (LectureSchedule.jsx).
struct LectureScheduleCard: View {
    var klass: ClassInfo
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @State private var recordings: [ClassRecording]?
    @State private var editingTerm: TermEditorTarget?

    private var term: TermInfo? { store.terms.first { $0.name == klass.term } }

    var body: some View {
        let today = Day.today
        let rows = recordings.map { Lectures.schedule(klass, term, $0, today: today, notes: notes.inClass(klass.id), drawn: hand.drawn(klass.id)) }
        let scheduled = (rows ?? []).filter { $0.number != nil }
        let past = scheduled.filter { $0.date <= today }
        let recorded = past.filter { $0.state == .recorded }.count
        let noted = scheduled.filter { written($0.note) || $0.drawn }.count
        let noDates = term?.start_date == nil || term?.end_date == nil
        let nowIndex = rows?.firstIndex { $0.date >= today }
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Lectures", symbol: "calendar")
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    if !scheduled.isEmpty {
                        Text("\(recorded) of \(past.count) recorded\(noted > 0 ? " · \(noted) with notes" : "")")
                    }
                    if let i = nowIndex, i > 3, let r = rows?[i] {
                        Button("Jump to today") { withAnimation { proxy.scrollTo(r.id, anchor: .center) } }
                            .fontWeight(.semibold).foregroundStyle(Theme.accent)
                    }
                }
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))

                if rows == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
                } else if noDates {
                    if let name = klass.term, !name.isEmpty {
                        (Text("**\(name)** needs its dates."))
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                        Button("Set the term's dates") { editingTerm = .term(name) }
                            .buttonStyle(.ghost)
                    } else {
                        Text("This class needs a term with dates.")
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                    }
                } else if (klass.meeting_days ?? "").isEmpty {
                    Text("This class needs meeting days.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                }

                if let rows, !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                            line(row, next: i == nowIndex)
                            if i < rows.count - 1 { Divider().overlay(Theme.line.opacity(0.7)) }
                        }
                    }
                } else if rows != nil && !noDates && !(klass.meeting_days ?? "").isEmpty {
                    Text("No lectures in this term's dates.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                }
            }
            .card(padding: 20)
        }
        .task(id: klass.id) { recordings = await store.recordings(classId: klass.id) ?? [] }
        .refreshable { recordings = await store.recordings(classId: klass.id) ?? recordings }
        .sheet(item: $editingTerm) { TermEditorSheet(target: $0) }
    }

    private func written(_ n: NoteItem?) -> Bool {
        guard let n else { return false }
        return n.written || !notes.text(n.id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// One class meeting: its recordings, then its note. The date shows once.
    private func line(_ row: Lectures.Row, next: Bool) -> some View {
        let recs = row.recordings.sorted { ($0.duration_sec ?? 0) > ($1.duration_sec ?? 0) }
        return HStack(alignment: .top, spacing: 10) {
            Text(Day.format(row.date, "EEEMMMd"))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
                .foregroundStyle(Theme.ink.opacity(row.state == .upcoming ? 0.6 : 1))
                .frame(width: 92, alignment: .leading)
                .padding(.top, 12)
            VStack(alignment: .leading, spacing: 0) {
                if recs.isEmpty {
                    Button { router.push(MissedLectureRoute(classId: klass.id, date: row.date, number: row.number)) } label: { heading(row, nil) }
                        .accessibilityElement(children: .combine)
                }
                ForEach(recs) { rec in
                    Button { router.push(LectureRoute(id: rec.id)) } label: { heading(row, rec) }
                }
                if let n = row.note, written(n) {
                    Button { router.push(NativeRoute.note(n.id)) } label: {
                        noteLabel(n.preview.isEmpty ? "Notes" : n.preview, Theme.accent, Theme.ink.opacity(0.65))
                    }
                    .accessibilityLabel("Notes: \(n.preview)")
                }
                if row.drawn, let p = hand.lecture(klass.id, row.date) {
                    Button { router.push(NativeRoute.hand(p.id)) } label: { noteLabel(p.text.split(separator: "\n").first.map(String.init) ?? "Handwriting", Theme.accent, Theme.ink.opacity(0.65), "pencil.and.scribble") }.accessibilityLabel("Handwriting")
                } else if !written(row.note), !notes.unsupported, notes.loaded, row.date <= Day.today || next {
                    Button { write(row.date) } label: { noteLabel("Add notes", Theme.ink.opacity(0.45), Theme.ink.opacity(0.5)).fontWeight(.semibold) }
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .background(row.state == .today ? Theme.accent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .id(row.id)
    }

    private func noteLabel(_ text: String, _ icon: Color, _ color: Color, _ symbol: String = "square.and.pencil") -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(icon)
            Text(text).font(.subheadline).foregroundStyle(color).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.bottom, 6)
        .frame(minHeight: 36)
        .contentShape(Rectangle())
    }

    private func write(_ date: String) {
        Task {
            do { router.push(NativeRoute.note(try await notes.openLecture(klass.id, date))) } catch { store.say(error.localizedDescription, error: true) }
        }
    }

    private func heading(_ row: Lectures.Row, _ rec: ClassRecording?) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if let rec {
                    Text(rec.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    let extra = [(rec.duration_sec ?? 0) > 0 ? Clock.format(rec.duration_sec ?? 0) : nil,
                                 (rec.topics ?? []).isEmpty ? nil : (rec.topics ?? []).prefix(3).joined(separator: ", ")]
                        .compactMap { $0 }.joined(separator: " · ")
                    if !extra.isEmpty { Text(extra).font(.caption).foregroundStyle(Theme.ink.opacity(0.45)).lineLimit(1) }
                } else {
                    Text(row.number.map { "Lecture \($0)" } ?? "Not on the schedule").font(.subheadline.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(Theme.ink.opacity(written(row.note) ? 1 : row.state == .upcoming ? 0.5 : 0.75))
                }
            }
            Spacer(minLength: 4)
            if let rec {
                statusPill(rec.status)
            } else if row.state == .missed {
                Text("Not recorded").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.45))
            } else if row.state == .today {
                Text("Today").font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func statusPill(_ status: String) -> some View {
        let tone: Color? = ["transcribed": Theme.success, "failed": Theme.danger, "transcribing": Theme.accent][status]
        return HStack(spacing: 4) {
            Text(ClassRecording.statusLabels[status] ?? status)
            if status == "transcribed" { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(tone ?? Theme.ink.opacity(0.6))
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background((tone ?? Theme.ink).opacity(tone == nil ? 0.1 : 0.15), in: Capsule())
    }
}

/// A recording's page, pushed from a class page, the recordings list or search.
struct LectureRoute: Hashable {
    var id: String
    var at: Double? = nil
}

// MARK: class form

/// Add or edit a class (ClassFormModal.jsx).
struct ClassFormSheet: View {
    var initial: ClassInfo?
    var onDelete: (() -> Void)?
    var onSaved: ((ClassInfo) -> Void)?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var f = Form()
    @State private var newTerm = false
    @State private var showInstructions = false
    @State private var error: String?
    @State private var saving = false
    @State private var loaded = false

    struct Form {
        var name = "", class_number = "", section = "", professor = "", location = "", room = ""
        var meetingDays: [String] = []
        var start: Date?, end: Date?
        var term = "", credits = "", notes = "", site = "", nicknames = "", instructions = ""
        var color = classColorChoices[0]
        var icon = "", iconColor = ""
    }

    private static let dayOptions = ["Su", "M", "Tu", "W", "Th", "F", "Sa"]

    private var termNames: [String] {
        Array(Set(store.terms.map(\.name) + store.termNames + [initial?.term ?? ""]).filter { !$0.isEmpty })
            .sorted { termSortKey($0) != termSortKey($1) ? termSortKey($0) > termSortKey($1) : $0 < $1 }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    InputField(label: "Class name", text: $f.name, prompt: "Organic Chemistry II")
                    HStack(spacing: 12) {
                        InputField(label: "Class number", text: $f.class_number, prompt: "CHEM 202")
                        InputField(label: "Section", text: $f.section, prompt: "003")
                    }
                    InputField(label: "Professor", text: $f.professor, prompt: "Dr. Alvarez")
                    termField
                    HStack(spacing: 12) {
                        InputField(label: "Building / location", text: $f.location, prompt: "Chemistry Hall")
                        InputField(label: "Room #", text: $f.room, prompt: "204").frame(maxWidth: 120)
                    }
                    HStack(spacing: 12) {
                        timeField("Start time", $f.start)
                        timeField("End time", $f.end)
                    }
                    InputField(label: "Credits", text: $f.credits, prompt: "4")
                        .keyboardType(.numbersAndPunctuation)

                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Meeting days")
                        HStack(spacing: 6) {
                            ForEach(Self.dayOptions, id: \.self) { d in
                                let on = f.meetingDays.contains(d)
                                Button {
                                    if on { f.meetingDays.removeAll { $0 == d } } else { f.meetingDays.append(d) }
                                } label: {
                                    Text(d).font(.caption.weight(.semibold))
                                        .foregroundStyle(on ? Theme.accentInk : Theme.ink.opacity(0.65))
                                        .frame(width: 42, height: 42)
                                        .modifier(ChipShape(on: on, tint: Theme.accent, shape: Circle()))
                                }
                                .buttonStyle(PressableStyle(scale: 0.92))
                                .accessibilityLabel(Calendar.current.weekdaySymbols[Self.dayOptions.firstIndex(of: d)!])
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Color")
                        FlowRow(spacing: 8, lineSpacing: 8) {
                            ForEach(classColorChoices, id: \.self) { c in swatch(c) }
                            if #available(iOS 26.0, *), PaletteStore.isGlass { SoftSwatch(name: "Another class color", hex: $f.color, on: !classColorChoices.contains { $0.uppercased() == f.color.uppercased() }) } else { ColorPicker(selection: Binding(
                                get: { Color(hex: f.color) },
                                set: { f.color = $0.hexString ?? f.color }
                            ), supportsOpacity: false) { EmptyView() }
                                .labelsHidden()
                                .frame(width: 36, height: 36)
                                .accessibilityLabel("Custom class color") }
                        }
                    }

                    if #available(iOS 26.0, *), PaletteStore.isGlass { IconField(klass: look) }

                    InputField(label: "Nicknames (for quick add, comma-separated)", text: $f.nicknames, prompt: "orgo, ochem")
                        .autocorrectionDisabled()
                    InputField(label: "Course site", text: $f.site, prompt: "https://canvas.school.edu/courses/1234")
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    InputField(label: "Notes", text: $f.notes, prompt: "Textbook, office hours, syllabus links…", axis: .vertical)

                    DisclosureGroup(isExpanded: $showInstructions) {
                        InputField(label: "", text: $f.instructions,
                                   prompt: "Your usual instructions",
                                   axis: .vertical)
                            .font(.footnote.monospaced())
                    } label: {
                        Text("Lecture summary instructions").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                    .tint(Theme.ink.opacity(0.6))

                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger)
                    }

                    if initial != nil, let onDelete {
                        Button(role: .destructive, action: onDelete) { Label("Delete class", systemImage: "trash") }
                            .buttonStyle(.danger(fullWidth: true))
                            .padding(.top, 8)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.surface)
            .navigationTitle(initial == nil ? "Add a class" : "Edit class")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : initial == nil ? "Create" : "Save") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(saving)
                }
            }
        }
        .presentationBackground(Theme.surface)
        .onAppear(perform: load)
    }

    /// The class as it would look, for choosing its icon.
    private var look: Binding<ClassInfo> {
        Binding(get: {
            var c = initial ?? ClassInfo(id: "", name: "")
            c.name = f.name; c.class_number = f.class_number; c.nicknames = f.nicknames; c.color = f.color; c.icon = f.icon; c.icon_color = f.iconColor
            return c
        }, set: { f.icon = $0.icon ?? ""; f.iconColor = $0.icon_color ?? "" })
    }

    private var termField: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Term")
            if newTerm || termNames.isEmpty {
                TextField("", text: $f.term, prompt: Text("Fall 2026").foregroundStyle(Theme.ink.opacity(0.35)))
                    .modifier(InputFieldStyle(focused: false))
            } else {
                Menu {
                    Button("No term") { f.term = "" }
                    ForEach(termNames, id: \.self) { t in Button(t) { f.term = t } }
                    Divider()
                    Button("New term…") { f.term = ""; newTerm = true }
                } label: {
                    HStack {
                        Text(f.term.isEmpty ? "No term" : f.term).foregroundStyle(Theme.ink.opacity(f.term.isEmpty ? 0.5 : 1))
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                    }
                    .modifier(InputFieldStyle(focused: false))
                }
            }
        }
    }

    private func timeField(_ label: String, _ value: Binding<Date?>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            HStack {
                if let v = value.wrappedValue {
                    DatePicker(label, selection: Binding(get: { v }, set: { value.wrappedValue = $0 }), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Spacer(minLength: 0)
                    Button { value.wrappedValue = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.ink.opacity(0.35)) }
                        .accessibilityLabel("Clear \(label.lowercased())")
                } else {
                    Button("Set") { value.wrappedValue = QuickAddSheet.timeDate(label == "Start time" ? "09:00" : "10:15") }
                        .foregroundStyle(Theme.accent)
                    Spacer()
                }
            }
            .modifier(InputFieldStyle(focused: false))
        }
    }

    private func swatch(_ c: String) -> some View {
        let on = f.color.uppercased() == c.uppercased()
        return Button { f.color = c } label: {
            Circle().fill(Color(hex: c)).frame(width: 32, height: 32)
                .padding(3)
                .overlay(Circle().strokeBorder(on ? Color(hex: c) : .clear, lineWidth: 2))
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel("Class color \(c)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let c = initial else {
            f.color = classColorChoices.randomElement() ?? classColorChoices[0]
            return
        }
        f.name = c.name
        f.class_number = c.class_number ?? ""; f.section = c.section ?? ""; f.professor = c.professor ?? ""
        f.location = c.location ?? ""; f.room = c.room ?? ""
        f.meetingDays = Lectures.weekdays(c.meeting_days).map { Self.dayOptions[$0] } // "M,W,F" or "MWF"
        f.start = c.start_time.flatMap { $0.isEmpty ? nil : QuickAddSheet.timeDate($0) }
        f.end = c.end_time.flatMap { $0.isEmpty ? nil : QuickAddSheet.timeDate($0) }
        f.term = c.term ?? ""; f.credits = c.credits ?? ""; f.notes = c.notes ?? ""
        f.site = c.site_url ?? ""; f.nicknames = c.nicknames ?? ""; f.instructions = c.summary_instructions ?? ""
        f.color = c.color ?? classColorChoices[0]
        f.icon = c.icon ?? ""; f.iconColor = c.icon_color ?? ""
        showInstructions = !f.instructions.isEmpty
    }

    private func save() async {
        let name = f.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { error = "Give the class a name."; return }
        let siteText = f.site.trimmingCharacters(in: .whitespaces)
        let site = siteHref(siteText)
        if !siteText.isEmpty && site == nil { error = "That course site doesn't look like a web address."; return }
        error = nil
        saving = true
        defer { saving = false }
        // Keep the days in week order, like the web's toggles produce.
        let days = Self.dayOptions.filter { f.meetingDays.contains($0) }.joined(separator: ",")
        var c = initial ?? ClassInfo(id: "", name: name)
        c.name = name
        c.class_number = f.class_number; c.section = f.section; c.professor = f.professor
        c.location = f.location; c.room = f.room; c.meeting_days = days
        c.start_time = f.start.map { QuickAddSheet.hhmm.string(from: $0) } ?? ""
        c.end_time = f.end.map { QuickAddSheet.hhmm.string(from: $0) } ?? ""
        c.term = f.term.trimmingCharacters(in: .whitespaces); c.credits = f.credits; c.notes = f.notes
        c.site_url = site?.absoluteString ?? ""; c.nicknames = f.nicknames; c.summary_instructions = f.instructions
        c.color = f.color
        // Only the Liquid Glass style has these, so in Classic they stay as they were.
        if PaletteStore.isGlass { c.icon = f.icon; c.icon_color = f.iconColor }
        if initial != nil {
            if await store.updateClass(c) {
                if PaletteStore.isGlass, let now = store.klass(c.id), (now.icon ?? "") != f.icon || (now.icon_color ?? "") != f.iconColor {
                    store.say("Class saved. Update the server to choose its icon.", error: true)
                }
                onSaved?(c); dismiss()
            }
        } else {
            var body = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(c))) as? [String: Any] ?? [:]
            body.removeValue(forKey: "id")
            body.removeValue(forKey: "archived")
            body = body.mapValues { $0 is NSNull ? "" : $0 }
            if let made = await store.createClass(body) { onSaved?(made); dismiss() }
        }
    }
}

extension Color {
    /// "#RRGGBB" for this color, for saving a picked class color.
    var hexString: String? {
        guard let c = UIColor(self).cgColor.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let comps = c.components, comps.count >= 3 else { return nil }
        func h(_ v: CGFloat) -> String { String(format: "%02X", Int((max(0, min(1, v)) * 255).rounded())) }
        return "#" + h(comps[0]) + h(comps[1]) + h(comps[2])
    }
}
