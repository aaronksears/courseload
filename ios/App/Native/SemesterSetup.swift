import SwiftUI
import UniformTypeIdentifiers

// Starting a semester (pages/SemesterSetup.jsx), school sync (components/SchoolSync.jsx),
// spreadsheet import and the end-of-semester download (SemesterExportCard.jsx).

// MARK: feeds

struct SyncResult: Decodable {
    var ok: Bool
    var error: String?
    var added: Int?
    var updated: Int?
    var skipped: Int?
    var classes_created: [String]?

    var summary: String {
        guard ok else { return error ?? "That link didn't work." }
        var s = "Synced: \(added ?? 0) new, \(updated ?? 0) updated."
        if let c = classes_created, !c.isEmpty { s += " New classes: \(c.joined(separator: ", "))." }
        if let k = skipped, k > 0 { s += " \(k) skipped." }
        return s
    }
}

struct SyncSource: Decodable, Identifiable {
    struct Course: Decodable, Identifiable {
        var course: String
        var class_id: String?
        var skip: Bool
        var count: Int
        var in_feed: Int
        var id: String { course }
    }
    struct LastRun: Decodable { var added: Int?; var updated: Int?; var skipped: Int?; var new_courses: [String]? }
    let id: String
    var kind: String
    var label: String
    var class_id: String?
    var last_synced_at: String?
    var last_status: String?
    var include_new: Bool
    var last_run: LastRun?
    var courses: [Course]
}

enum FeedKind: String, CaseIterable, Identifiable {
    case canvas = "canvas_feed", learningSuite = "learning_suite_feed", canvasAPI = "canvas_api"
    var id: String { rawValue }
    var name: String {
        switch self {
        case .canvas: "Canvas calendar feed"
        case .learningSuite: "Learning Suite course feed"
        case .canvasAPI: "Canvas access token"
        }
    }
    var help: String {
        switch self {
        case .canvas: "In Canvas, open Calendar and tap Calendar Feed (bottom right). Copy the link. One feed covers all your Canvas courses."
        case .learningSuite: "In Learning Suite, open a course, go to Schedule, tap Get iCalendar Feed and copy the link. Add one per course. Learning Suite refreshes it once a day."
        case .canvasAPI: "Optional, adds points and marks work you've submitted as done. In Canvas, go to Account, Settings, New Access Token. Your school may not allow student tokens."
        }
    }
    var urlLabel: String { self == .canvasAPI ? "Canvas address" : "Feed link" }
    var placeholder: String {
        switch self {
        case .canvas: "https://byu.instructure.com/feeds/calendars/user_….ics"
        case .learningSuite: "https://learningsuite.byu.edu/…"
        case .canvasAPI: "https://byu.instructure.com"
        }
    }
}

private func ago(_ iso: String?) -> String {
    guard let iso, let d = ISO8601DateFormatter.flexible(iso) else { return "never" }
    let mins = Int(Date().timeIntervalSince(d) / 60)
    if mins < 1 { return "just now" }
    if mins < 60 { return "\(mins) min ago" }
    let hrs = Int((Double(mins) / 60).rounded())
    return hrs < 24 ? "\(hrs) hr ago" : "\(Int((Double(hrs) / 24).rounded())) days ago"
}

private func plain(_ s: String, _ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : s)" }

// MARK: semester setup

