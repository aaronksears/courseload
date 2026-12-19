import SwiftUI

// An assignment's details sheet (touch/TouchQuickView.jsx), its full page
// (touch/TouchAssignment.jsx), the delete choices and the edit form
// (components/AssignmentFormModal.jsx).

// MARK: header

/// Class, type chip and countdown above the title.
struct AssignmentChips: View {
    var assignment: Assignment
    var klass: ClassInfo?
    var classTappable = false
    @EnvironmentObject var router: Router
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let kind = assignment.kind
        FlowRow(spacing: 8, lineSpacing: 6) {
            if let klass {
                let name = HStack(spacing: 6) {
                    Circle().fill(Color(hex: klass.color)).frame(width: 10, height: 10)
                    Text(klass.name).font(.system(size: 11, weight: .semibold)).tracking(0.9).textCase(.uppercase)
                        .foregroundStyle(Theme.ink.opacity(0.68))
                }
                .frame(minHeight: 24)
                if classTappable {
                    Button { router.push(NativeRoute.klass(klass.id)) } label: { name }.buttonStyle(.plain)
                } else {
                    name
                }
            }
            Label(kind.label, systemImage: kind.symbol)
                .labelStyle(TightLabel())
                .font(.system(size: 11, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(kind.tint(scheme))
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(kind.tint(scheme).opacity(scheme == .dark ? 0.2 : 0.13), in: Capsule())
            if let c = Store.countdown(assignment) { CountdownPill(countdown: c, long: true) }
        }
    }
}

/// Due, time, planned day, points, minutes and series position.
struct AssignmentMeta: View {
    var assignment: Assignment
    var full = false
    @EnvironmentObject var store: Store

    var body: some View {
        let a = assignment
        FlowRow(spacing: 16, lineSpacing: 6) {
            Label("Due \(Day.pretty(a.due_date))", systemImage: "calendar")
            if let t = Day.time(a.due_time) { Label(t, systemImage: "clock") }
            if full {
                if a.plannedDate != a.due_date { Label("Planned \(Day.pretty(a.plannedDate))", systemImage: "star") }
                if let p = a.points, !p.isEmpty { Label("\(p) pts", systemImage: "rosette") }
                if let m = a.estimated_minutes, m > 0 { Label("\(m) min", systemImage: "timer") }
                if let sid = a.series_id {
                    let series = store.assignments.filter { $0.series_id == sid }.sorted { $0.due_date < $1.due_date }
                    if series.count > 1, let i = series.firstIndex(where: { $0.id == a.id }) {
                        Label("\(i + 1) of \(series.count) in a series", systemImage: "repeat")
                    }
                }
            }
        }
        .labelStyle(TightLabel())
        .font(.subheadline)
        .foregroundStyle(Theme.ink.opacity(0.65))
    }
}

// MARK: quick view

/// The details sheet a row opens: status, progress, checklist, description and
/// files, with a way to the full page.
struct AssignmentQuickView: View {
    var id: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var moving = false

    var body: some View {
        Group {
            if let a = store.assignment(id) {
                content(a)
            } else {
                EmptyStateView(symbol: "questionmark.circle", title: "It's gone", message: "This assignment was deleted.")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.surface)
        .presentationCornerRadius(28)
    }

    private func content(_ a: Assignment) -> some View {
        let klass = store.klass(a.class_id)
        let link = siteHref(a.external_url)
        let course = siteHref(klass?.site_url)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        AssignmentChips(assignment: a, klass: klass)
                        Spacer(minLength: 8)
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.ink.opacity(0.55))
                                .frame(width: 44, height: 44).contentShape(Circle())
                        }
                        .buttonStyle(PressableStyle(scale: 0.9))
                        .padding(.vertical, -10).padding(.trailing, -10)
                        .accessibilityLabel("Close")
                    }
                    Text(a.title).displayFont(26, relativeTo: .title).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    AssignmentMeta(assignment: a)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    Button { moving = true } label: {
                        Label(a.plannedDate == a.due_date ? "Plan a day" : "Planned \(Day.pretty(a.plannedDate))",
                              systemImage: "calendar.badge.clock").lineLimit(1)
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                    Button {
                        router.push(NativeRoute.assignment(a.id))
                        // Opened over search: close that too, to show the page.
                        if router.sheet != nil { router.sheet = nil } else { dismiss() }
                    } label: { Label("Full page", systemImage: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(.ghost(fullWidth: true))
                }
                if let url = link ?? course {
                    Button { openURL(url) } label: {
                        Label(link != nil ? "Open on the course site" : "\(klass?.name ?? "Course") site",
                              systemImage: link != nil ? "arrow.up.right" : "safari").lineLimit(1)
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                    .padding(.top, -12)
                }

                VStack(spacing: 16) {
                    StatusPicker(status: statusBinding(a))
                    ProgressControl(assignment: a)
                }
                .padding(14)
                .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line))

                section("Checklist") { ChecklistView(assignment: a, compact: true) }
                section("Description") { DescriptionView(assignment: a, compact: true) }
                section("Files") { FilesView(assignmentId: a.id, compact: true) }
            }
            .sheetInsets()
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $moving) {
            MoveSheet(assignmentId: a.id)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.surface)
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel(title)
            content()
        }
    }

    private func statusBinding(_ a: Assignment) -> Binding<WorkStatus> {
        Binding(get: { store.assignment(a.id)?.workStatus ?? a.workStatus },
                set: { s in Task { await store.setStatus(a.id, s) } })
    }
}

