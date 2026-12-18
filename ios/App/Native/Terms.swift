import SwiftUI

// Where you are in a term (frontend/src/lib/termStatus.js), the dashboard's term
// card (CurrentTermCard.jsx) and the term editor (TermEditor.jsx).

enum TermPhase { case nodates, before, classes, dayoff, between, finals, after }

struct TermStatus {
    var phase: TermPhase
    var week = 0, weeks = 0
    var startsIn = 0, classesEndIn = 0, finalsIn: Int?, endsIn = 0
    var nextOff: (day: DayOff, inDays: Int)?
    var todayOff: DayOff?
    /// Fractions along the bar from the first day to the last.
    var progress: Double = 0
    var segments: [(kind: String, label: String, from: Double, to: Double)] = []
}

extension TermInfo {
    var hasDates: Bool { start_date != nil && end_date != nil }

    /// The last day anything happens: finals if set, else the last day of class.
    var lastDay: String? {
        if let f = finals_end, f > (end_date ?? "") { return f }
        return end_date
    }

    func dayOff(on day: String) -> DayOff? {
        (days_off ?? []).first { day >= $0.start && day <= ($0.end ?? $0.start) }
    }

    /// Weeks run Sunday to Saturday, so a term starting on a Wednesday is in week 2 that Sunday.
    func week(of day: String) -> Int {
        guard let s = start_date else { return 0 }
        return Day.between(Day.weekStart(s), day) / 7 + 1
    }

    func status(today: String = Day.today) -> TermStatus {
        guard let start = start_date, let end = end_date, let last = lastDay else { return TermStatus(phase: .nodates) }
        let span = Double(max(1, Day.between(start, last) + 1))
        func frac(_ d: String) -> Double { min(1, max(0, Double(Day.between(start, d)) / span)) }
        var s = TermStatus(phase: .classes)
        s.weeks = week(of: end)
        s.startsIn = Day.between(today, start)
        s.classesEndIn = Day.between(today, end)
        s.finalsIn = finals_start.map { Day.between(today, $0) }
        s.endsIn = Day.between(today, last)
        if let d = (days_off ?? []).filter({ ($0.end ?? $0.start) >= today }).sorted(by: { $0.start < $1.start }).first {
            s.nextOff = (d, max(0, Day.between(today, d.start)))
        }
        s.progress = today < start ? 0 : today > last ? 1 : (Double(Day.between(start, today)) + 0.5) / span
        s.segments = (days_off ?? []).filter { $0.start <= last && ($0.end ?? $0.start) >= start }.map {
            ("off", $0.label ?? "", frac($0.start), frac(Day.add(1, to: $0.end ?? $0.start)))
        }
        if let f = finals_start { s.segments.append(("finals", "Finals", frac(f), 1)) }
        if today < start { s.phase = .before; return s }
        if today > last { s.phase = .after; return s }
        if let fs = finals_start, let fe = finals_end, today >= fs, today <= fe { s.phase = .finals; return s }
        if today > end { s.phase = .between; return s }
        s.todayOff = dayOff(on: today)
        s.phase = s.todayOff != nil ? .dayoff : .classes
        s.week = week(of: today)
        return s
    }
}

enum TermPick {
    /// Which term the dashboard shows: the semester picker's, else the term in
    /// session, the next to start, the newest undated one with classes, then the
    /// latest to end. Terms whose classes are all archived are skipped.
    static func pick(_ terms: [TermInfo], today: String = Day.today, filter: String) -> TermInfo? {
        if filter.hasPrefix("term:") {
            let name = String(filter.dropFirst(5))
            return terms.first { $0.name == name }
        }
        let live = terms.filter { $0.archived != true }
        let dated = live.filter(\.hasDates)
        let now = dated.filter { $0.start_date! <= today && today <= $0.lastDay! }
        if let t = now.max(by: { $0.start_date! < $1.start_date! }) { return t }
        if let t = dated.filter({ $0.start_date! > today }).min(by: { $0.start_date! < $1.start_date! }) { return t }
        if let t = live.filter({ !$0.hasDates && ($0.classes ?? 0) > 0 }).max(by: { termSortKey($0.name) < termSortKey($1.name) }) { return t }
        if let t = dated.max(by: { $0.lastDay! < $1.lastDay! }) { return t }
        return live.first
    }
}