struct SemesterSetupSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var appearance = Appearance.shared

    private static let seasons = ["Winter", "Spring", "Summer", "Fall"]
    private static let dayOptions = ["M", "Tu", "W", "Th", "F", "Sa", "Su"]
    private static let steps = ["Semester", "Classes", "Course feeds", "Look and finish"]

    struct NewClass: Identifiable {
        let id = UUID()
        var name = "", number = "", professor = "", location = "", room = "", site = "", lsFeed = ""
        var days: [String] = []
        var start: Date?, end: Date?
        var color: String
        var open = false
    }

    struct RunStep: Identifiable {
        let id = UUID()
        var label: String
        var doneLabel: String
        var state = "working"
        var detail = ""
    }

    @State private var step = 0
    @State private var season: String
    @State private var year: String
    @State private var start: Date?
    @State private var end: Date?
    @State private var archive = true
    @State private var classes = [NewClass(color: classColorChoices[0])]
    @State private var canvasFeed = ""
    @State private var sources: [SyncSource] = []
    @State private var run: [RunStep]?
    @State private var done = false

    init() {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        let m = c.month ?? 1, y = c.year ?? 2026
        let s: (String, Int) = m >= 11 ? ("Winter", y + 1) : m <= 2 ? ("Winter", y) : m <= 4 ? ("Spring", y) : m <= 6 ? ("Summer", y) : ("Fall", y)
        _season = State(initialValue: s.0)
        _year = State(initialValue: String(s.1))
    }

    private var term: String { "\(season) \(year)".trimmingCharacters(in: .whitespaces) }
    private var named: [NewClass] { classes.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty } }
    private var oldClasses: [ClassInfo] { store.classes.filter { $0.archived != true && ($0.term ?? "") != term } }
    private var oldTerms: [String] { Array(Set(oldClasses.map { $0.term ?? "" })).sorted() }
    private var savedTerm: TermInfo? { store.terms.first { $0.name == term } }
    private var hasCanvasFeed: Bool { sources.contains { $0.kind == FeedKind.canvas.rawValue } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.card) {
                    if let run { runView(run) } else { wizard }
                }
                .sheetInsets()
            }
            .scrollDismissesKeyboard(.interactively)
            .paperBackground()
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) { if run == nil { footer } }
            .task { sources = (try? await APIClient.shared?.get("/sync/sources", as: [SyncSource].self)) ?? [] }
            .onChange(of: term, initial: true) { _, _ in
                start = savedTerm?.start_date.flatMap(Day.date)
                end = savedTerm?.end_date.flatMap(Day.date)
            }
        }
        .presentationBackground(Theme.paper)
        .interactiveDismissDisabled(run != nil && !done)
    }

    // MARK: wizard

    @ViewBuilder private var wizard: some View {
        VStack(alignment: .leading, spacing: Space.subtitle) {
            PageHeader(eyebrow: "New semester", title: "Set up \(term.isEmpty ? "your semester" : term)")
            Text("Classes, course links, feeds and colors in one go. You can change any of it later.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
        }
        stepDots
        switch step {
        case 0: termStep
        case 1: classesStep
        case 2: feedsStep
        default: lookStep
        }
    }

    private var stepDots: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Self.steps.indices, id: \.self) { i in
                    let on = i == step, past = i < step
                    Button { step = i } label: {
                        HStack(spacing: 6) {
                            ZStack {
                                Circle().fill(on ? Theme.paper.opacity(0.2) : past ? Theme.accent : .clear)
                                Circle().strokeBorder(on || past ? .clear : Theme.line)
                                if past {
                                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.accentInk)
                                } else {
                                    Text("\(i + 1)").font(.system(size: 11, weight: .semibold))
                                }
                            }
                            .frame(width: 20, height: 20)
                            Text(Self.steps[i]).font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(on ? (PaletteStore.isGlass ? Theme.accentInk : Theme.paper) : past ? Theme.accent : Theme.ink.opacity(0.5))
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(on ? (PaletteStore.isGlass ? Theme.accent : Theme.ink) : past ? Theme.accent.opacity(0.15) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(i > 1 && named.isEmpty)
                    .accessibilityLabel("Step \(i + 1), \(Self.steps[i])")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .id(i)
                }
            }
        }
        .onChange(of: step) { _, now in withAnimation(.snappy) { proxy.scrollTo(now, anchor: .center) } }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button { if step > 0 { step -= 1 } else { dismiss() } } label: {
                Label(step > 0 ? "Back" : "Cancel", systemImage: "arrow.left")
            }
            .buttonStyle(.ghost(fullWidth: true))
            if step < Self.steps.count - 1 {
                Button { withAnimation(.snappy) { step += 1 } } label: {
                    HStack(spacing: 6) { Text("Next"); Image(systemName: "arrow.right") }
                }
                .buttonStyle(.primary(fullWidth: true))
                .disabled((step == 0 && year.count != 4) || (step == 1 && named.isEmpty))
            } else {
                Button { Task { await finish() } } label: { Label("Set it up", systemImage: "sparkles").lineLimit(1) }
                    .buttonStyle(.primary(fullWidth: true))
            }
        }
        .padding(.horizontal, Space.side).padding(.vertical, 12)
        .background { if !PaletteStore.isGlass { Theme.paper.opacity(0.96).ignoresSafeArea() } }
        .overlay(alignment: .top) { if !PaletteStore.isGlass { Divider().overlay(Theme.line) } }
    }

    private var termStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel("Which semester?")
                PillSegmented(selection: $season, options: Self.seasons.map { ($0, $0) })
                HStack {
                    Text("Year").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    TextField("Year", text: Binding(get: { year }, set: { year = String($0.filter(\.isNumber).prefix(4)) }))
                        .keyboardType(.numberPad).multilineTextAlignment(.center)
                        .frame(width: 90).modifier(InputFieldStyle(focused: false))
                }
                if store.termNames.contains(term) {
                    Text("You already have classes in \(term). New ones will join them.").font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                }
            }
            dateRow("First day of class", $start, min: nil)
            dateRow("Last day of class", $end, min: start)
            Text("These show what week it is on Home and list each class's lectures. Add finals and days off later from Settings > Terms.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            if !oldClasses.isEmpty {
                Toggle(isOn: $archive) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Archive last semester's \(plain("es", oldClasses.count, "class"))")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text("\(oldTerms.filter { !$0.isEmpty }.joined(separator: ", ").isEmpty ? "Classes without a term" : oldTerms.filter { !$0.isEmpty }.joined(separator: ", ")) will move to Archived, out of your planners. Nothing is deleted.")
                            .font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                }
                .tint(Theme.accent)
                .padding(14)
                .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
            }
        }
        .card(padding: 20)
    }

    private func dateRow(_ label: String, _ value: Binding<Date?>, min: Date?) -> some View {
        HStack {
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Spacer()
            if let v = value.wrappedValue {
                DatePicker(label, selection: Binding(get: { v }, set: { value.wrappedValue = $0 }),
                           in: (min ?? .distantPast)..., displayedComponents: .date)
                    .labelsHidden()
                Button { value.wrappedValue = nil } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(Theme.ink.opacity(0.35)).accessibilityLabel("Clear \(label.lowercased())")
            } else {
                Button("Set") { value.wrappedValue = min ?? Date() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                    .frame(minHeight: 40)
            }
        }
    }

    private var classesStep: some View {
        VStack(spacing: 12) {
            ForEach($classes) { $c in
                classCard($c, index: classes.firstIndex { $0.id == c.id } ?? 0)
            }
            Button {
                withAnimation(.snappy) { classes.append(NewClass(color: classColorChoices[classes.count % classColorChoices.count])) }
            } label: { Label("Add another class", systemImage: "plus") }
                .buttonStyle(.ghost(fullWidth: true))
            Text("Tip: include the class number. Canvas matches its courses to your classes by name or number.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).multilineTextAlignment(.center)
        }
    }

    private func classCard(_ c: Binding<NewClass>, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            InputField(label: "Class \(index + 1)", text: c.name, prompt: "Organic Chemistry II")
            InputField(label: "Number", text: c.number, prompt: "CHEM 352")
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("Meets")
                HStack(spacing: 5) {
                    ForEach(Self.dayOptions, id: \.self) { d in
                        let on = c.wrappedValue.days.contains(d)
                        Button {
                            if on { c.wrappedValue.days.removeAll { $0 == d } } else { c.wrappedValue.days.append(d) }
                        } label: {
                            Text(d).font(.caption.weight(.semibold))
                                .foregroundStyle(on ? Theme.accentInk : Theme.ink.opacity(0.65))
                                .frame(width: 40, height: 40)
                                .background(on ? Theme.accent : Theme.surface, in: Circle())
                                .overlay(Circle().strokeBorder(on ? .clear : Theme.line))
                        }
                        .buttonStyle(PressableStyle(scale: 0.92))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            HStack(spacing: 12) {
                timeField("From", c.start, fallback: "09:00")
                timeField("To", c.end, fallback: "09:50")
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("Color")
                FlowRow(spacing: 6, lineSpacing: 6) {
                    ForEach(classColorChoices, id: \.self) { col in
                        let on = c.wrappedValue.color.uppercased() == col.uppercased()
                        Button { c.wrappedValue.color = col } label: {
                            Circle().fill(Color(hex: col)).frame(width: 28, height: 28).padding(3)
                                .overlay(Circle().strokeBorder(on ? Color(hex: col) : .clear, lineWidth: 2))
                        }
                        .buttonStyle(PressableStyle(scale: 0.9))
                        .accessibilityLabel("Color \(col)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                    if #available(iOS 26.0, *), PaletteStore.isGlass { SoftSwatch(name: "Another color", hex: c.color, on: !classColorChoices.contains { $0.uppercased() == c.wrappedValue.color.uppercased() }) } else {
                    ColorPicker(selection: Binding(get: { Color(hex: c.wrappedValue.color) },
                                                   set: { c.wrappedValue.color = $0.hexString ?? c.wrappedValue.color }),
                                supportsOpacity: false) { EmptyView() }
                        .labelsHidden().frame(width: 34, height: 34)
                        .accessibilityLabel("Custom color") }
                }
            }
            HStack {
                Button { withAnimation(.snappy) { c.wrappedValue.open.toggle() } } label: {
                    Label(c.wrappedValue.open ? "Fewer details" : "Professor, room, course site",
                          systemImage: c.wrappedValue.open ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                        .frame(minHeight: 36)
                }
                .buttonStyle(.plain)
                Spacer()
                if classes.count > 1 {
                    Button { withAnimation(.snappy) { classes.removeAll { $0.id == c.wrappedValue.id } } } label: {
                        Label("Remove", systemImage: "trash").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.5))
                            .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                }
            }
            if c.wrappedValue.open {
                InputField(label: "Professor", text: c.professor, prompt: "Dr. Alvarez")
                HStack(spacing: 12) {
                    InputField(label: "Building", text: c.location, prompt: "Eyring Science Center")
                    InputField(label: "Room", text: c.room, prompt: "C215").frame(maxWidth: 110)
                }
                InputField(label: "Course site", text: c.site, prompt: "https://canvas.school.edu/courses/1234")
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        }
        .padding(18)
        .padding(.leading, 4)
        .background(Theme.surface)
        .overlay(alignment: .leading) { Rectangle().fill(Color(hex: c.wrappedValue.color)).frame(width: 6) }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .card(padding: 0)
    }

    private func timeField(_ label: String, _ value: Binding<Date?>, fallback: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            HStack {
                if let v = value.wrappedValue {
                    DatePicker(label, selection: Binding(get: { v }, set: { value.wrappedValue = $0 }), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Spacer(minLength: 0)
                } else {
                    Button("Set") { value.wrappedValue = QuickAddSheet.timeDate(fallback) }.foregroundStyle(Theme.accent)
                    Spacer()
                }
            }
            .modifier(InputFieldStyle(focused: false))
        }
    }

    private var feedsStep: some View {
        VStack(alignment: .leading, spacing: Space.card) {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Canvas", symbol: "link")
                if hasCanvasFeed {
                    Blurb("Your Canvas feed is already connected. It covers every course, so it will bring in \(term) assignments on its own.")
                } else {
                    Blurb(FeedKind.canvas.help)
                    feedField($canvasFeed, FeedKind.canvas.placeholder)
                }
            }
            .card(padding: 20)
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Learning Suite", symbol: "link")
                Blurb(FeedKind.learningSuite.help + " Leave any class empty if it doesn't use Learning Suite.")
                ForEach($classes) { $c in
                    if !c.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Circle().fill(Color(hex: c.color)).frame(width: 10, height: 10)
                                Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            }
                            feedField($c.lsFeed, FeedKind.learningSuite.placeholder)
                        }
                    }
                }
            }
            .card(padding: 20)
            Text("Feeds are optional. You can add them later in Settings > Canvas and Learning Suite.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }

    private func feedField(_ text: Binding<String>, _ prompt: String) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.ink.opacity(0.35)))
            .font(.subheadline)
            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            .modifier(InputFieldStyle(focused: false))
    }

    private var lookStep: some View {
        let dark = scheme == .dark
        let list = dark ? PaletteStore.darkChoices : PaletteStore.lightChoices
        let selected = dark ? appearance.darkId : appearance.lightId
        return VStack(alignment: .leading, spacing: Space.card) {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "A fresh look for a fresh semester?", symbol: "paintpalette")
                Blurb("Optional. Fonts and the \(dark ? "light" : "dark") palette are in Settings > Appearance.")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(list) { p in
                        let on = p.id == selected
                        Button {
                            if dark { appearance.darkId = p.id } else { appearance.lightId = p.id }
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 0) {
                                    ForEach([p.colors.paper, p.colors.surface, p.colors.accent, p.colors.bloom, p.colors.ink], id: \.self) {
                                        Rectangle().fill(Color(hex: $0))
                                    }
                                }
                                .frame(height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                Text(p.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            }
                            .padding(10)
                            .background(on ? Theme.accent.opacity(0.1) : Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Theme.accent : Theme.line, lineWidth: on ? 2 : 1))
                        }
                        .buttonStyle(PressableStyle(scale: 0.97))
                        .accessibilityLabel(p.name)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .card(padding: 20)
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Ready to go", symbol: "checklist")
                VStack(alignment: .leading, spacing: 8) {
                    if archive && !oldClasses.isEmpty { bullet("Archive \(plain("es", oldClasses.count, "class")) from last semester") }
                    bullet("Add \(plain("es", named.count, "class")) for \(term): \(named.map(\.name).joined(separator: ", "))")
                    if let s = start, let e = end { bullet("Set \(term) to run \(Day.format(Day.string(s), "EEEMMMd")) to \(Day.format(Day.string(e), "EEEMMMd"))") }
                    if !canvasFeed.trimmingCharacters(in: .whitespaces).isEmpty { bullet("Connect your Canvas feed") }
                    let ls = named.filter { !$0.lsFeed.trimmingCharacters(in: .whitespaces).isEmpty }.count
                    if ls > 0 { bullet("Connect \(plain("s", ls, "Learning Suite feed"))") }
                }
            }
            .card(padding: 20)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Theme.accent).frame(width: 6, height: 6).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
            Text(text).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
        }
    }

    // MARK: running it

    private func runView(_ steps: [RunStep]) -> some View {
        let problems = steps.contains { $0.state == "error" }
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: Space.eyebrow) {
                Eyebrow(term)
                Text(done ? (problems ? "Almost there" : "You're all set") : "Setting things up")
                    .displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink)
            }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(steps) { s in
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            Circle().fill(Theme.wash)
                            if s.state == "working" { ProgressView().controlSize(.small) }
                            else if s.state == "ok" { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.success) }
                            else { Image(systemName: "exclamationmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Theme.danger) }
                        }
                        .frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.state == "ok" ? s.doneLabel : s.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            if !s.detail.isEmpty {
                                Text(s.detail).font(.caption).foregroundStyle(s.state == "error" ? Theme.danger : Theme.ink.opacity(0.6))
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if done {
                Button { dismiss() } label: { HStack(spacing: 6) { Text("Go to Home"); Image(systemName: "arrow.right") } }
                    .buttonStyle(.primary(fullWidth: true))
                    .padding(.top, 8)
            }
        }
        .card(padding: 24)
    }

    private func push(_ label: String, _ doneLabel: String) -> Int {
        run = (run ?? []) + [RunStep(label: label, doneLabel: doneLabel)]
        return run!.count - 1
    }

    private func settle(_ i: Int, _ ok: Bool, _ detail: String = "") {
        run?[i].state = ok ? "ok" : "error"
        run?[i].detail = detail
    }

    private func finish() async {
        run = []
        let olds = oldClasses, oldTermNames = oldTerms, term = term, todo = named
        if archive && !olds.isEmpty {
            let n = plain("es", olds.count, "class")
            let i = push("Archiving \(n) from last semester", "Archived \(n) from last semester")
            for t in oldTermNames { await store.archiveSemester(t, archived: true) }
            let left = store.classes.filter { $0.archived != true && ($0.term ?? "") != term && olds.map(\.id).contains($0.id) }
            settle(i, left.isEmpty, left.isEmpty ? "" : "Some couldn't be archived. You can archive them from the semester menu.")
        }

        let n = plain("es", todo.count, "class")
        let i = push("Adding \(n) for \(term)", "Added \(n) for \(term)")
        var created: [UUID: ClassInfo] = [:]
        var failed: [String] = []
        for c in todo {
            let site = c.site.trimmingCharacters(in: .whitespaces)
            let body: [String: Any] = [
                "name": c.name.trimmingCharacters(in: .whitespaces),
                "class_number": c.number.trimmingCharacters(in: .whitespaces),
                "color": c.color,
                "meeting_days": Self.dayOptions.filter { c.days.contains($0) }.joined(separator: ","),
                "start_time": c.start.map { QuickAddSheet.hhmm.string(from: $0) } ?? "",
                "end_time": c.end.map { QuickAddSheet.hhmm.string(from: $0) } ?? "",
                "professor": c.professor.trimmingCharacters(in: .whitespaces),
                "location": c.location.trimmingCharacters(in: .whitespaces),
                "room": c.room.trimmingCharacters(in: .whitespaces),
                "site_url": site.isEmpty ? "" : (siteHref(site)?.absoluteString ?? ""),
                "term": term,
            ]
            if let made = await store.createClass(body) { created[c.id] = made } else { failed.append(c.name) }
        }
        settle(i, failed.isEmpty, failed.isEmpty ? "" : "Couldn't add \(failed.joined(separator: ", ")).")

        let s = start.map(Day.string), e = end.map(Day.string)
        if (s != nil || e != nil) && (s != savedTerm?.start_date || e != savedTerm?.end_date) {
            let k = push("Saving the dates for \(term)", "Saved the dates for \(term)")
            do {
                _ = try await store.saveTerm(term, ["start_date": s ?? NSNull(), "end_date": e ?? NSNull()])
                settle(k, true)
            } catch Store.TermError.other(let text) {
                settle(k, false, text)
            } catch {
                settle(k, false, "Couldn't save them. You can add them from Settings > Terms.")
            }
        }

        var feeds: [(what: String, body: [String: Any])] = []
        let canvas = canvasFeed.trimmingCharacters(in: .whitespaces)
        if !canvas.isEmpty { feeds.append(("your Canvas feed", ["kind": FeedKind.canvas.rawValue, "url": canvas, "label": "Canvas \(term)", "token": ""])) }
        for c in todo {
            let url = c.lsFeed.trimmingCharacters(in: .whitespaces)
            if !url.isEmpty, let made = created[c.id] {
                feeds.append(("Learning Suite for \(c.name)", ["kind": FeedKind.learningSuite.rawValue, "url": url, "class_id": made.id, "label": c.name, "token": ""]))
            }
        }
        for f in feeds {
            let j = push("Connecting \(f.what)", "Connected \(f.what)")
            do {
                guard let api = APIClient.shared else { throw APIError.offline }
                let r = try await api.send("POST", "/sync/sources", json: f.body)
                if r.ok, let result = try? JSONDecoder().decode(SyncResult.self, from: JSONSerialization.data(withJSONObject: r.dict["result"] ?? [:])) {
                    settle(j, result.ok, result.ok ? "\(plain("s", result.added ?? 0, "assignment")) brought in." : result.summary)
                } else {
                    settle(j, false, r.detail.isEmpty ? "That link didn't work. You can fix it in Settings > Canvas and Learning Suite." : r.detail)
                }
            } catch {
                settle(j, false, "That link didn't work. You can fix it in Settings > Canvas and Learning Suite.")
            }
        }

        await store.load()
        store.semesterFilter = "current"
        done = true
    }
}