// MARK: full page

struct AssignmentPage: View {
    var id: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var editing = false
    @State private var deleting = false
    @State private var moving = false

    private static let sourceLabel = ["canvas": "Canvas", "learning_suite": "Learning Suite"]

    var body: some View {
        Group {
            if let a = store.assignment(id), let klass = store.klass(a.class_id) {
                page(a, klass)
            } else {
                ScrollView {
                    EmptyStateView(symbol: "questionmark.circle", title: "Assignment not found",
                                   message: "It may have been deleted.").card().padding(16)
                }
            }
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.paper, for: .navigationBar)
    }

    private func page(_ a: Assignment, _ klass: ClassInfo) -> some View {
        let studyFor = a.study_for_id.flatMap { store.assignment($0) }
        return ScrollView {
            VStack(alignment: .leading, spacing: Space.card) {
                // Header card with the class color along the top.
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Color(hex: klass.color)).frame(height: 8)
                    VStack(alignment: .leading, spacing: 8) {
                        AssignmentChips(assignment: a, klass: klass, classTappable: true)
                        Text(a.title).displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        AssignmentMeta(assignment: a, full: true)
                        if let s = studyFor {
                            Button { router.push(NativeRoute.assignment(s.id)) } label: {
                                Text("Part of the study plan for \(s.title)").font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.accent).multilineTextAlignment(.leading)
                                    .frame(minHeight: 40)
                            }
                            .buttonStyle(.plain)
                        }
                        HStack(spacing: 8) {
                            Button { moving = true } label: { Label("Plan a day", systemImage: "calendar.badge.clock") }
                                .buttonStyle(.ghost(fullWidth: true))
                            if let url = siteHref(a.external_url) {
                                Button { openURL(url) } label: {
                                    Label(Self.sourceLabel[a.external_source ?? ""] ?? "Source", systemImage: "arrow.up.right").lineLimit(1)
                                }
                                .buttonStyle(.ghost(fullWidth: true))
                            } else {
                                Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                                    .buttonStyle(.ghost(fullWidth: true))
                            }
                        }
                        .padding(.top, Space.actions - 8)
                    }
                    .padding(20)
                }
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .card(padding: 0)

                VStack(alignment: .leading, spacing: 16) {
                    CardTitle(text: "Status & progress")
                    StatusPicker(status: Binding(get: { store.assignment(a.id)?.workStatus ?? .notStarted },
                                                 set: { s in Task { await store.setStatus(a.id, s) } }))
                    ProgressControl(assignment: a)
                }
                .card(padding: 20)

                if a.kind == .exam || a.kind == .quiz {
                    StudyPlanCard(exam: a)
                    StudyGuideCard(exam: a)
                }

                LectureLinksCard(assignment: a)

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "Checklist")
                    ChecklistView(assignment: a)
                }
                .card(padding: 20)

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "Description")
                    DescriptionView(assignment: a)
                }
                .card(padding: 20)

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "Files")
                    FilesView(assignmentId: a.id)
                }
                .card(padding: 20)

                HStack(spacing: 8) {
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                        .buttonStyle(.ghost(fullWidth: true))
                    Button { deleting = true } label: { Label("Delete", systemImage: "trash") }
                        .buttonStyle(DangerButtonStyle(fullWidth: true))
                }
                .padding(.top, 8)
            }
            .pageInsets()
            .padding(.bottom, 32)
        }
        .refreshable { await store.load() }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $editing) {
            AssignmentFormSheet(initial: a, onDelete: {
                editing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { deleting = true }
            })
        }
        .sheet(isPresented: $moving) {
            MoveSheet(assignmentId: a.id)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.surface)
        }
        .deleteAssignmentDialog(a, isPresented: $deleting) { dismiss() }
    }
}

