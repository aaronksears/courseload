import SwiftUI

/// The week: a row of days, and the day you pick, as a list or by the hour. Swipe the row for another week.
@available(iOS 26.0, *)
struct GlassWeek: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var calendars = Schedules.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage("week.showSunday", store: AppGroup.defaults) private var sunday = false
    @AppStorage("b.week.timeline") private var timeline = false
    @State private var day = Day.today
    @State private var pull = StripPull()
    @State private var wide: CGFloat = 370
    @State private var over: String?
    @State private var others = false
    /// "From other weeks" can be folded away, and stays that way.
    @AppStorage("b.week.others") private var showOthers = true

    private var start: String { router.weekStart ?? Day.weekStart(Day.today) }
    private func days(_ s: String) -> [String] { Array((0..<7).map { Day.add($0, to: s) }.dropFirst(sunday ? 0 : 1)) }
    private func landing(_ d: [String]) -> String { d.contains(Day.today) ? Day.today : d[0] }

    var body: some View {
        let film = Look.shared.backdrop.film, week = days(start), plan = WeekPlan(store.visibleAssignments, start: start, today: Day.today, sunday: sunday), mine = plan.byDay[day] ?? []
        GlassPage {
            HStack(alignment: .bottom) {
                GlassHead(title: span(week), line: calendars.who == "me" ? summary(plan) : calendars.who == "all" ? "Everyone's schedule together" : (calendars.others.first { $0.id == calendars.who }.map { ScheduleMath.first($0.name) + "'s schedule" } ?? "Their schedule"))
                Spacer(minLength: 0)
                if !week.contains(Day.today) { Button("This week") { withAnimation(.snappy) { router.weekStart = nil; day = Day.today } }.font(.subheadline.weight(.semibold)).buttonStyle(.glass) }
            }
            if !calendars.others.isEmpty {
                Picker("Whose schedule", selection: Binding(get: { calendars.who }, set: { calendars.chosen = $0 })) {
                    Text("Me").tag("me"); ForEach(calendars.others) { Text(ScheduleMath.first($0.name)).tag($0.id) }; Text(calendars.others.count > 1 ? "Everyone" : "Both").tag("all")
                }.pickerStyle(.segmented)
            }
            strip(week)
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day == Day.today ? "Today" : Day.format(day, "EEEE")).font(.title2.weight(.bold)).foregroundStyle(Ink.ink).accessibilityAddTraits(.isHeader)
                    if calendars.who == "me" { Text(count(mine)).font(.subheadline).foregroundStyle(Ink.quiet) }
                }
                Spacer()
                Picker("Show the day as", selection: $timeline) { Text("List").tag(false); Text("Timeline").tag(true) }.pickerStyle(.segmented).frame(width: 178)
            }.padding(.horizontal, film ? 14 : 4).padding(.vertical, film ? 10 : 0).background { if film { RoundedRectangle(cornerRadius: 20).fill(Ink.sheet) } }
            if calendars.who != "me" {
                Group { if timeline { SharedDayView(ids: calendars.ids, day: day) } else { SharedWeekView(ids: calendars.ids, days: [day]) } }.tint(Theme.accent)
            } else if timeline { GlassTimeline(day: day).id(day) } else { list(mine, week) }
        }
        .navigationBarTitleDisplayMode(.inline).toolbar { GlassTop() }
        .refreshable { await store.load(); await load(week) }
        .task(id: "\(week[0])|\(phase == .active)|\(calendars.version)") { if phase == .active { await load(week) } }
        .onChange(of: router.day, initial: true) { _, d in if let d { router.weekStart = Day.weekStart(d); day = d; router.day = nil } }
        .onChange(of: week) { if !week.contains(day) { day = landing(week) } }
        .onAppear { if !week.contains(day) { day = landing(week) } }
    }
    private func load(_ week: [String]) async { await calendars.loadPeople(); await calendars.loadEvents(from: week.first!, to: week.last!); await store.loadBlocks(from: week.first!, to: week.last!) }

    private func span(_ w: [String]) -> String { Day.format(w[0], "MMMMd") + " to " + Day.format(w.last!, w[0].prefix(7) == w.last!.prefix(7) ? "d" : "MMMd") }
    private func summary(_ p: WeekPlan) -> String {
        var s = p.all.isEmpty ? "Nothing planned this week" : p.left == 0 ? "All done this week" : "\(p.left) left to do, \(p.progress)% done"
        // Something hidden still counts.
        if !sunday { let n = store.visibleAssignments.filter { $0.plannedDate == start && !$0.isDone }.count; if n > 0 { s += ", \(n) on Sunday" } }
        return s
    }
    private func count(_ l: [Assignment]) -> String { let left = l.filter { !$0.isDone }.count, done = l.count - left; return l.isEmpty ? Day.format(day, "MMMMd") : done == 0 ? "\(left) left" : left == 0 ? "\(done) done" : "\(left) left, \(done) done" }

    // MARK: the row of days

    private func strip(_ week: [String]) -> some View {
        HStack(spacing: 0) { ForEach(week, id: \.self) { cell($0, live: true) } }
            .overlay { side(-1) }.overlay { side(1) }
            .modifier(StripOffset(pull: pull))
            .gesture(SidewaysPan(began: finish, changed: { pull.shift = $0 }, ended: letGo))
            .padding(4).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = $0 }
            .background(Ink.sheet, in: .rect(cornerRadius: 20)).clipShape(.rect(cornerRadius: 20))
            .accessibilityAction(named: "Previous week") { router.weekStart = Day.add(-7, to: start) }.accessibilityAction(named: "Next week") { router.weekStart = Day.add(7, to: start) }
            .sensoryFeedback(.selection, trigger: day)
    }
    private func side(_ n: Int) -> some View {
        let w = days(Day.add(7 * n, to: start)), on = landing(w)
        return HStack(spacing: 0) { ForEach(w, id: \.self) { cell($0, live: false, on: $0 == on) } }.offset(x: CGFloat(n) * wide).allowsHitTesting(false).accessibilityHidden(true)
    }
    @ViewBuilder private func cell(_ d: String, live: Bool, on: Bool = false) -> some View {
        let own = calendars.who == "me" || calendars.who == "all", work = own ? store.visibleAssignments.filter { $0.plannedDate == d } : [], todos = own ? Todo.on(d, store.todos) : [], chosen = live ? d == day : on, n = work.count + todos.count
        let face = VStack(spacing: 5) {
            Text(Day.format(d, "EEE")).font(.caption.weight(.semibold)).foregroundStyle(d == Day.today ? Ink.accent : Ink.quiet)
            Text(Day.format(d, "d")).font(.system(size: 20, weight: .bold)).foregroundStyle(d == Day.today && !chosen ? Ink.accent : Ink.ink)
            GlassDots(work: work, todos: todos)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge).frame(maxWidth: .infinity).padding(.vertical, 9)
        .background { RoundedRectangle(cornerRadius: 16).fill(over == d ? Ink.accent.opacity(0.22) : chosen ? Ink.row : .clear) }
        .overlay { if over == d { RoundedRectangle(cornerRadius: 16).strokeBorder(Ink.accent, lineWidth: 2) } }.contentShape(.rect)
        if live {
            Button { withAnimation(.snappy(duration: 0.22)) { day = d } } label: { face }.buttonStyle(.plain)
                .dropDestination(for: String.self) { ids, _ in ids.first.map { move($0, to: d) } ?? false } isTargeted: { hit in if hit { over = d } else if over == d { over = nil } }
                .accessibilityLabel("\(Day.format(d, "EEEEMMMMd")), \(n) planned").accessibilityAddTraits(chosen ? .isSelected : [])
        } else { face }
    }
    /// Far enough, or a quick flick, turns the week.
    private func letGo(_ speed: CGFloat?) {
        let ahead: CGFloat = pull.shift < 0 ? -1 : 1, turn = speed != nil && ((speed ?? 0) * ahead > 500 || (abs(pull.shift) > wide * 0.3 && speed! * ahead > -500)), goal = turn ? ahead * wide : 0, left = goal - pull.shift
        pull.turning = turn ? Int(-ahead) : 0; pull.count += 1; let this = pull.count
        withAnimation(.interpolatingSpring(duration: 0.32, bounce: 0, initialVelocity: abs(left) > 1 ? min(max((speed ?? 0) / left, 0), 12) : 0)) { pull.shift = goal } completion: { if pull.count == this { finish() } }
    }
    private func finish() {
        pull.count += 1
        guard pull.turning != 0 else { return }
        var still = Transaction(); still.disablesAnimations = true
        withTransaction(still) { let s = Day.add(7 * pull.turning, to: start); router.weekStart = s; day = landing(days(s)); pull.shift = 0; pull.turning = 0 }
    }

    // MARK: the list

    @ViewBuilder private func list(_ mine: [Assignment], _ week: [String]) -> some View {
        let events = calendars.events[day] ?? []
        if !events.isEmpty { VStack(spacing: 0) { ForEach(events) { e in HStack(spacing: 12) { Circle().fill(Ink.tint(e.color)).frame(width: 10, height: 10); Text(e.title).fontWeight(.medium).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 6); Text(e.time).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet) }.padding(.horizontal, 22).frame(minHeight: 46).accessibilityElement(children: .combine) } }.background(Ink.sheet, in: .rect(cornerRadius: 20)) }
        if mine.isEmpty { GlassEmpty("Nothing planned for this day.") } else { GlassRows(items: mine) { GlassWork($0) } }
        let away = store.visibleAssignments.filter { !week.contains($0.plannedDate) && !$0.isDone }.sorted { ($0.plannedDate, $0.title) < ($1.plannedDate, $1.title) }
        if !away.isEmpty {
            GlassPart("From other weeks", open: $showOthers) { if !showOthers { Text("\(away.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).accessibilityLabel("\(away.count) assignments") } else if away.count > 3 { Button(others ? "Show less" : "See all \(away.count)") { withAnimation(.snappy) { others.toggle() } }.font(.subheadline.weight(.medium)).foregroundStyle(Ink.accent) } } content: {
                GlassRows(items: others ? away : Array(away.prefix(3))) { a in
                    GlassWork(a) {
                        Button(day == Day.today ? "Do today" : "Do " + Day.format(day, "EEE")) { _ = move(a.id, to: day) }.font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent).buttonStyle(.glass).accessibilityLabel("Do \(a.title) on \(Day.format(day, "EEEE"))")
                    }
                }
            }
        }
        GlassPart("To-dos") { GlassTodos(list: Todo.on(day, store.todos), day: day) }
    }
    private func move(_ id: String, to d: String) -> Bool {
        over = nil
        if let t = store.todos.first(where: { $0.dragId == id }) { guard t.date != d else { return false }; Task { await store.updateTodo(t.id, ["date": d]) }; return true }
        guard let a = store.assignment(id), let p = WeekPlan.move(a, to: d) else { return false }
        Task {
            guard await store.update(id, p) else { return }
            if a.due_date < d { store.say("Moved to \(Day.format(d, "EEEE")). That's after it's due, \(Day.inline(a.due_date)).", action: "Undo") { Task { await store.update(id, WeekPlan.undo(p, on: a)) } } }
            else { store.say("Moved to \(d == Day.today ? "today" : Day.format(d, "EEEE")).", action: "Undo") { Task { await store.update(id, WeekPlan.undo(p, on: a)) } } }
        }
        return true
    }
}

/// How full a day is: one drop of ink for each thing on it.
struct GlassDots: View {
    var work: [Assignment], todos: [Todo]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let all = work.map { (Store.shared.klass($0.class_id)?.color, $0.isDone) } + todos.map { (Optional<String>.none, $0.isDone) }
        HStack(spacing: 1) {
            HStack(spacing: -5) { ForEach(Array(all.prefix(all.count > 4 ? 3 : 4).enumerated()), id: \.offset) { _, d in Circle().fill(Ink.tint(d.0).opacity(d.1 ? 0.3 : 0.9)).frame(width: 13, height: 13).blendMode(scheme == .dark ? .screen : .multiply) } }.compositingGroup()
            if all.count > 4 { Text("+\(all.count - 3)").font(.system(size: 10, weight: .semibold)).foregroundStyle(Ink.quiet) }
        }.frame(height: 13)
    }
}