/// "today", "tomorrow", "in 5 days", "in 3 weeks".
func inDays(_ n: Int) -> String {
    switch n {
    case 0: return "today"
    case 1: return "tomorrow"
    case -1: return "yesterday"
    case ..<0: return "\(-n) days ago"
    case ..<21: return "in \(n) days"
    default: return "in \(Int((Double(n) / 7).rounded())) weeks"
    }
}

// MARK: card

/// The term you're in (or the next one): week N of M, a bar with days off and
/// finals marked, the next day off, and a pencil to edit the term.
struct CurrentTermCard: View {
    @EnvironmentObject var store: Store
    @State private var editing: TermEditorTarget?

    var body: some View {
        Group {
            if store.classes.isEmpty {
                EmptyView()
            } else if let term = TermPick.pick(store.terms, filter: store.semesterFilter) {
                card(term)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "calendar").font(.title2).foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Put your classes in a term").displayFont(19).foregroundStyle(Theme.ink)
                            Text("Add the term's dates to see what week it is, your next day off and when finals start.")
                                .font(.subheadline).foregroundStyle(Theme.muted)
                        }
                    }
                    Button { editing = .new } label: { Label("Add a term", systemImage: "plus") }.buttonStyle(.primary)
                }
                .card()
            }
        }
        .sheet(item: $editing) { TermEditorSheet(target: $0) }
    }

    private func card(_ term: TermInfo) -> some View {
        let s = term.status()
        let eyebrow = store.semesterFilter.hasPrefix("term:") ? "Term"
            : s.phase == .before ? "Next term" : s.phase == .after ? "Last term" : "This term"
        let (headline, sub) = lines(term, s)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(eyebrow)
                    HStack(spacing: 4) {
                        Text(term.name).displayFont(22).foregroundStyle(Theme.ink).lineLimit(1)
                        Button { editing = .term(term.name) } label: {
                            Image(systemName: "pencil").font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.ink.opacity(0.55))
                                .frame(width: 36, height: 36).contentShape(Circle())
                        }
                        .buttonStyle(PressableStyle(scale: 0.9))
                        .accessibilityLabel("Edit \(term.name)")
                    }
                }
                Spacer(minLength: 8)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(headline).displayFont(19).foregroundStyle(Theme.ink)
                Text(sub).font(.subheadline).foregroundStyle(Theme.muted)
            }
            if s.phase == .nodates {
                Button { editing = .term(term.name) } label: { Label("Add dates", systemImage: "calendar") }
                    .buttonStyle(.ghost)
            } else {
                TermBar(term: term, status: s)
                let facts = facts(term, s)
                if !facts.isEmpty { FlowRow(spacing: 6, lineSpacing: 6) { ForEach(facts, id: \.self) { Chip(text: $0) } } }
            }
        }
        .card()
        .accessibilityElement(children: .contain)
    }

    private func lines(_ t: TermInfo, _ s: TermStatus) -> (String, String) {
        switch s.phase {
        case .nodates: return ("No dates yet", "Add the first and last day of class to see what week it is.")
        case .before: return ("Starts \(inDays(s.startsIn))", "First day of class is \(Day.format(t.start_date!, "EEEMMMd"))")
        case .classes: return ("Week \(s.week) of \(s.weeks)", s.classesEndIn == 0 ? "Last day of class is today" : "Classes end \(inDays(s.classesEndIn))")
        case .dayoff: return (s.todayOff?.label.flatMap { $0.isEmpty ? nil : $0 } ?? "Day off", "No class today · week \(s.week) of \(s.weeks)")
        case .between: return ("Classes are done", "Finals start \(inDays(s.finalsIn ?? 0))")
        case .finals: return ("Finals", s.endsIn == 0 ? "Last day of finals is today" : "Finals end \(inDays(s.endsIn))")
        case .after: return ("Wrapped up", "Ended \(Day.format(t.lastDay!, "EEEMMMd"))")
        }
    }

    private func facts(_ t: TermInfo, _ s: TermStatus) -> [String] {
        guard s.phase != .nodates && s.phase != .after else { return [] }
        let short = { (d: String) in Day.format(d, "MMMd") }
        let range = { (a: String, b: String) in a == b ? short(a) : "\(short(a)) to \(short(b))" }
        var out: [String] = []
        if let n = s.nextOff, s.phase != .dayoff {
            let label = (n.day.label ?? "").isEmpty ? "Day off" : n.day.label!
            out.append("Next day off: \(label), \(range(n.day.start, n.day.end ?? n.day.start)) (\(inDays(n.inDays)))")
        } else if s.nextOff == nil && (t.days_off ?? []).isEmpty {
            out.append("No days off added")
        }
        if [.before, .classes, .dayoff].contains(s.phase), let e = t.end_date { out.append("Last day of class \(short(e))") }
        if let fs = t.finals_start { out.append("Finals \(range(fs, t.finals_end ?? fs))") } else { out.append("No finals week set") }
        return out
    }
}