// MARK: Canvas and Learning Suite

struct SchoolSyncPage: View {
    @EnvironmentObject var store: Store
    @State private var sources: [SyncSource]?
    @State private var open: String?
    @State private var busy: String?
    @State private var msg: (ok: Bool, text: String)?
    @State private var adding = false
    @State private var removing: SyncSource?
    @State private var skipping: (source: SyncSource, course: SyncSource.Course)?

    var body: some View {
        SettingsPage(title: "Canvas and Learning Suite") {
            VStack(alignment: .leading, spacing: 12) {
                Blurb("New and changed assignments come in automatically every few hours. Your progress, status and planner days are never overwritten.")
                if let sources {
                    if !sources.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(sources.enumerated()), id: \.element.id) { i, s in
                                if i > 0 { Divider().overlay(Theme.line) }
                                row(s)
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
                Button { adding = true } label: { Label("Connect a feed", systemImage: "plus") }
                    .buttonStyle(.ghost(fullWidth: true))
                if let msg { Note(msg.text, ok: msg.ok) }
            }
            .card(padding: 20)
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $adding) {
            ConnectFeedSheet { result in
                msg = (result.ok, result.summary)
                Task { await load(); await store.load() }
            }
        }
        .confirmationDialog("Stop syncing from \(removing?.label.isEmpty == false ? removing!.label : "this source")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible,
                            presenting: removing) { s in
            Button("Stop syncing", role: .destructive) {
                Task {
                    _ = try? await APIClient.shared?.ok("DELETE", "/sync/sources/\(s.id)")
                    await load()
                }
            }
        } message: { _ in Text("Assignments it already added will stay.") }
        .confirmationDialog("Stop syncing \(skipping?.course.course ?? "")",
                            isPresented: Binding(get: { skipping != nil }, set: { if !$0 { skipping = nil } }), titleVisibility: .visible,
                            presenting: skipping) { pair in
            Button("Remove its \(plain("s", pair.course.count, "assignment"))", role: .destructive) {
                Task { await setCourse(pair.source, pair.course, ["skip": true, "remove_existing": true]) }
            }
            Button("Keep them") { Task { await setCourse(pair.source, pair.course, ["skip": true, "remove_existing": false]) } }
        } message: { _ in Text("Anything you've started, finished or attached files to is kept either way.") }
    }

    private func row(_ s: SyncSource) -> some View {
        let klass = s.class_id.flatMap { store.klass($0)?.name }
        let error = s.last_status?.hasPrefix("Error") == true
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text((s.label.isEmpty ? FeedKind(rawValue: s.kind)?.name ?? s.kind : s.label) + (klass.map { ", \($0)" } ?? ""))
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text("Last sync \(ago(s.last_synced_at))" + (s.last_status.map { ", " + $0.replacingOccurrences(of: "^(OK|Error): ", with: "", options: .regularExpression) } ?? ""))
                        .font(.caption).foregroundStyle(error ? Theme.danger : Theme.ink.opacity(0.6)).lineLimit(2)
                }
                Spacer(minLength: 4)
                Button { Task { await runNow(s) } } label: {
                    Group { if busy == s.id { ProgressView() } else { Image(systemName: "arrow.clockwise") } }
                        .frame(width: 40, height: 40)
                }
                .foregroundStyle(Theme.ink.opacity(0.6))
                .accessibilityLabel("Sync now")
                Button { removing = s } label: { Image(systemName: "trash").frame(width: 40, height: 40) }
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .accessibilityLabel("Remove")
            }
            Button { withAnimation(.snappy) { open = open == s.id ? nil : s.id } } label: {
                Label(s.courses.isEmpty ? "Details" : "\(s.courses.filter { !$0.skip }.count) of \(s.courses.count) courses",
                      systemImage: open == s.id ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.65))
                    .padding(.horizontal, 12).frame(minHeight: 34)
                    .overlay(Capsule().strokeBorder(Theme.line))
            }
            .buttonStyle(.plain)
            if open == s.id { details(s) }
        }
        .padding(.vertical, 12)
    }

    private func details(_ s: SyncSource) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let last = s.last_run {
                Text("Last sync: \(last.added ?? 0) new, \(last.updated ?? 0) updated\((last.skipped ?? 0) > 0 ? ", \(last.skipped!) skipped" : "")."
                     + ((last.new_courses ?? []).isEmpty ? "" : " First seen: \(last.new_courses!.joined(separator: ", ")).")).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
            } else {
                Text("Sync it to see which courses this link brings in.").font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
            }
            ForEach(s.courses) { c in
                let key = "\(s.id)|\(c.course)"
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(get: { !c.skip }, set: { on in
                        if !on && c.count > 0 { skipping = (s, c) } else { Task { await setCourse(s, c, ["skip": !on]) } }
                    })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.course).font(.subheadline.weight(.semibold)).foregroundStyle(c.skip ? Theme.ink.opacity(0.45) : Theme.ink)
                                .strikethrough(c.skip)
                            Text(c.skip ? "Skipped" + (c.in_feed > 0 ? ", \(c.in_feed) in the feed" : "") : "\(plain("s", c.count, "assignment")) imported")
                                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                        }
                    }
                    .tint(Theme.accent)
                    .disabled(busy == key)
                    if !c.skip {
                        Menu {
                            ForEach(store.classes) { k in
                                Button(k.name + (k.archived == true ? " (archived)" : "")) { Task { await setCourse(s, c, ["class_id": k.id]) } }
                            }
                        } label: {
                            HStack {
                                Text(c.class_id.flatMap { store.klass($0)?.name } ?? "Choose a class")
                                    .foregroundStyle(Theme.ink.opacity(c.class_id == nil ? 0.5 : 1)).lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                            }
                            .font(.subheadline)
                            .modifier(InputFieldStyle(focused: false))
                        }
                        .accessibilityLabel("Class for \(c.course)")
                    }
                }
                .padding(.vertical, 4)
            }
            if s.kind != FeedKind.learningSuite.rawValue {
                Toggle(isOn: Binding(get: { s.include_new }, set: { v in Task { await includeNew(s, v) } })) {
                    Text("Automatically include courses that show up later").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.75))
                }
                .tint(Theme.accent)
            }
        }
        .padding(12)
        .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
    }

    private func load() async {
        sources = (try? await APIClient.shared?.get("/sync/sources", as: [SyncSource].self)) ?? sources ?? []
    }

    private func replace(_ src: SyncSource) {
        if let i = sources?.firstIndex(where: { $0.id == src.id }) { sources?[i] = src }
    }

    private func decode<T: Decodable>(_ any: Any?, _ t: T.Type) -> T? {
        guard let any, !(any is NSNull), let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
        return try? JSONDecoder().decode(t, from: data)
    }

    private func runNow(_ s: SyncSource) async {
        guard let api = APIClient.shared else { return }
        busy = s.id
        defer { busy = nil }
        msg = nil
        if let r = try? await api.ok("POST", "/sync/sources/\(s.id)/run") {
            if let src = decode(r.dict["source"], SyncSource.self) { replace(src) }
            if let res = decode(r.dict["result"], SyncResult.self) { msg = (res.ok, res.summary) }
            await store.load()
        }
    }

    private func includeNew(_ s: SyncSource, _ on: Bool) async {
        if let r = try? await APIClient.shared?.ok("PATCH", "/sync/sources/\(s.id)", json: ["include_new": on]),
           let src = try? r.decode(SyncSource.self) { replace(src) }
    }

    private func setCourse(_ s: SyncSource, _ c: SyncSource.Course, _ change: [String: Any]) async {
        guard let api = APIClient.shared else { return }
        busy = "\(s.id)|\(c.course)"
        defer { busy = nil }
        msg = nil
        var body = change
        body["course"] = c.course
        do {
            let r = try await api.ok("PATCH", "/sync/sources/\(s.id)/course", json: body)
            if let src = decode(r.dict["source"], SyncSource.self) { replace(src) }
            if let res = decode(r.dict["result"], SyncResult.self) { msg = (res.ok, res.summary) }
            else if let moved = r.dict["moved"] as? Int, moved > 0 { msg = (true, "Moved \(plain("s", moved, "assignment")).") }
            else if let removed = r.dict["removed"] as? Int, let kept = r.dict["kept"] as? Int, removed + kept > 0 {
                msg = (true, "Removed \(removed), kept \(kept) you'd already worked on.")
            }
            await store.load()
        } catch { msg = (false, errorText(error)) }
    }
}

