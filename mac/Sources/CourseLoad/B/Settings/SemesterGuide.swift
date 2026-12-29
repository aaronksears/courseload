import SwiftUI

/// Sets up a semester in one go: its dates, classes, feeds and colors. Nothing is saved until the last step.
struct SemesterGuide: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var store = Store.shared
    @State private var step = 0
    @State private var season: String
    @State private var year: String
    @State private var start = ""
    @State private var end = ""
    @State private var archive = true
    @State private var classes = [Draft(color: ClassForm.colors[0])]
    @State private var canvas = ""
    @State private var hasCanvas = false
    @State private var jobs: [Job]?
    @State private var done = false

    struct Draft: Identifiable {
        let id = UUID()
        var name = ""
        var number = ""
        var professor = ""
        var place = ""
        var room = ""
        var site = ""
        var feed = ""
        var days: Set<Int> = []
        var from = ""
        var to = ""
        var color: String
        var more = false
        init(color: String) { self.color = color }
        var named: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }
    }
    struct Job: Identifiable {
        let id = UUID()
        var doing: String
        var did: String
        /// Nil while it's going.
        var ok: Bool?
        var detail = ""
    }
    private static let steps = ["Semester", "Classes", "Feeds", "Finish"]
    static let dayNames = ["Su", "M", "Tu", "W", "Th", "F", "Sa"]

    init() {
        let c = Calendar.current.dateComponents([.year, .month], from: Date()), m = c.month ?? 1, y = c.year ?? 2026
        let s = m >= 11 ? ("Winter", y + 1) : m <= 2 ? ("Winter", y) : m <= 4 ? ("Spring", y) : m <= 6 ? ("Summer", y) : ("Fall", y)
        _season = State(initialValue: s.0); _year = State(initialValue: String(s.1))
    }
    private var term: String { "\(season) \(year)" }
    private var named: [Draft] { classes.filter(\.named) }
    private var old: [ClassInfo] { store.classes.filter { $0.archived != true && ($0.term ?? "") != term } }
    private var saved: TermInfo? { store.terms.first { $0.name == term } }
    /// A color none of the semester's classes has yet.
    private var fresh: String {
        let used = Set(classes.map { $0.color.uppercased() } + store.classes.filter { $0.term == term }.compactMap { $0.color?.uppercased() })
        return ClassForm.colors.first { !used.contains($0) } ?? ClassForm.colors[classes.count % ClassForm.colors.count]
    }
    /// Why this step can't be left yet.
    private var stuck: String? {
        if step == 0 { return year.count != 4 ? "Type the year, like 2027." : !start.isEmpty && !end.isEmpty && end < start ? "The last day comes before the first." : nil }
        if step == 1 {
            if named.isEmpty { return "Name at least one class to go on." }
            if let c = named.first(where: { if let a = BlockTime.minutes($0.from), let b = BlockTime.minutes($0.to) { b <= a } else { false } }) { return "\(c.name) ends before it starts." }
        }
        return nil
    }

    var body: some View {
        SetSheet(title: jobs == nil ? "Set up \(term)" : done ? (jobs!.contains { $0.ok == false } ? "Almost there" : "You're all set") : "Setting up \(term)", width: 640) {
            if let jobs { progress(jobs) } else {
                Segments(items: Self.steps.enumerated().map { ("\($0.offset)", $0.element) }, choice: "\(step)", name: "Step") { let to = Int($0) ?? 0; if to <= step || (stuck == nil && (to < 2 || !named.isEmpty)) { step = to } }
                ScrollView { VStack(alignment: .leading, spacing: 14) { page }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 3).padding(.vertical, 2) }
                    .scrollIndicators(.never).modifier(EdgeFade(depth: 20)).frame(height: 440).padding(.horizontal, -3).id(step)
            }
        } buttons: {
            if jobs == nil {
                if step > 0 { Button("Back") { step -= 1 } }
                if let stuck { Text(stuck).font(.callout).foregroundStyle(Ink.quiet).padding(.leading, 4) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button { if step < 3 { step += 1 } else { Task { await run() } } } label: { MainLabel(step < 3 ? "Continue" : "Set It Up") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(stuck != nil)
            } else {
                Spacer()
                Button { dismiss() } label: { MainLabel("Done") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(!done)
            }
        }
        .interactiveDismissDisabled()
        .task { hasCanvas = ((try? await APIClient.shared?.get("/sync/sources", as: [SyncSource].self)) ?? []).contains { $0.kind == FeedKind.canvas.rawValue } }
        .onChange(of: term, initial: true) { start = saved?.start_date ?? ""; end = saved?.end_date ?? ""; if classes.count == 1, !classes[0].named { classes[0].color = fresh } }
    }

    @ViewBuilder private var page: some View { switch step { case 0: semester; case 1: classList; case 2: feeds; default: finish } }

    @ViewBuilder private var semester: some View {
        VStack(spacing: 9) {
            FormLine(name: "Season") { Segments(items: ["Winter", "Spring", "Summer", "Fall"].map { ($0, $0) }, choice: season, name: "Season") { season = $0 } }
            FormLine(name: "Year") { FormField(hint: "like 2027", text: Binding(get: { year }, set: { year = String($0.filter(\.isNumber).prefix(4)) })).frame(width: 110) }
            FormLine(name: "Classes") { HStack(spacing: 8) { DateOrNone(date: $start, none: "First day", name: "First day"); Text("to").foregroundStyle(Ink.quiet); DateOrNone(date: $end, none: "Last day", name: "Last day") } }
        }
        Say("The dates set which week you're in and which lectures each class expects. You can add finals and days off later in Semesters.")
        if store.termNames.contains(term) { Say("You already have classes in \(term). New ones join them.") }
        if !old.isEmpty {
            let from = Set(old.map { ($0.term ?? "").isEmpty ? "no semester" : $0.term! }).sorted().joined(separator: ", ")
            SetSwitch("Archive your \(Settle.many(old.count, "older class", "older classes"))", "From \(from). They leave your planner and sidebar. Nothing is deleted.", on: $archive)
        }
    }

    @ViewBuilder private var classList: some View {
        ForEach($classes) { $c in
            VStack(alignment: .leading, spacing: 9) {
                FormLine(name: "Class") { HStack(spacing: 8) { FormField(hint: "like Organic Chemistry II", text: $c.name, starts: classes.count == 1 && c.name.isEmpty); FormField(hint: "like CHEM 352", text: $c.number).frame(width: 130) } }
                FormLine(name: "Days") { HStack(spacing: 7) { ForEach(0..<7, id: \.self) { i in DayDot(name: Self.dayNames[i], on: c.days.contains(i)) { if c.days.contains(i) { c.days.remove(i) } else { c.days.insert(i) } } } } }
                FormLine(name: "Time") { HStack(spacing: 8) { TimePill(time: c.from, name: "Starts", none: "Starts") { c.from = $0 }; Text("to").foregroundStyle(Ink.quiet); TimePill(time: c.to, name: "Ends", none: "Ends") { c.to = $0 } } }
                FormLine(name: "Color") { ColorDots(colors: ClassForm.colors, hex: $c.color) }
                if c.more {
                    FormLine(name: "Teacher") { FormField(hint: "like Dr. Alvarez", text: $c.professor) }
                    FormLine(name: "Place") { HStack(spacing: 8) { FormField(hint: "like Chemistry Hall", text: $c.place); FormField(hint: "Room", text: $c.room).frame(width: 130) } }
                    FormLine(name: "Site") { FormField(hint: "https://canvas.school.edu/courses/1234", text: $c.site) }
                }
                HStack {
                    Button(c.more ? "Fewer Details" : "Teacher, Place and Site") { withAnimation(.snappy(duration: 0.25)) { c.more.toggle() } }
                    Spacer()
                    if classes.count > 1 { Button("Remove", role: .destructive) { withAnimation(.snappy(duration: 0.25)) { classes.removeAll { $0.id == c.id } } } }
                }.padding(.top, 2)
            }
            .padding(14).background(Ink.row, in: .rect(cornerRadius: 16))
        }
        Button("Add Another Class") { withAnimation(.snappy(duration: 0.25)) { classes.append(Draft(color: fresh)) } }
        Say("Include the class number: Canvas matches its courses to your classes by name or number.")
    }

    @ViewBuilder private var feeds: some View {
        Text("Canvas").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 4)
        if hasCanvas { Say("Your Canvas feed is already connected. It covers every course, so \(term) assignments come in on their own.") } else {
            Say(FeedKind.canvas.help)
            FormField(hint: FeedKind.canvas.hint, text: $canvas)
        }
        Text("Learning Suite").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 4).padding(.top, 8)
        Say(FeedKind.learningSuite.help)
        ForEach($classes) { $c in
            if c.named {
                HStack(spacing: 10) {
                    Circle().fill(Ink.tint(c.color)).frame(width: 10, height: 10)
                    Text(c.name).foregroundStyle(Ink.ink).lineLimit(1).frame(width: 170, alignment: .leading)
                    FormField(hint: "Its feed link, if it uses Learning Suite", text: $c.feed)
                }.padding(.leading, 4)
            }
        }
        Say("All of this is optional. You can connect feeds later in Calendars and Import.")
    }

    @ViewBuilder private var finish: some View {
        VStack(alignment: .leading, spacing: 8) {
            if archive, !old.isEmpty { bullet("Archive \(Settle.many(old.count, "older class", "older classes"))") }
            bullet("Add \(Settle.many(named.count, "class", "classes")) to \(term): \(named.map(\.name).joined(separator: ", "))")
            if !start.isEmpty || !end.isEmpty { bullet("Save its dates: \([start, end].filter { !$0.isEmpty }.map { Day.format($0, "MMMMd") }.joined(separator: " to "))") }
            if !hasCanvas, !blank(canvas) { bullet("Connect your Canvas feed") }
            let n = named.filter { !blank($0.feed) }.count
            if n > 0 { bullet("Connect \(Settle.many(n, "Learning Suite feed"))") }
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 16))
        Text("New colors for the new semester?").font(.system(size: 15, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 4).padding(.top, 6)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(LookStore.shared.all) { p in PaletteCard(palette: p, on: Look.shared.palette.id == p.id) { LookStore.shared.pick(p) } }
        }
    }
    private func bullet(_ t: String) -> some View { Label { Text(t).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) } }
    private func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).isEmpty }

    // MARK: doing it

    private func progress(_ jobs: [Job]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(jobs) { j in
                HStack(alignment: .top, spacing: 12) {
                    Group {
                        if let ok = j.ok { Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").font(.system(size: 18)).foregroundStyle(ok ? Ink.accent : Ink.late) } else { ProgressView().controlSize(.small) }
                    }.frame(width: 22, height: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(j.ok == true ? j.did : j.doing).fontWeight(.semibold).foregroundStyle(Ink.ink)
                        if !j.detail.isEmpty { Text(j.detail).font(.callout).foregroundStyle(j.ok == false ? Ink.late : Ink.quiet) }
                    }.fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
            if done { FlowRow(spacing: 14, line: 8) { ForEach(store.classes.filter { $0.term == term }) { c in HStack(spacing: 7) { Circle().fill(Ink.tint(c.color)).frame(width: 11, height: 11); Text(c.name).foregroundStyle(Ink.ink) } } }.padding(.leading, 34) }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading).background(Ink.row, in: .rect(cornerRadius: 16))
    }
    private func begin(_ doing: String, _ did: String) -> Int { jobs = (jobs ?? []) + [Job(doing: doing, did: did)]; return jobs!.count - 1 }
    private func end(_ i: Int, _ ok: Bool, _ detail: String = "") { jobs?[i].ok = ok; jobs?[i].detail = detail }

    private func run() async {
        let olds = archive ? old : [], todo = named, term = term, a = start, b = self.end, was = saved
        jobs = []
        if !olds.isEmpty {
            let n = Settle.many(olds.count, "older class", "older classes"), i = begin("Archiving \(n)", "Archived \(n)"), ids = Set(olds.map(\.id))
            for t in Set(olds.map { $0.term ?? "" }).sorted() { await store.archiveSemester(t, archived: true) }
            let left = store.classes.contains { ids.contains($0.id) && $0.archived != true }
            end(i, !left, left ? "Some couldn't be archived. Try again in Semesters." : "")
        }
        let n = Settle.many(todo.count, "class", "classes"), i = begin("Adding \(n)", "Added \(n) to \(term)")
        var made: [UUID: ClassInfo] = [:], failed: [String] = []
        func t(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
        for c in todo {
            let site = t(c.site)
            let body: [String: Any] = ["name": t(c.name), "class_number": t(c.number), "color": c.color, "meeting_days": c.days.sorted().map { Self.dayNames[$0] }.joined(separator: ","), "start_time": c.from, "end_time": c.to,
                                       "professor": t(c.professor), "location": t(c.place), "room": t(c.room), "site_url": site.isEmpty || site.contains("://") ? site : "https://" + site, "term": term]
            if let k = await store.createClass(body) { made[c.id] = k } else { failed.append(t(c.name)) }
        }
        end(i, failed.isEmpty, failed.isEmpty ? "" : "Couldn't add \(failed.joined(separator: ", ")). Add \(failed.count == 1 ? "it" : "them") from the sidebar.")
        if !a.isEmpty || !b.isEmpty, a != was?.start_date ?? "" || b != was?.end_date ?? "" {
            let k = begin("Saving the dates", "Saved the dates")
            do { _ = try await store.saveTerm(term, ["start_date": a.isEmpty ? NSNull() : a as Any, "end_date": b.isEmpty ? NSNull() : b as Any]); end(k, true) }
            catch Store.TermError.other(let x) { end(k, false, x) } catch { end(k, false, "Couldn't save them. Add them in Semesters.") }
        }
        var links: [(what: String, kind: FeedKind, url: String, label: String, klass: String?)] = []
        if !hasCanvas, !blank(canvas) { links.append(("your Canvas feed", .canvas, canvas, "Canvas \(term)", nil)) }
        for c in todo where !blank(c.feed) { if let k = made[c.id] { links.append(("Learning Suite for \(k.name)", .learningSuite, c.feed, k.name, k.id)) } }
        for l in links {
            let j = begin("Connecting \(l.what)", "Connected \(l.what)")
            do { let r = try await FeedKind.connect(l.kind, url: l.url, label: l.label, classId: l.klass); end(j, r.ok, r.ok ? "\(Settle.many(r.added ?? 0, "assignment")) brought in." : r.summary) }
            catch { end(j, false, "\(error.localizedDescription) You can fix it in Calendars and Import.") }
        }
        // Messages about the parts that failed are already in the list.
        store.notice = nil
        await store.load(); store.semesterFilter = "current"; done = true
    }
}