/// First day to last, filled up to today, with days off and finals marked.
struct TermBar: View {
    var term: TermInfo
    var status: TermStatus

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.wash)
                    Capsule().fill(Theme.accent).frame(width: max(0, w * status.progress))
                    ForEach(status.segments.indices, id: \.self) { i in
                        let seg = status.segments[i]
                        Rectangle()
                            .fill(seg.kind == "finals" ? Theme.ink.opacity(0.25) : Theme.bloom.opacity(0.7))
                            .frame(width: max(3, w * (seg.to - seg.from)))
                            .offset(x: w * seg.from)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            .accessibilityLabel("\(Int((status.progress * 100).rounded()))% of the way through \(term.name)")
            HStack {
                Text(Day.format(term.start_date!, "MMMd"))
                Spacer()
                if status.segments.contains(where: { $0.kind == "off" }) {
                    HStack(spacing: 4) { Circle().fill(Theme.bloom.opacity(0.7)).frame(width: 7, height: 7); Text("Days off") }
                }
                if term.finals_start != nil {
                    HStack(spacing: 4) { Circle().fill(Theme.ink.opacity(0.25)).frame(width: 7, height: 7); Text("Finals") }.padding(.leading, 8)
                }
                Spacer()
                Text(Day.format(term.lastDay!, "MMMd"))
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.ink.opacity(0.5))
        }
    }
}

// MARK: editor

enum TermEditorTarget: Identifiable, Hashable {
    case new, term(String)
    var id: String { if case .term(let n) = self { return "t:" + n }; return "new" }
    var name: String? { if case .term(let n) = self { return n }; return nil }
}

/// Edit a term: its name (its classes follow), first and last day of class, finals
/// week, days off, and which classes are in it.
struct TermEditorSheet: View {
    var target: TermEditorTarget
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var start: Date?
    @State private var end: Date?
    @State private var finalsStart: Date?
    @State private var finalsEnd: Date?
    @State private var daysOff: [EditableDayOff] = []
    @State private var adding: Set<String> = []
    @State private var error: String?
    @State private var conflict: String?
    @State private var saving = false
    @State private var confirmRemove = false
    @State private var loaded = false

    struct EditableDayOff: Identifiable {
        let id = UUID()
        var start: Date
        var end: Date?
        var label: String
    }