private struct ConnectFeedSheet: View {
    var onDone: (SyncResult) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var kind = FeedKind.canvas
    @State private var url = ""
    @State private var token = ""
    @State private var classId = ""
    @State private var label = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Type")
                        Picker("Type", selection: $kind) { ForEach(FeedKind.allCases) { Text($0.name).tag($0) } }
                            .pickerStyle(.menu).tint(Theme.ink)
                        Text(kind.help).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                    }
                    InputField(label: kind.urlLabel, text: $url, prompt: kind.placeholder)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    if kind == .canvasAPI {
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel("Access token")
                            SecureField("Access token", text: $token).modifier(InputFieldStyle(focused: false))
                        }
                    }
                    if kind == .learningSuite {
                        VStack(alignment: .leading, spacing: 6) {
                            FieldLabel("Which class is this?")
                            Picker("Class", selection: $classId) {
                                Text("Create a new class from the name below").tag("")
                                ForEach(store.visibleClasses) { Text($0.name).tag($0.id) }
                            }
                            .pickerStyle(.menu).tint(Theme.ink)
                        }
                    }
                    InputField(label: "Name (optional)", text: $label, prompt: kind == .learningSuite ? "e.g. REL A 275" : "")
                    if let error { Note(error, ok: false) }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle("Connect a feed")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Connecting…" : "Connect") { Task { await add() } }
                        .fontWeight(.semibold)
                        .disabled(busy || url.trimmingCharacters(in: .whitespaces).isEmpty || (kind == .canvasAPI && token.isEmpty))
                }
            }
        }
        .presentationBackground(Theme.surface)
    }

    private func add() async {
        guard let api = APIClient.shared else { return }
        busy = true
        defer { busy = false }
        error = nil
        var body: [String: Any] = ["kind": kind.rawValue, "url": url.trimmingCharacters(in: .whitespaces),
                                   "token": token, "label": label.trimmingCharacters(in: .whitespaces)]
        body["class_id"] = kind == .learningSuite && !classId.isEmpty ? classId : NSNull()
        do {
            let r = try await api.ok("POST", "/sync/sources", json: body)
            let data = try JSONSerialization.data(withJSONObject: r.dict["result"] ?? [:])
            let result = try JSONDecoder().decode(SyncResult.self, from: data)
            onDone(result)
            dismiss()
        } catch { self.error = errorText(error) }
    }
}