// MARK: delete

extension View {
    /// The ways to delete an assignment: one of a series, the rest of it or all
    /// of it; a test with or without its study sessions; or just this one.
    func deleteAssignmentDialog(_ a: Assignment, isPresented: Binding<Bool>, onDone: @escaping () -> Void) -> some View {
        modifier(DeleteAssignmentDialog(assignment: a, isPresented: isPresented, onDone: onDone))
    }
}

struct DeleteAssignmentDialog: ViewModifier {
    var assignment: Assignment
    @Binding var isPresented: Bool
    var onDone: () -> Void
    @EnvironmentObject var store: Store

    func body(content: Content) -> some View {
        let a = assignment
        let series = a.series_id.map { sid in store.assignments.filter { $0.series_id == sid } } ?? []
        let later = series.filter { $0.due_date >= a.due_date }.count
        let sessions = store.assignments.filter { $0.study_for_id == a.id }.count

        return content.confirmationDialog("Delete \(a.title)?", isPresented: $isPresented, titleVisibility: .visible) {
            if series.count > 1 {
                Button("Just this one", role: .destructive) { run { _ = await $0.delete(a.id) } }
                if later > 1 && later < series.count {
                    Button("This one and the \(later - 1) after it", role: .destructive) {
                        run { await $0.deleteSeries(a.series_id!, from: a.due_date) }
                    }
                }
                Button("All \(series.count) in the series", role: .destructive) { run { await $0.deleteSeries(a.series_id!, from: nil) } }
            } else if sessions > 0 {
                Button("Delete the test and its sessions", role: .destructive) { run { _ = await $0.delete(a.id, withSessions: true) } }
                Button("Delete the test, keep the sessions") { run { _ = await $0.delete(a.id) } }
            } else {
                Button("Delete", role: .destructive) { run { _ = await $0.delete(a.id) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if series.count > 1 { Text("It's part of a series of \(series.count).") }
            else if sessions > 0 { Text("It has \(sessions) study \(sessions == 1 ? "session" : "sessions") on your planner.") }
            else { Text("This can't be undone.") }
        }
    }

    /// Starts the delete, then closes the page (the change shows straight away).
    private func run(_ work: @escaping (Store) async -> Void) {
        let store = store
        Task { await work(store) }
        onDone()
    }
}

// MARK: edit form

/// Add or edit an assignment: title, class, type, due date and time, points,
/// a preferred day and notes. On one in a series, the changes can go to the
/// later ones too.
struct AssignmentFormSheet: View {
    var initial: Assignment?
    var defaultClassId: String?
    /// What quick add understood, when "More details" opened this.
    var prefill: QuickAddDraft?
    var onDelete: (() -> Void)?
    var onSaved: ((Assignment?) -> Void)?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var title = ""
    @State private var classId = ""
    @State private var kind: AssignmentKind = .homework
    @State private var due = Date()
    @State private var time: Date?
    @State private var points = ""
    @State private var preferred: Date?
    @State private var notes = ""
    @State private var applyToSeries = false
    @State private var error: String?
    @State private var saving = false
    @State private var loaded = false
    @FocusState private var notesFocused: Bool
    // New assignments only:
    @State private var templateId: String?
    @State private var freq: Recurrence.Freq = .none
    @State private var repeatDays: [Int] = []
    @State private var repeatUntil: Date?
    @State private var namingTemplate = false
    @State private var templateName = ""

    private var template: AssignmentTemplate? { store.templates.first { $0.id == templateId } }

    /// Fields "also change the later ones" copies; dates stay per assignment.
    private static let seriesFields = ["title", "type", "description", "due_time", "points"]

    private static let hhmm: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    /// The body as a patch (null clears a field).
    private func patch(_ body: [String: Any]) -> Patch { body.mapValues { v -> Any? in v is NSNull ? nil : v } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if initial == nil && !store.templates.isEmpty { templatePicker }

                    InputField(label: "Title", text: $title, prompt: "Problem Set 4")

                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Class")
                        classPicker
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        FieldLabel("Type")
                        FlowRow(spacing: 8, lineSpacing: 8) {
                            ForEach(AssignmentKind.allCases) { k in
                                let on = k == kind
                                Button { kind = k } label: {
                                    Label(k.label, systemImage: k.symbol).labelStyle(TightLabel())
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(on ? Theme.accentInk : k.tint(scheme))
                                        .padding(.horizontal, 14).frame(minHeight: 38)
                                        .background(on ? AnyShapeStyle(k.tint(scheme)) : AnyShapeStyle(Theme.surface), in: Capsule())
                                        .overlay(Capsule().strokeBorder(on ? .clear : Theme.line))
                                }
                                .buttonStyle(PressableStyle(scale: 0.95))
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }

                    VStack(spacing: 4) {
                        HStack {
                            Text("Due date").foregroundStyle(Theme.ink)
                            Spacer()
                            DatePicker("Due date", selection: Binding(get: { due }, set: { setDue($0) }), displayedComponents: .date)
                                .labelsHidden()
                        }
                        .frame(minHeight: 44)
                        Divider().overlay(Theme.line)
                        HStack {
                            Text("Due time").foregroundStyle(Theme.ink)
                            Spacer()
                            if let t = time {
                                DatePicker("Due time", selection: Binding(get: { t }, set: { time = $0 }), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                Button { time = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.ink.opacity(0.3)) }
                                    .accessibilityLabel("Clear due time")
                            } else {
                                Button("Add") { time = Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: Date()) }
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 14).frame(minHeight: 36)
                                    .background(Theme.wash, in: Capsule())
                            }
                        }
                        .frame(minHeight: 44)
                        Divider().overlay(Theme.line)
                        DateRow(label: "My preferred date", note: "Get it done before the real deadline", date: $preferred,
                                from: Calendar.current.date(byAdding: .day, value: -2, to: due))
                        Divider().overlay(Theme.line)
                        HStack {
                            Text("Points").foregroundStyle(Theme.ink)
                            Spacer()
                            TextField("", text: $points, prompt: Text("10").foregroundStyle(Theme.ink.opacity(0.35)))
                                .multilineTextAlignment(.trailing)
                                .keyboardType(.numbersAndPunctuation)
                                .foregroundStyle(Theme.ink)
                                .frame(maxWidth: 120)
                        }
                        .frame(minHeight: 44)
                    }
                    .card(padding: 14)

                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Description / notes")
                        TextEditor(text: $notes)
                            .focused($notesFocused)
                            .scrollContentBackground(.hidden)
                            .font(.body)
                            .foregroundStyle(Theme.ink)
                            .frame(minHeight: 110)
                            .padding(8)
                            .modifier(InputFieldStyle(focused: notesFocused))
                    }

                    if initial == nil { repeatPicker }

                    if initial?.series_id != nil {
                        Toggle(isOn: $applyToSeries) {
                            VStack(alignment: .leading, spacing: 3) {
                                Label("Also change the later ones in this series", systemImage: "repeat")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                Text("Copies the title, type, time, points and notes. Dates stay as they are. Use {n} in the title to keep them numbered.")
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                        .tint(Theme.accent)
                        .padding(14)
                        .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line))
                    }

                    if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }

                    if initial != nil, let onDelete {
                        Button(role: .destructive) { onDelete() } label: { Label("Delete", systemImage: "trash") }
                            .buttonStyle(.danger)
                    } else if initial == nil {
                        Button {
                            templateName = title.replacingOccurrences(of: "{n}", with: "").trimmingCharacters(in: .whitespaces)
                            namingTemplate = true
                        } label: {
                            Label("Save as template", systemImage: "square.on.square.dashed")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.ink.opacity(0.6))
                                .frame(minHeight: 40)
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .paperBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(initial == nil ? "New assignment" : "Edit assignment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(initial != nil ? "Save" : freq != .none ? "Add series" : "Add") { Task { await save() } }
                        .fontWeight(.semibold).disabled(saving)
                }
            }
            .alert("Save as template", isPresented: $namingTemplate) {
                TextField("Name", text: $templateName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { Task { await saveTemplate() } }
            } message: {
                Text("Keeps the type, time, points, notes and how early you like to finish, to start the next one from.")
            }
        }
        .onAppear(perform: load)
    }