    private var original: String? { target.name }
    private var term: TermInfo? { original.flatMap { n in store.terms.first { $0.name == n } } }
    private var inTerm: [ClassInfo] { store.classes.filter { original != nil && $0.term == original } }
    private var others: [ClassInfo] { store.classes.filter { $0.archived != true && (original == nil || $0.term != original) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        InputField(label: "Name", text: $name, prompt: "Winter 2027")
                        let trimmed = name.trimmingCharacters(in: .whitespaces)
                        if let o = original, !trimmed.isEmpty, trimmed != o {
                            Text("Renames it on \(inTerm.count) \(inTerm.count == 1 ? "class" : "classes").")
                                .font(.caption).foregroundStyle(Theme.muted)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        DateRow(label: "First day of class", date: $start)
                        DateRow(label: "Last day of class", date: $end, from: start)
                        DateRow(label: "Finals start", note: "optional", date: $finalsStart, from: end ?? start)
                        DateRow(label: "Finals end", date: $finalsEnd, from: finalsStart)
                    }
                    .card()

                    daysOffSection

                    if !inTerm.isEmpty || !others.isEmpty { classesSection }

                    if let c = conflict {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("You already have a term called **\(c)**. Merge \(original ?? "this term") into it? Their classes come together, and dates you filled in here replace that term's.")
                                .font(.subheadline).foregroundStyle(Theme.ink)
                            HStack {
                                Button("Merge") { Task { await save(merge: true) } }.buttonStyle(.primary).disabled(saving)
                                Button("Cancel") { conflict = nil }.buttonStyle(.ghost)
                            }
                        }
                        .padding(14)
                        .background(Theme.wash, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }

                    if original != nil && (hasSaved || inTerm.isEmpty) {
                        Button(inTerm.isEmpty ? "Delete term" : "Clear dates", role: .destructive) { confirmRemove = true }
                            .buttonStyle(.danger)
                            .confirmationDialog(inTerm.isEmpty ? "Delete this term?" : "Clear this term's dates?",
                                                isPresented: $confirmRemove, titleVisibility: .visible) {
                                Button(inTerm.isEmpty ? "Delete" : "Clear dates", role: .destructive) {
                                    Task { await store.deleteTermDates(original!); dismiss() }
                                }
                            } message: {
                                Text(inTerm.isEmpty ? "It has no classes, so it goes away." : "Its classes stay in it; only the dates, finals and days off are cleared.")
                            }
                    }
                }
                .padding(16)
                .padding(.bottom, 24)
            }
            .paperBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(original.map { "Edit \($0)" } ?? "New term")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(original == nil ? "Add" : "Save") { Task { await save() } }.disabled(saving).fontWeight(.semibold)
                }
            }
        }
        .onAppear(perform: load)
    }

    private var hasSaved: Bool {
        guard let t = term else { return false }
        return t.start_date != nil || t.end_date != nil || t.finals_start != nil || !(t.days_off ?? []).isEmpty
    }

    private var daysOffSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            FieldLabel("Days off")
            ForEach($daysOff) { $d in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("", text: $d.label, prompt: Text("Spring break").foregroundStyle(Theme.ink.opacity(0.35)))
                            .font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                        Button { daysOff.removeAll { $0.id == d.id } } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.ink.opacity(0.5))
                                .frame(width: 36, height: 36).contentShape(Circle())
                        }
                        .accessibilityLabel("Remove this day off")
                    }
                    HStack(spacing: 8) {
                        DatePicker("From", selection: $d.start, displayedComponents: .date).labelsHidden()
                        Text("to").font(.subheadline).foregroundStyle(Theme.muted)
                        if let e = d.end {
                            DatePicker("To", selection: Binding(get: { e }, set: { d.end = $0 }), in: d.start..., displayedComponents: .date).labelsHidden()
                            Button { d.end = nil } label: { Image(systemName: "minus.circle").foregroundStyle(Theme.muted) }
                                .accessibilityLabel("Make it one day")
                        } else {
                            Button("Add an end") { d.end = Calendar.current.date(byAdding: .day, value: 1, to: d.start) }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .card(padding: 12, radius: 16)
            }
            Button {
                daysOff.append(EditableDayOff(start: start ?? Date(), end: nil, label: ""))
            } label: { Label("Add a day off", systemImage: "plus") }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
        }
    }

    private var classesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            FieldLabel("Classes")
            if !inTerm.isEmpty {
                FlowRow(spacing: 6, lineSpacing: 6) {
                    ForEach(inTerm) { c in
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: c.color)).frame(width: 8, height: 8)
                            Text(c.name).font(.subheadline)
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Theme.wash, in: Capsule())
                    }
                }
            }
            if !others.isEmpty {
                Text(original == nil ? "Classes in this term" : "Add classes to this term")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).padding(.top, 4)
                VStack(spacing: 0) {
                    ForEach(others) { c in
                        Button {
                            if adding.contains(c.id) { adding.remove(c.id) } else { adding.insert(c.id) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: adding.contains(c.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(adding.contains(c.id) ? Theme.accent : Theme.line)
                                Circle().fill(Color(hex: c.color)).frame(width: 8, height: 8)
                                Text(c.name).foregroundStyle(Theme.ink)
                                Spacer()
                                if let t = c.term, !t.isEmpty { Text("now in \(t)").font(.caption).foregroundStyle(Theme.muted) }
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .card(padding: 12, radius: 16)
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        name = original ?? ""
        let d = { (s: String?) in s.flatMap(Day.date) }
        start = d(term?.start_date); end = d(term?.end_date)
        finalsStart = d(term?.finals_start); finalsEnd = d(term?.finals_end)
        daysOff = (term?.days_off ?? []).compactMap { o in
            Day.date(o.start).map { EditableDayOff(start: $0, end: o.end.flatMap { $0 == o.start ? nil : Day.date($0) }, label: o.label ?? "") }
        }
        // A new term starts with the classes that have no term picked.
        if original == nil { adding = Set(store.classes.filter { $0.archived != true && ($0.term ?? "").isEmpty }.map(\.id)) }
    }

    private func save(merge: Bool = false) async {
        let newName = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if newName.isEmpty { error = "Give the term a name, like Winter 2027."; return }
        if original == nil && store.terms.contains(where: { $0.name == newName }) {
            error = "You already have \(newName). Edit it from the term card instead."; return
        }
        saving = true
        defer { saving = false }
        let iso = { (d: Date?) -> Any in d.map(Day.string) ?? NSNull() }
        let body: [String: Any] = [
            "name": newName, "merge": merge,
            "start_date": iso(start), "end_date": iso(end),
            "finals_start": iso(finalsStart), "finals_end": iso(finalsEnd),
            "days_off": daysOff.map { ["start": Day.string($0.start), "end": $0.end.map(Day.string) as Any? ?? NSNull(), "label": $0.label] },
            "class_ids": Array(adding),
        ]
        do {
            _ = try await store.saveTerm(original ?? newName, body)
            store.say(original == nil ? "Added \(newName)" : "Saved \(newName)")
            dismiss()
        } catch Store.TermError.exists(let n) {
            conflict = n
        } catch Store.TermError.other(let text) {
            error = text
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// A labeled optional date: "Add" until you pick one, then a date picker and a clear button.
struct DateRow: View {
    var label: String
    var note: String?
    @Binding var date: Date?
    var from: Date?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.body).foregroundStyle(Theme.ink)
                if let note { Text(note).font(.caption).foregroundStyle(Theme.muted) }
            }
            Spacer()
            if let d = date {
                DatePicker(label, selection: Binding(get: { d }, set: { date = $0 }), displayedComponents: .date)
                    .labelsHidden()
                Button { date = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.ink.opacity(0.3)) }
                    .accessibilityLabel("Clear \(label.lowercased())")
            } else {
                Button("Add") { date = from.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? Date() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 14).frame(minHeight: 36)
                    .background(Theme.wash, in: Capsule())
            }
        }
        .frame(minHeight: 44)
    }
}
