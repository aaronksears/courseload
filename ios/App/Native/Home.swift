import SwiftUI

/// Home tab: the web app's phone dashboard (frontend/src/touch/TouchDashboard.jsx).
/// Greeting, this term, your classes, to-dos, upcoming tests, overdue, this week, the
/// semester workload, and every assignment (to do, done, or a month calendar).
struct HomeScreen: View {
    @AppStorage("home.showUpcomingTests", store: AppGroup.defaults) private var showTests = true
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var router: Router
    @AppStorage("home.weekOpen", store: AppGroup.defaults) private var weekOpen = true
    @AppStorage("home.weekDateMode", store: AppGroup.defaults) private var dateMode = "due_date"
    @State private var allView = "open"
    @ObservedObject private var schedules = Schedules.shared
    @Environment(\.scenePhase) private var phase

    private var today: String { Day.today }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.section, pinnedViews: []) {
                header
                // Left out entirely on a day without events, so there is no gap.
                if let events = schedules.events[Day.today], !events.isEmpty { TodayEventsCard(events: events) }
                if store.classes.isEmpty && store.loadedAt != nil {
                    noClasses
                    TodoCard()
                } else {
                    AppUpdateBanner()
                    CurrentTermCard()
                    classesStrip
                    TodoCard()
                    if showTests { UpcomingTestsStrip() }
                    if !overdue.isEmpty { overdueSection }
                    weekSection
                    if !store.visibleAssignments.isEmpty { WorkloadHeatmap(assignments: store.visibleAssignments) }
                    allSection
                }
            }
            .pageInsets()
            .padding(.bottom, 32)
        }
        .refreshable { await store.load(); await schedules.loadEvents(from: Day.today, to: Day.today); await AppUpdates.shared.check(force: true) }
        .task { await AppUpdates.shared.check() }
        .task(id: phase) { if phase == .active { await schedules.loadEvents(from: Day.today, to: Day.today) } }
        .paperBackground()
    }

    // MARK: header

    private var header: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let greeting = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        let first = model.userName.split(separator: " ").first.map(String.init) ?? ""
        let left = upcoming.filter { !$0.isDone }.count
        return VStack(alignment: .leading, spacing: Space.subtitle) {
            PageHeader(eyebrow: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()),
                       title: first.isEmpty ? greeting : "\(greeting), \(first)")
            if !store.classes.isEmpty {
                (Text("\(left) left this week")
                 + (overdue.isEmpty ? Text("") : Text(" · \(overdue.count) overdue").fontWeight(.semibold).foregroundColor(Theme.danger)))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
        }
    }

    private var noClasses: some View {
        VStack(spacing: 12) {
            Image(systemName: "book").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.accent)
            Text("No classes yet").displayFont(24).foregroundStyle(Theme.ink)
            Text("Add your first class to start tracking readings, homework and exams for it.")
                .font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            Button { router.sheet = .semester } label: { Label("Set up a semester", systemImage: "sparkles") }
                .buttonStyle(.primary(fullWidth: true)).padding(.top, 6)
        }
        .padding(.vertical, 28)
        .card()
    }

    // MARK: classes

    private var classesStrip: some View {
        VStack(alignment: .leading, spacing: Space.heading) {
            SectionTitle("Your classes")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(store.visibleClasses) { c in
                        let open = store.assignments.filter { $0.class_id == c.id && !$0.isDone }.count
                        Button { router.push(NativeRoute.klass(c.id)) } label: {
                            HStack(spacing: 12) {
                                Capsule().fill(Color(hex: c.color)).frame(width: 6, height: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                    Text("\(open) open").font(.caption).foregroundStyle(Theme.muted)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.4))
                            }
                            .frame(width: 190, alignment: .leading)
                            .card(padding: 14, radius: 18)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .padding(.horizontal, -16)
            .padding(.vertical, -14)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    // MARK: overdue

    private var overdue: [Assignment] {
        store.visibleAssignments.filter { !$0.isDone && $0.due_date < today }.sorted { $0.due_date < $1.due_date }
    }

    private var overdueSection: some View {
        VStack(alignment: .leading, spacing: Space.heading) {
            SectionTitle("Overdue", color: Theme.danger)
            ForEach(overdue) { row($0) }
        }
    }

    // MARK: this week

    private func dateOf(_ a: Assignment) -> String {
        dateMode == "preferred_date" ? (a.preferred_date ?? a.due_date) : a.due_date
    }

    private var upcoming: [Assignment] {
        let from = Day.weekStart(today), to = Day.add(6, to: from)
        return store.visibleAssignments
            .filter { let d = dateOf($0); return d >= from && d <= to }
            .sorted { (dateOf($0), $0.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99") < (dateOf($1), $1.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99") }
    }

    private var weekSection: some View {
        VStack(alignment: .leading, spacing: Space.heading) {
            Button { withAnimation(.snappy) { weekOpen.toggle() } } label: {
                HStack {
                    SectionTitle("This week")
                    Spacer()
                    Text(weekOpen ? "Hide" : "\(upcoming.filter { !$0.isDone }.count) to do")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                    Image(systemName: "chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.muted)
                        .rotationEffect(.degrees(weekOpen ? 180 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(weekOpen ? "Expanded" : "Collapsed")

            if weekOpen {
                PillSegmented(selection: $dateMode, options: [("due_date", "Due date"), ("preferred_date", "My planned date")])
                if upcoming.isEmpty {
                    Text("Nothing due this week. Enjoy the breather.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 26).card()
                } else {
                    ForEach(groupByDay(upcoming), id: \.0) { day, items in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(dayLabel(day).uppercased())
                                .font(.caption.weight(.semibold)).tracking(1.1).foregroundStyle(Theme.muted)
                            ForEach(items) { row($0, showDate: false) }
                        }
                    }
                }
            }
        }
    }

    private func groupByDay(_ list: [Assignment]) -> [(String, [Assignment])] {
        var out: [(String, [Assignment])] = []
        for a in list {
            let d = dateOf(a)
            if let last = out.last, last.0 == d { out[out.count - 1].1.append(a) } else { out.append((d, [a])) }
        }
        return out
    }

    private func dayLabel(_ d: String) -> String {
        switch Day.between(today, d) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return Day.format(d, "EEEEMMMMd")
        }
    }

    // MARK: all assignments

    private var allSection: some View {
        VStack(alignment: .leading, spacing: Space.heading) {
            SectionTitle("All assignments")
            PillSegmented(selection: $allView, options: [("open", "To do"), ("done", "Done"), ("calendar", "Calendar")])
            if allView == "calendar" {
                MonthCalendar(assignments: store.visibleAssignments)
            } else {
                let list = store.visibleAssignments
                    .filter { allView == "done" ? $0.isDone : !$0.isDone }
                    .sorted { ($0.due_date, $0.due_time ?? "") < ($1.due_date, $1.due_time ?? "") }
                if list.isEmpty {
                    Text(allView == "done" ? "Nothing finished yet." : "All caught up.")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).padding(.vertical, 26).card()
                } else {
                    ForEach(list) { row($0) }
                }
            }
        }
    }

    private func row(_ a: Assignment, showDate: Bool = true) -> some View {
        AssignmentRow(data: store.row(a, showDate: showDate),
                      onStatus: { s in Task { await store.setStatus(a.id, s) } },
                      onOpen: { router.openAssignment(a.id) })
            .contextMenu { AssignmentMenu(assignment: a) }
    }
}

/// A section heading in the display font (h2.font-display.text-2xl).
struct SectionTitle: View {
    var text: String
    var color: Color = Theme.ink
    init(_ text: String, color: Color = Theme.ink) { self.text = text; self.color = color }
    var body: some View {
        Text(text).displayFont(24, relativeTo: .title2).foregroundStyle(color)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Long-press actions on an assignment row.
struct AssignmentMenu: View {
    var assignment: Assignment
    @EnvironmentObject var store: Store

    var body: some View {
        ForEach(WorkStatus.allCases) { s in
            Button { Task { await store.setStatus(assignment.id, s) } } label: {
                Label(s.label, systemImage: s == .done ? "checkmark.circle" : s == .inProgress ? "circle.lefthalf.filled" : "circle")
            }
            .disabled(assignment.workStatus == s)
        }
        Divider()
        Button { Task { await store.update(assignment.id, ["scheduled_date": Day.today]) } } label: {
            Label("Plan for today", systemImage: "sun.max")
        }
        Button { Task { await store.update(assignment.id, ["scheduled_date": Day.add(1, to: Day.today)]) } } label: {
            Label("Plan for tomorrow", systemImage: "sunrise")
        }
    }
}

// MARK: upcoming tests

/// Exams and quizzes in the next 14 days, with countdowns and study progress (UpcomingTests.jsx).
struct UpcomingTestsStrip: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tests = store.visibleAssignments.compactMap { a -> (Assignment, Int)? in
            guard Store.countdown(a) != nil else { return nil }
            let take = (a.scheduled_date.map { $0 <= a.due_date ? $0 : a.due_date }) ?? a.due_date
            let days = Day.between(Day.today, take)
            return days <= 14 ? (a, days) : nil
        }.sorted { $0.1 < $1.1 }
        if !tests.isEmpty {
            VStack(alignment: .leading, spacing: Space.heading) {
                SectionTitle("Upcoming tests")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(tests, id: \.0.id) { a, days in card(a, days) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                }
                .padding(.horizontal, -16).padding(.vertical, -14)
            }
        }
    }

    private func card(_ a: Assignment, _ days: Int) -> some View {
        let c = store.klass(a.class_id)
        let sessions = store.assignments.filter { $0.study_for_id == a.id }
        let done = sessions.filter(\.isDone).count
        let take = (a.scheduled_date.map { $0 <= a.due_date ? $0 : a.due_date }) ?? a.due_date
        let flexible = take != a.due_date
        let word = flexible ? "Taking" : a.kind == .quiz ? "Quiz" : "Exam"
        let when = days == 0 ? "today" : days == 1 ? "tomorrow" : flexible ? "\(Day.format(take, "EEE")) (in \(days) days)" : "in \(days) days"
        let tone: AssignmentRowData.Countdown.Tone = days <= 1 ? .urgent : days <= 3 ? .soon : .calm
        let color: Color = tone == .urgent ? Theme.danger : tone == .soon ? Color(hex: "#B47F1C") : Theme.ink.opacity(0.7)
        return Button { router.openAssignment(a.id) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: c?.color)).frame(width: 8, height: 8)
                    Text((c?.name ?? "").uppercased()).font(.caption2.weight(.semibold)).tracking(0.8)
                        .foregroundStyle(Theme.ink.opacity(0.65)).lineLimit(1)
                }
                Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text("\(word) \(when)")
                    .font(.caption2.weight(.semibold)).foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((tone == .calm ? Theme.ink.opacity(0.06) : color.opacity(0.13)), in: Capsule())
                if flexible { Text("Window closes \(Day.format(a.due_date, "EEEMMMd"))").font(.caption2).foregroundStyle(Theme.muted) }
                Spacer(minLength: 0)
                if sessions.isEmpty {
                    Label("Make a plan · \(Day.format(take, "EEEMMMd"))", systemImage: "sparkles")
                        .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(done) of \(sessions.count) sessions done").font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
                        GeometryReader { g in
                            Capsule().fill(Theme.wash).overlay(alignment: .leading) {
                                Capsule().fill(a.kind.tint(scheme)).frame(width: g.size.width * CGFloat(done) / CGFloat(max(1, sessions.count)))
                            }
                        }
                        .frame(height: 6)
                    }
                }
            }
            .frame(width: 210, height: 150, alignment: .topLeading)
            .card(padding: 16)
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: workload heatmap

/// What's due each day across the semester, weighted so exams and projects count
/// more, with a bar per week on top (WorkloadHeatmap.jsx). Tap a week to plan it.
struct WorkloadHeatmap: View {
    var assignments: [Assignment]
    @EnvironmentObject var model: AppModel
    @State private var picked: Int?
    @State private var boxWidth: CGFloat = 330

    private static let weight: [String: Double] = ["exam": 3, "project": 3, "quiz": 1.5, "homework": 1, "reading": 0.75, "other": 1]
    private static let alpha: [Double] = [0, 0.18, 0.4, 0.65, 0.92]

    private struct Week { var start: String; var total: Double; var days: [Double]; var count: Int }

    private var weeks: [Week] {
        let today = Day.today
        let dates = assignments.map(\.due_date) + [today]
        guard let lo = dates.min(), let hi = dates.max() else { return [] }
        let first = Day.weekStart(lo)
        let n = min(Day.between(first, hi) / 7 + 1, 30)
        var byDay: [String: [Assignment]] = [:]
        for a in assignments { byDay[a.due_date, default: []].append(a) }
        return (0..<n).map { w in
            let start = Day.add(w * 7, to: first)
            let days = (0..<7).map { d in (byDay[Day.add(d, to: start)] ?? []).reduce(0) { $0 + (Self.weight[$1.type] ?? 1) } }
            let count = (0..<7).reduce(0) { $0 + (byDay[Day.add($1, to: start)]?.count ?? 0) }
            return Week(start: start, total: days.reduce(0, +), days: days, count: count)
        }
    }

    private func level(_ v: Double, _ max: Double) -> Int {
        guard v > 0, max > 0 else { return 0 }
        let r = v / max
        return r > 0.75 ? 4 : r > 0.5 ? 3 : r > 0.25 ? 2 : 1
    }

    var body: some View {
        let weeks = self.weeks
        let maxDay = weeks.flatMap(\.days).max() ?? 0
        let maxWeek = weeks.map(\.total).max() ?? 0
        let thisWeek = Day.weekStart(Day.today)
        let heavy = Set(weeks.filter { $0.start >= thisWeek && $0.total > 0 }.sorted { $0.total > $1.total }
            .prefix(3).filter { $0.total >= maxWeek * 0.6 }.map(\.start))
        let sundayUsed = weeks.contains { $0.days[0] > 0 }
        let rows = sundayUsed ? Array(0..<7) : Array(1..<7)
        let gap: CGFloat = 4, barH: CGFloat = 44
        // Week columns stretch to fill the card (at least 16pt); a long semester scrolls.
        let cellW = max(16, min(44, floor((boxWidth - 30) / CGFloat(max(1, weeks.count))) - gap))
        let cell: CGFloat = 16

        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Semester workload").displayFont(24, relativeTo: .title2).foregroundStyle(Theme.ink)
                Text("What's due each day, weighted so exams and projects count more. Tap a week to plan it.")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: gap) {
                        VStack(alignment: .leading, spacing: gap) {
                            Color.clear.frame(width: 26, height: barH + 20)
                            ForEach(rows, id: \.self) { d in
                                Text(["S", "M", "T", "W", "T", "F", "S"][d]).font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.ink.opacity(0.5)).frame(width: 26, height: cell, alignment: .leading)
                            }
                        }
                        ForEach(weeks.indices, id: \.self) { i in
                            let wk = weeks[i]
                            let h = wk.total > 0 ? max(3, CGFloat(wk.total / maxWeek) * (barH - 6)) : 0
                            let current = wk.start == thisWeek
                            Button { picked = i } label: {
                                VStack(spacing: gap) {
                                    VStack(spacing: 3) {
                                        Spacer(minLength: 0)
                                        RoundedRectangle(cornerRadius: 3).fill(heavy.contains(wk.start) ? Theme.bloom : Theme.accent.opacity(0.55))
                                            .frame(width: min(cellW - 2, 22), height: h)
                                        RoundedRectangle(cornerRadius: 1).fill(current ? Theme.ink.opacity(0.6) : .clear).frame(width: cellW, height: 2)
                                    }
                                    .frame(height: barH)
                                    Text(monthLabel(i, weeks)).font(.system(size: 9, weight: .semibold))
                                        .foregroundStyle(Theme.ink.opacity(0.55)).fixedSize().frame(width: cellW, height: 16, alignment: .leading)
                                    ForEach(rows, id: \.self) { d in
                                        let lvl = level(wk.days[d], maxDay)
                                        let isToday = Day.add(d, to: wk.start) == Day.today
                                        RoundedRectangle(cornerRadius: 4)
                                            .fill(lvl == 0 ? Theme.wash : Theme.accent.opacity(Self.alpha[lvl]))
                                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isToday ? Theme.ink.opacity(0.55) : .clear, lineWidth: 1.5))
                                            .frame(width: cellW, height: cell)
                                    }
                                }
                                .padding(.vertical, 1)
                                .background(picked == i ? Theme.ink.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 5))
                            }
                            .buttonStyle(.plain)
                            .id(i)
                            .accessibilityLabel("Week of \(Day.format(wk.start, "MMMd")): \(wk.count) due")
                        }
                    }
                }
                .onAppear {
                    if let i = weeks.firstIndex(where: { $0.start == thisWeek }) { proxy.scrollTo(i, anchor: .center) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boxWidth = $0 }
            HStack(spacing: 5) {
                Text("Lighter")
                ForEach(0..<5) { l in
                    RoundedRectangle(cornerRadius: 3).fill(l == 0 ? Theme.wash : Theme.accent.opacity(Self.alpha[l])).frame(width: 11, height: 11)
                }
                Text("Heavier")
                Spacer()
                if let i = picked, i < weeks.count {
                    Button {
                        Router.shared.weekStart = weeks[i].start
                        model.tab = .week
                    } label: {
                        Label("Plan week of \(Day.format(weeks[i].start, "MMMd"))", systemImage: "arrow.right")
                            .labelStyle(TrailingIconLabel())
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                }
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(Theme.muted)
        }
        .card()
    }

    private func monthLabel(_ i: Int, _ weeks: [Week]) -> String {
        let m = Day.format(Day.add(6, to: weeks[i].start), "MMM")
        if i == 0 { return m }
        return Day.format(Day.add(6, to: weeks[i - 1].start), "MMM") == m ? "" : m
    }
}

struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

// MARK: month calendar

/// A month of due dates (CalendarMonth.jsx): dots in the class color, tap a day to
/// see what's due.
struct MonthCalendar: View {
    var assignments: [Assignment]
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @State private var month: String = String(Day.today.prefix(7)) + "-01"
    @State private var selected: String? = Day.today

    var body: some View {
        let first = month
        let start = Day.weekStart(first)
        let nextMonth = Day.date(first).flatMap { Calendar.current.date(byAdding: .month, value: 1, to: $0) }.map(Day.string) ?? first
        let lastDay = Day.add(-1, to: nextMonth)
        let cells = (Day.between(start, Day.weekStart(lastDay)) / 7 + 1) * 7
        var byDate: [String: [Assignment]] = [:]
        for a in assignments { byDate[a.due_date, default: []].append(a) }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(Day.format(first, "MMMMyyyy")).displayFont(20).foregroundStyle(Theme.ink)
                Spacer()
                RoundIconButton(symbol: "chevron.left", label: "Previous month") { shift(-1) }
                Button("Today") { month = String(Day.today.prefix(7)) + "-01"; selected = Day.today }
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                RoundIconButton(symbol: "chevron.right", label: "Next month") { shift(1) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], id: \.self) { name in
                    Text(name.uppercased())
                        .font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(Theme.muted)
                }
                ForEach((0..<cells).map { Day.add($0, to: start) }, id: \.self) { d in
                    let inMonth = d >= first && d <= lastDay
                    let items = byDate[d] ?? []
                    let isToday = d == Day.today
                    Button { selected = d } label: {
                        VStack(spacing: 3) {
                            Text(String(Int(d.suffix(2)) ?? 0))
                                .font(.footnote.weight(isToday ? .bold : .medium))
                                .foregroundStyle(isToday ? Theme.accentInk : inMonth ? Theme.ink : Theme.ink.opacity(0.3))
                                .frame(width: 26, height: 26)
                                .background(isToday ? Theme.accent : .clear, in: Circle())
                            HStack(spacing: 2) {
                                ForEach(items.prefix(3)) { a in
                                    Circle().fill(Color(hex: store.klass(a.class_id)?.color)).frame(width: 5, height: 5)
                                        .opacity(a.isDone ? 0.35 : 1)
                                }
                            }
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selected == d ? Theme.wash : .clear, in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(Day.format(d, "MMMMd")), \(items.count) due")
                }
            }
            if let s = selected {
                let items = (byDate[s] ?? []).sorted { ($0.due_time ?? "") < ($1.due_time ?? "") }
                VStack(alignment: .leading, spacing: 8) {
                    Text(Day.pretty(s).uppercased()).font(.caption.weight(.semibold)).tracking(1.1).foregroundStyle(Theme.muted)
                    if items.isEmpty {
                        Text("Nothing due.").font(.subheadline).foregroundStyle(Theme.muted)
                    }
                    ForEach(items) { a in
                        AssignmentRow(data: store.row(a, showDate: false),
                                      onStatus: { st in Task { await store.setStatus(a.id, st) } },
                                      onOpen: { router.openAssignment(a.id) })
                    }
                }
                .padding(.top, 4)
            }
        }
        .card()
    }

    private func shift(_ n: Int) {
        if let d = Day.date(month), let m = Calendar.current.date(byAdding: .month, value: n, to: d) {
            month = Day.string(m)
            selected = nil
        }
    }
}