    // MARK: templates and repeats (new assignments)

    private var templatePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Start from a template", systemImage: "square.on.square.dashed")
                .labelStyle(TightLabel())
                .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.8)
                .foregroundStyle(Theme.muted)
            FlowRow(spacing: 8, lineSpacing: 8) {
                ForEach(store.templates) { t in
                    let on = t.id == templateId
                    Button { pickTemplate(t) } label: {
                        Text(t.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Theme.accentInk : Theme.ink.opacity(0.7))
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surface), in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? .clear : Theme.line))
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if let steps = template?.subtasks, !steps.isEmpty {
                Label("Starts with \(steps.count) steps: \(steps.map(\.title).joined(separator: ", "))", systemImage: "checklist")
                    .font(.caption).foregroundStyle(Theme.muted)
            }
        }
    }

    /// Picking a template fills the form; a title you already typed stays.
    private func pickTemplate(_ t: AssignmentTemplate) {
        if t.id == templateId { templateId = nil; return }
        let prev = template
        templateId = t.id
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || title == (prev?.title.flatMap { $0.isEmpty ? nil : $0 } ?? prev?.name) {
            title = (t.title?.isEmpty == false ? t.title : nil) ?? t.name
        }
        kind = AssignmentKind(t.type)
        if let d = t.description, !d.isEmpty { notes = d }
        if let p = t.points, !p.isEmpty { points = p }
        if let tm = t.due_time, !tm.isEmpty { time = QuickAddSheet.timeDate(tm) }
        if let lead = t.lead_days, lead > 0 { preferred = Calendar.current.date(byAdding: .day, value: -lead, to: due) }
    }

    private func setDue(_ d: Date) {
        due = d
        if let lead = template?.lead_days, lead > 0 { preferred = Calendar.current.date(byAdding: .day, value: -lead, to: d) }
    }

    /// The days a weekly series falls on (the due date's weekday until you pick).
    private var weekdays: [Int] { repeatDays.isEmpty ? [Recurrence.pyWeekday(due)] : repeatDays }

    private var repeatPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Repeats", systemImage: "repeat")
                .labelStyle(TightLabel())
                .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.8)
                .foregroundStyle(Theme.muted)
            // Wrapping chips, like the type picker, so all five fit on a phone.
            FlowRow(spacing: 8, lineSpacing: 8) {
                ForEach(Recurrence.Freq.allCases) { f in
                    let on = f == freq
                    Button { freq = f } label: {
                        Text(f.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(on ? Theme.accentInk : Theme.ink.opacity(0.7))
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surface), in: Capsule())
                            .overlay(Capsule().strokeBorder(on ? .clear : Theme.line))
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            if freq != .none {
                if freq.isWeekly {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("On")
                        HStack(spacing: 6) {
                            ForEach(0..<7, id: \.self) { i in
                                let on = weekdays.contains(i)
                                Button { toggleDay(i) } label: {
                                    Text(Recurrence.weekdayLetters[i])
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(on ? Theme.accentInk : Theme.ink.opacity(0.65))
                                        .frame(width: 38, height: 38)
                                        .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surface), in: Circle())
                                        .overlay(Circle().strokeBorder(on ? .clear : Theme.line))
                                }
                                .buttonStyle(PressableStyle(scale: 0.9))
                                .accessibilityLabel(Calendar.current.weekdaySymbols[(i + 1) % 7])
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }
                }
                HStack {
                    Text("Until").foregroundStyle(Theme.ink)
                    Spacer()
                    if let u = repeatUntil {
                        DatePicker("Until", selection: Binding(get: { u }, set: { repeatUntil = $0 }), in: due..., displayedComponents: .date)
                            .labelsHidden()
                    } else {
                        Button("Pick an end date") {
                            repeatUntil = Calendar.current.date(byAdding: .month, value: 1, to: due)
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(Theme.wash, in: Capsule())
                    }
                }
                .frame(minHeight: 44)
                Text(seriesSummary).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .padding(14)
        .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line))
    }

    private func toggleDay(_ i: Int) {
        let days = weekdays
        let next = days.contains(i) ? days.filter { $0 != i } : days + [i]
        repeatDays = next.isEmpty ? days : next.sorted()
    }

    private var seriesSummary: String {
        guard let until = repeatUntil else { return "Pick a first due date and an end date." }
        let dates = Recurrence.dates(from: due, freq, until: until, weekdays: weekdays)
        let last = dates.last!.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let most = dates.count >= Recurrence.maxOccurrences ? " (the most at once)" : ""
        return "Makes \(dates.count) assignment\(dates.count == 1 ? "" : "s"), the last due \(last)\(most). Put {n} in the title to number them, like \"Reading quiz {n}\"."
    }

    private func saveTemplate() async {
        let name = templateName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        var body: [String: Any] = [
            "name": name, "title": "", "type": kind.rawValue,
            "points": points.trimmingCharacters(in: .whitespaces),
            "due_time": time.map(Self.hhmm.string(from:)) ?? "",
            "description": notes,
            "subtasks": (template?.subtasks ?? []).map { ["title": $0.title] },
        ]
        if let p = preferred { body["lead_days"] = max(0, Day.between(Day.string(p), Day.string(due))) }
        if let t = await store.saveTemplate(id: nil, body) {
            templateId = t.id
            store.say("Saved the \(t.name) template")
        }
    }

    private var classPicker: some View {
        let options = initial == nil ? store.visibleClasses : store.classes
        let current = store.klass(classId)
        return Menu {
            ForEach(options) { c in
                Button { classId = c.id } label: {
                    if c.id == classId { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Color(hex: current?.color)).frame(width: 10, height: 10)
                Text(current?.name ?? "Pick a class").foregroundStyle(Theme.ink)
                Spacer()
                if initial == nil { Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted) }
            }
            .modifier(InputFieldStyle(focused: false))
        }
        // The server keeps an assignment in its class once it's made.
        .disabled(initial != nil)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let a = initial {
            title = a.title
            classId = a.class_id
            kind = a.kind
            due = Day.date(a.due_date) ?? Date()
            time = a.due_time.flatMap { t in
                let p = t.split(separator: ":").compactMap { Int($0) }
                return p.count >= 2 ? Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: Date()) : nil
            }
            points = a.points ?? ""
            preferred = a.preferred_date.flatMap(Day.date)
            notes = a.description ?? ""
        } else if let d = prefill {
            title = d.title
            classId = d.classId.isEmpty ? (defaultClassId ?? store.visibleClasses.first?.id ?? "") : d.classId
            kind = AssignmentKind(d.type)
            due = Day.date(d.dueDate) ?? Date()
            time = d.dueTime.isEmpty ? nil : QuickAddSheet.timeDate(d.dueTime)
            points = d.points
        } else {
            classId = defaultClassId ?? store.visibleClasses.first?.id ?? ""
        }
    }

    private var payload: [String: Any] {
        var p: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "type": kind.rawValue,
            "due_date": Day.string(due),
            "due_time": time.map(Self.hhmm.string(from:)) ?? "",
            "points": points.trimmingCharacters(in: .whitespaces),
            "description": notes,
        ]
        p["preferred_date"] = preferred.map(Day.string) ?? NSNull()
        return p
    }

    private func save() async {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { error = "Give the assignment a name."; return }
        if classId.isEmpty { error = "Pick which class this belongs to."; return }
        error = nil
        saving = true
        defer { saving = false }
        let body = payload
        if let a = initial {
            if let sid = a.series_id, applyToSeries {
                let shared = body.filter { Self.seriesFields.contains($0.key) }
                let own = body.filter { !Self.seriesFields.contains($0.key) }
                guard await store.update(a.id, patch(own)) else { return }
                await store.updateSeries(sid, from: a.due_date, shared)
            } else {
                guard await store.update(a.id, patch(body)) else { return }
            }
            store.say("Saved")
            onSaved?(store.assignment(a.id))
        } else if freq != .none {
            guard let until = repeatUntil else { error = "Pick the date the repeats end."; return }
            var b = body
            b["repeat"] = ["freq": freq.rawValue, "weekdays": weekdays, "until": Day.string(until)] as [String: Any]
            b["template_id"] = templateId ?? NSNull()
            let made = await store.createSeries(classId: classId, b)
            guard let first = made.first else { return }
            store.say("Added \(made.count) assignments")
            onSaved?(first)
        } else if let templateId {
            guard let made = await store.applyTemplate(templateId, classId: classId, body) else { return }
            store.say("Added \(made.title)")
            onSaved?(made)
        } else {
            guard let made = await store.create(classId: classId, body) else { return }
            store.say("Added \(made.title)")
            onSaved?(made)
        }
        dismiss()
    }
}
