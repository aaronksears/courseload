import SwiftUI

/// What quick add understood, handed to the full form by "More details".
struct QuickAddDraft: Equatable {
    var title: String
    var classId: String
    var dueDate: String   // "" when none
    var dueTime: String   // "HH:mm", or "" for any time
    var type: String
    var points: String
}

/// The + button: one line like "Bio lab report Thu 11:59" becomes an assignment.
/// The chips show what was understood; tap one to change it before adding.
/// Matches the web's quick add (frontend/src/components/QuickAdd.jsx), and uses
/// the same parser (QuickAddParser.swift, ported from lib/quickadd.js).
struct QuickAddSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var text = ""
    /// Chip edits win over what the text says.
    @State private var over = Overrides()
    @State private var error: String?
    @State private var saving = false
    /// Set by "More details": the sheet becomes the full form, filled in.
    @State private var details: QuickAddDraft?
    @State private var pickingDate = false
    @State private var pickingTime = false
    @FocusState private var focused: Bool

    struct Overrides { var classId: String?, dueDate: String?, dueTime: String?, type: String? }

    private var classes: [ClassInfo] { store.visibleClasses }

    private var parsed: QuickAddResult {
        QuickAddParser.parse(text, classes: classes.map {
            QuickAddClass(id: $0.id, name: $0.name, classNumber: $0.class_number, nicknames: $0.nicknames, meetingDays: $0.meeting_days)
        })
    }

    private var draft: QuickAddDraft {
        let p = parsed
        // On a class page, quick add starts in that class.
        let pageClass = router.classOnScreen.flatMap { id in classes.contains { $0.id == id } ? id : nil }
        return QuickAddDraft(
            title: !p.title.isEmpty ? p.title : (p.found.contains(.type) ? AssignmentKind(p.type).label : ""),
            classId: over.classId ?? p.classId ?? pageClass ?? "",
            dueDate: over.dueDate ?? p.dueDate,
            dueTime: over.dueTime ?? p.dueTime,
            type: over.type ?? p.type,
            points: p.points
        )
    }

    var body: some View {
        Group {
            if let d = details {
                AssignmentFormSheet(prefill: d)
                    .presentationDetents([.large])
            } else if classes.isEmpty {
                noClasses
            } else {
                quick
            }
        }
        .modifier(SheetBack())
        .presentationCornerRadius(28)
    }

    // MARK: the one-line form

    private var quick: some View {
        let d = draft
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Quick add").displayFont(24).foregroundStyle(Theme.ink)
                Spacer()
                RoundIconButton(symbol: "xmark", label: "Close") { dismiss() }
                    .padding(.trailing, -8)
            }

            TextField("", text: $text, prompt: Text("Bio lab report Thu 11:59").foregroundStyle(Theme.ink.opacity(0.35)))
                .focused($focused)
                .font(.system(size: 17))
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { Task { await save() } }
                .modifier(InputFieldStyle(focused: focused))
                .accessibilityLabel("Describe the assignment")
                .onChange(of: text) { error = nil }

            FlowRow(spacing: 8, lineSpacing: 8) {
                classChip(d)
                dateChip(d)
                timeChip(d)
                typeChip(d)
                if !d.points.isEmpty {
                    chipLabel("\(d.points) pts", symbol: "rosette")
                }
            }

            Group {
                if d.title.isEmpty {
                    Text("Type a class, what it is, and when it's due.").foregroundStyle(Theme.muted)
                } else {
                    (Text("Title: ").foregroundStyle(Theme.ink.opacity(0.7)) + Text(d.title).fontWeight(.semibold).foregroundStyle(Theme.ink))
                }
            }
            .font(.subheadline)
            .frame(minHeight: 20)

            if let error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.danger)
            }

            Text("Tap a chip to change it · no time means 11:59 pm")
                .font(.caption).foregroundStyle(Theme.muted)

            HStack(spacing: 10) {
                Button("More details") {
                    focused = false
                    details = d
                }
                .buttonStyle(.ghost(fullWidth: true))
                Button(saving ? "Adding…" : "Add") { Task { await save() } }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(saving)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.sheetSide)
        .padding(.top, Space.sheetTop)
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private var noClasses: some View {
        VStack(spacing: 16) {
            EmptyStateView(symbol: "books.vertical", title: "Add a class first",
                           message: "Quick add puts each assignment in a class. Set up your semester's classes first.")
            Button("Set up a semester") {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Router.shared.sheet = .semester }
            }
            .buttonStyle(.primary)
        }
        .padding()
        .presentationDetents([.medium])
    }

    // MARK: chips

    private func chipLabel(_ text: String, symbol: String? = nil, dot: Color? = nil, missing: Bool = false) -> some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
            Text(text).lineLimit(1)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(missing ? Theme.danger : Theme.ink)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .modifier(QuickChip(back: missing ? Theme.danger.opacity(0.1) : Theme.surface, line: missing ? Theme.danger.opacity(0.4) : Theme.line))
    }

    private func classChip(_ d: QuickAddDraft) -> some View {
        let klass = store.klass(d.classId)
        return Menu {
            ForEach(classes) { c in
                Button { over.classId = c.id } label: {
                    if c.id == d.classId { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
        } label: {
            chipLabel(klass?.name ?? "Pick a class", dot: klass.map { Color(hex: $0.color) } ?? Theme.danger, missing: klass == nil)
        }
        .accessibilityLabel("Class: \(klass?.name ?? "none picked")")
    }

    private func dateChip(_ d: QuickAddDraft) -> some View {
        Button {
            focused = false
            pickingDate = true
        } label: {
            chipLabel(d.dueDate.isEmpty ? "Pick a date" : Self.pretty(d.dueDate), symbol: "calendar", missing: d.dueDate.isEmpty)
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityLabel("Due date: \(d.dueDate.isEmpty ? "none picked" : Self.pretty(d.dueDate))")
        .popover(isPresented: $pickingDate) {
            DatePicker("Due date", selection: Binding(
                get: { Day.date(draft.dueDate) ?? Date() },
                set: { over.dueDate = Day.string($0); pickingDate = false }
            ), displayedComponents: .date)
            .datePickerStyle(.graphical)
            .frame(width: 320)
            .padding(12)
            .tint(Theme.accent)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func timeChip(_ d: QuickAddDraft) -> some View {
        Button {
            focused = false
            pickingTime = true
        } label: {
            chipLabel(d.dueTime.isEmpty ? "Any time" : Self.prettyTime(d.dueTime), symbol: "clock")
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityLabel("Due time: \(d.dueTime.isEmpty ? "any time" : Self.prettyTime(d.dueTime))")
        .popover(isPresented: $pickingTime) {
            VStack(spacing: 8) {
                DatePicker("Due time", selection: Binding(
                    get: { Self.timeDate(draft.dueTime) },
                    set: { over.dueTime = Self.hhmm.string(from: $0) }
                ), displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                HStack {
                    Button("Any time") { over.dueTime = ""; pickingTime = false }
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    Button("Done") { pickingTime = false }
                        .fontWeight(.semibold).foregroundStyle(Theme.accent)
                }
                .font(.subheadline)
                .padding(.horizontal, 8)
            }
            .frame(width: 280)
            .padding(12)
            .presentationCompactAdaptation(.popover)
        }
    }

    private func typeChip(_ d: QuickAddDraft) -> some View {
        let kind = AssignmentKind(d.type)
        let tint = kind.tint(scheme)
        return Menu {
            ForEach(AssignmentKind.allCases) { k in
                Button { over.type = k.rawValue } label: {
                    if k == kind { Label(k.label, systemImage: "checkmark") } else { Label(k.label, systemImage: k.symbol) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: 12, weight: .semibold))
                Text(kind.label)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .modifier(QuickChip(back: tint.opacity(0.14), line: .clear))
        }
        .accessibilityLabel("Type: \(kind.label)")
    }

    // MARK: saving

    private func save() async {
        let d = draft
        guard !d.title.isEmpty, !d.classId.isEmpty, !d.dueDate.isEmpty else {
            error = d.title.isEmpty ? "Type what the assignment is." : d.classId.isEmpty ? "Pick a class." : "Pick a due date."
            return
        }
        saving = true
        defer { saving = false }
        let body: [String: Any] = ["title": d.title, "due_date": d.dueDate, "due_time": d.dueTime, "type": d.type, "points": d.points]
        guard let a = await store.create(classId: d.classId, body) else {
            // The reason shows here, since the sheet covers the toast.
            error = store.notice?.text ?? "Couldn't add that one."
            store.notice = nil
            return
        }
        let name = store.klass(a.class_id)?.name ?? ""
        let store = store
        dismiss()
        store.say("Added \(a.title) to \(name), due \(Self.pretty(a.due_date))", action: "Undo") {
            Task { _ = await store.delete(a.id) }
        }
    }

    // MARK: formatting

    static let hhmm: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func timeDate(_ hhmm: String) -> Date {
        let p = hhmm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 23, minute: p.count > 1 ? p[1] : 59, second: 0, of: Date()) ?? Date()
    }

    static func prettyTime(_ hhmm: String) -> String {
        timeDate(hhmm).formatted(date: .omitted, time: .shortened)
    }

    /// "Thu, Dec 17", like the web's prettyDate.
    static func pretty(_ day: String) -> String {
        guard let d = Day.date(day) else { return day }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

/// Behind each part quick add understood: glass, or Classic's filled pill.
private struct QuickChip: ViewModifier {
    var back: Color, line: Color
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), PaletteStore.isGlass { content.contentShape(Capsule()).glassEffect(.regular.interactive(), in: Capsule()) }
        else { content.background(back, in: Capsule()).overlay(Capsule().strokeBorder(line)).contentShape(Capsule()) }
    }
}