// MARK: import and wrap up

struct ImportWrapUpPage: View {
    @EnvironmentObject var store: Store
    @State private var importing = false
    @State private var busy = false
    @State private var importMsg: (ok: Bool, text: String)?
    @State private var terms: [TermExport]?
    @State private var audio = true
    @State private var confirming: TermExport?
    @State private var msg: (ok: Bool, text: String)?
    @State private var downloading: String?
    @State private var shareFile: SharedFile?

    struct TermExport: Decodable, Identifiable {
        var term: String
        var archived: Bool
        var classes: Int
        var assignments: Int
        var lectures: Int
        var photos: Int
        var photo_bytes: Int64
        var file_bytes: Int64
        var audio_bytes: Int64
        var id: String { term }
    }

    var body: some View {
        SettingsPage(title: "Import and wrap up") {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Import from a spreadsheet", symbol: "tablecells")
                Blurb("Fill in the template in Excel, Google Sheets or Numbers, save it as CSV, and import it here. Use the class column to say which class each assignment belongs to. Importing the same sheet again only adds the new rows.")
                HStack(spacing: 8) {
                    Button { Task { await template() } } label: { Label("Template", systemImage: "arrow.down.doc") }
                        .buttonStyle(.ghost(fullWidth: true))
                        .disabled(downloading != nil)
                    Button { importing = true } label: { Label(busy ? "Importing…" : "Import CSV", systemImage: "square.and.arrow.down") }
                        .buttonStyle(.primary(fullWidth: true))
                        .disabled(busy)
                }
                if let importMsg { Note(importMsg.text, ok: importMsg.ok) }
            }
            .card(padding: 20)

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Wrap up a semester", symbol: "archivebox")
                Blurb("Download everything from a term as one zip, with a folder for each class: assignments as a spreadsheet, attached files, and each lecture's summary, transcript, audio and photos. Then delete the photos to free up space.")
                if let terms {
                    if terms.isEmpty { Blurb("No classes yet.") } else {
                        Toggle(isOn: $audio) {
                            Text("Include lecture audio (the biggest part)").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
                        }
                        .tint(Theme.accent)
                        ForEach(terms) { termRow($0) }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
                if let msg { Note(msg.text, ok: msg.ok) }
            }
            .card(padding: 20)
        }
        .task { await load() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            if case .success(let url) = result { Task { await importCSV(url) } }
        }
        .sheet(item: $shareFile) { ActivitySheet(items: [$0.url]) }
        .confirmationDialog("Delete \(plain("s", confirming?.photos ?? 0, "photo")) from \(confirming?.term ?? "")?",
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { t in
            Button("Delete photos", role: .destructive) { Task { await removePhotos(t) } }
        } message: { _ in Text("This can't be undone. Download the semester first if you want to keep them.") }
    }

    private func termRow(_ t: TermExport) -> some View {
        let size = t.file_bytes + t.photo_bytes + (audio ? t.audio_bytes : 0)
        var bits = [plain("es", t.classes, "class"), plain("s", t.assignments, "assignment"), plain("s", t.lectures, "lecture")]
        if t.photos > 0 { bits.append("\(plain("s", t.photos, "photo")) (\(bytes(t.photo_bytes)))") }
        if size > 0 { bits.append("about \(bytes(size))") }
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(t.term.isEmpty ? "No term" : t.term).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                if t.archived { Text("archived").font(.caption).foregroundStyle(Theme.ink.opacity(0.5)) }
            }
            Text(bits.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            HStack(spacing: 8) {
                Button { Task { await download(t) } } label: {
                    HStack(spacing: 6) {
                        if downloading == t.term { ProgressView() } else { Image(systemName: "arrow.down.circle") }
                        Text("Download")
                    }
                    .lineLimit(1)
                }
                .buttonStyle(.ghost(fullWidth: true))
                .disabled(downloading != nil)
                Button { confirming = t } label: { Label("Photos", systemImage: "trash").lineLimit(1) }
                    .accessibilityLabel("Delete photos from \(t.term)")
                    .buttonStyle(.danger(fullWidth: true))
                    .disabled(t.photos == 0)
            }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
    }

    private func load() async {
        terms = (try? await APIClient.shared?.get("/semester/terms", as: [TermExport].self)) ?? terms ?? []
    }

    /// Streams a download to a file (a semester with audio can be gigabytes), then offers it to share or save.
    private func fetch(_ path: String, query: [String: String], name: String) async throws -> URL {
        guard let api = APIClient.shared else { throw APIError.offline }
        let (tmp, resp) = try await APIClient.session.download(for: api.makeRequest("GET", path, query: query))
        guard let http = resp as? HTTPURLResponse, http.statusCode < 300 else {
            throw APIError.http((resp as? HTTPURLResponse)?.statusCode ?? 0, "The download didn't work.")
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        return dest
    }

    private func template() async {
        downloading = "template"
        defer { downloading = nil }
        do { shareFile = SharedFile(url: try await fetch("/import/csv-template", query: [:], name: "CourseLoad import template.csv")) }
        catch { importMsg = (false, errorText(error)) }
    }

    private func download(_ t: TermExport) async {
        downloading = t.term
        defer { downloading = nil }
        do {
            let url = try await fetch("/semester/export.zip", query: ["term": t.term, "audio": audio ? "true" : "false"],
                                      name: "\(t.term.isEmpty ? "No term" : t.term).zip")
            shareFile = SharedFile(url: url)
        } catch { msg = (false, errorText(error)) }
    }

    private func removePhotos(_ t: TermExport) async {
        guard let api = APIClient.shared else { return }
        do {
            let r = try await api.ok("DELETE", "/semester/photos", query: ["term": t.term])
            let n = r.dict["deleted"] as? Int ?? 0
            let freed = (r.dict["bytes"] as? NSNumber)?.int64Value ?? 0
            msg = (true, "Deleted \(plain("s", n, "photo")) from \(t.term) and freed \(bytes(freed)).")
            await load()
        } catch { msg = (false, errorText(error)) }
    }

    private func importCSV(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { importMsg = (false, "Couldn't read that file."); return }
        busy = true
        defer { busy = false }
        switch await store.importFile(classId: nil, filename: url.lastPathComponent, data: data) {
        case .success(let r):
            let made = r["created"] as? Int ?? 0
            var parts = ["Imported \(plain("s", made, "assignment"))."]
            if let c = r["classes_created"] as? [String], !c.isEmpty { parts.append("New classes: \(c.joined(separator: ", ")).") }
            if let d = r["duplicates_skipped"] as? Int, d > 0 { parts.append("\(d) already existed.") }
            if let e = r["errors"] as? [String], !e.isEmpty { parts.append("\(e.count) row(s) skipped: \(e.joined(separator: " "))") }
            importMsg = (true, parts.joined(separator: " "))
        case .failure(let e):
            importMsg = (false, errorText(e))
        }
    }
}
