import SwiftUI

@available(iOS 26.0, *)
struct GlassToday: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var calendars = Schedules.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage("home.showUpcomingTests", store: AppGroup.defaults) private var showTests = true
    @State private var doneTodos = false
    @State private var dating: TermEditorTarget?
    @Environment(\.pad) private var pad

    var body: some View {
        TimelineView(.everyMinute) { t in
            let today = Day.today, work = store.visibleAssignments, c = Calendar.current.dateComponents([.hour, .minute], from: t.date), now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            // Each assignment shows once: overdue, else on the day it's planned for.
            let late = work.filter { !$0.isDone && $0.due_date < today }.sorted { ($0.due_date, $0.title) < ($1.due_date, $1.title) }
            let mine = work.filter { $0.plannedDate == today && ($0.isDone || $0.due_date >= today) }.sorted(by: WeekPlan.order)
            let soon = work.filter { !$0.isDone && $0.plannedDate > today && $0.plannedDate <= Day.add(3, to: today) && $0.due_date >= today }.sorted { ($0.plannedDate, $0.title) < ($1.plannedDate, $1.title) }
            let plan = DayPlan(today, today: today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[today] ?? [], blocks: store.blocks(on: today), work: work)
            GlassPage {
                GlassHead(title: Day.format(today, "EEEEMMMMd"), line: line(mine, late, plan, now))
                if store.classes.isEmpty, store.loadedAt != nil { start } else {
                    AppUpdateBanner().tint(Theme.accent)
                    if !store.classes.isEmpty { semester }
                    GlassSides {
                    GlassPart("To do") { if mine.isEmpty { GlassEmpty("Nothing planned for today.") } else { GlassRows(items: mine) { GlassWork($0) } } }
                    if !late.isEmpty { GlassPart("Overdue") { GlassRows(items: late) { GlassWork($0) } } }
                    if !pad, !store.visibleClasses.isEmpty { GlassPart("Classes") { classes } }
                    if pad, !soon.isEmpty { GlassPart("Next three days") { GlassRows(items: soon) { GlassWork($0, dated: true) } } }
                    } right: {
                    if !plan.slots.isEmpty || !plan.allDay.isEmpty { GlassPart("Schedule") { schedule(plan, now) } } else if pad { GlassPart("Schedule") { GlassEmpty("Nothing on today.") } }
                    if !pad, !soon.isEmpty { GlassPart("Next three days") { GlassRows(items: soon) { GlassWork($0, dated: true) } } }
                    if showTests { tests(work, today) }
                    if pad { todos }
                    }
                }
                if !pad || store.classes.isEmpty { todos }
                if !pad, !work.isEmpty {
                    Button { router.push(GlassRoute.all) } label: { HStack { Text("All assignments").fontWeight(.semibold); Spacer(); Text("\(work.filter { !$0.isDone }.count) to do").foregroundStyle(Ink.quiet); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.quiet) }.foregroundStyle(Ink.ink).padding(.horizontal, 16).frame(minHeight: 56).background(Ink.row, in: .rect(cornerRadius: 20)).contentShape(.rect) }.buttonStyle(.plain).modifier(Perch("all"))
                }
            }
        }
        .modifier(EffectPage())
        .navigationBarTitleDisplayMode(.inline).toolbar { GlassTop() }
        .refreshable { await store.load(); await load(); await AppUpdates.shared.check(force: true) }
        .task { await AppUpdates.shared.check() }
        .task(id: "\(phase == .active)|\(calendars.version)") { if phase == .active { await load() } }
    }
    private func load() async {
        async let b: Void = store.loadBlocks(from: Day.today, to: Day.today)
        async let e: Void = calendars.loadEvents(from: Day.today, to: Day.today)
        _ = await (b, e)
    }
    private func line(_ mine: [Assignment], _ late: [Assignment], _ p: DayPlan, _ now: Int) -> String {
        if store.offline { return "Offline. Showing what's saved on this phone." }
        let left = mine.filter { !$0.isDone }.count
        var s = left == 0 ? (mine.isEmpty ? "Nothing to do today" : "Today is done") : "\(left) to do today"
        if !late.isEmpty { s += ", \(late.count) overdue" }
        if let n = p.slots.first(where: { $0.start > now && $0.kind != .block }) { s += ". \(n.title) at \(BlockTime.clock(n.start))" }
        return s + "."
    }
    private var semester: some View {
        let term = TermPick.pick(store.terms, filter: store.semesterFilter)
        return SemesterBar(term: term) { dating = term.map { .term($0.name) } ?? .new }.buttonStyle(.glass)
            .padding(16).background(Ink.row, in: .rect(cornerRadius: 20)).modifier(Perch("semester"))
            .sheet(item: $dating) { TermEditorSheet(target: $0) }
    }
    private var start: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No classes yet").font(.title3.weight(.bold)).foregroundStyle(Ink.ink)
            Button("Set Up a Semester") { router.sheet = .semester }.buttonStyle(.glassProminent).foregroundStyle(Ink.onAccent).controlSize(.large)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 20)).modifier(Perch("start"))
    }
    private var classes: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(store.visibleClasses) { k in
                    Button { router.push(NativeRoute.klass(k.id)) } label: {
                        VStack(spacing: 6) { GlassTile(klass: k); Text(k.class_number.flatMap { $0.isEmpty ? nil : $0 } ?? k.name).font(.caption2.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1) }.frame(width: 76).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityLabel(k.name)
                }
            }.padding(.horizontal, 8).padding(.vertical, 14).frame(minWidth: 0)
        }
        .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal).background(Ink.sheet, in: .rect(cornerRadius: 20)).clipShape(.rect(cornerRadius: 20))
    }
    private func schedule(_ p: DayPlan, _ now: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(p.allDay) { e in HStack(spacing: 12) { Circle().fill(Ink.tint(e.color)).frame(width: 10, height: 10); Text(e.title).foregroundStyle(Ink.ink); Spacer(minLength: 0); Text("All day").font(.subheadline).foregroundStyle(Ink.quiet) }.padding(.horizontal, 16).frame(minHeight: 48) }
            ForEach(p.slots) { s in
                let past = s.end <= now, on = s.start <= now && now < s.end
                if s.id != p.slots.first?.id || !p.allDay.isEmpty { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 116) }
                Button { router.day = Day.today; model.tab = .day } label: {
                    HStack(spacing: 11) {
                        Text(BlockTime.clock(s.start)).font(.subheadline.monospacedDigit().weight(on ? .semibold : .regular)).foregroundStyle(on ? Ink.accent : Ink.quiet).lineLimit(1).minimumScaleFactor(0.8).frame(width: 74, alignment: .trailing)
                        Circle().fill((s.hex.map { Ink.tint($0) } ?? Ink.quiet).opacity(past ? 0.6 : 1)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).fontWeight(.semibold).strikethrough(s.done).foregroundStyle(past || s.done ? Ink.quiet : Ink.ink).lineLimit(1)
                            Text(on ? "Now, until \(BlockTime.clock(s.end))" : [s.sub, BlockTime.duration(s.minutes)].filter { !$0.isEmpty }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 10).frame(minHeight: 60).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityHint("Opens the day's timeline")
            }
        }.background(Ink.row, in: .rect(cornerRadius: 20))
    }
    @ViewBuilder private func tests(_ work: [Assignment], _ today: String) -> some View {
        let next = Array(work.filter { ($0.kind == .exam || $0.kind == .quiz) && !$0.isDone && $0.due_date >= today && $0.due_date <= Day.add(30, to: today) }.sorted { StudyPlan.takeDay($0) < StudyPlan.takeDay($1) }.prefix(4))
        if !next.isEmpty {
            GlassPart("Tests coming up") {
                GlassRows(items: next, inset: 72) { a in
                    let n = max(0, Day.between(today, StudyPlan.takeDay(a))), k = store.klass(a.class_id), sessions = StudyPlan.sessions(a, in: store.assignments)
                    Button { router.openAssignment(a.id) } label: {
                        HStack(spacing: 14) {
                            ZStack { Circle().fill(Ink.tint(k?.color).opacity(0.24)); Text("\(n)").font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(Ink.ink) }.frame(width: 44, height: 44).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                                Text((n == 0 ? "Today" : n == 1 ? "Tomorrow" : "In \(n) days") + ", " + (k?.name ?? "")).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1)
                                if !sessions.isEmpty { Text("\(sessions.filter(\.isDone).count) of \(sessions.count) study sessions done").font(.subheadline).foregroundStyle(Ink.quiet) }
                            }
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 14).padding(.vertical, 10).contentShape(.rect)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    private var todos: some View {
        let done = Todo.done(store.todos)
        return GlassPart("To-dos") { if !done.isEmpty { Button(doneTodos ? "Hide done" : "\(done.count) done") { withAnimation(.snappy) { doneTodos.toggle() } }.font(.subheadline.weight(.medium)).foregroundStyle(Ink.accent) } } content: {
            GlassTodos(list: Todo.open(store.todos) + (doneTodos ? done : []), day: nil, dated: true)
        }
    }
}

/// Every assignment: what's left, what's done, or a month at a time.
@available(iOS 26.0, *)
struct GlassAll: View {
    @EnvironmentObject private var store: Store
    @State private var show = "open"
    @Environment(\.pad) private var pad
    var body: some View {
        let all = store.visibleAssignments, list = all.filter { $0.isDone == (show == "done") }.sorted { show == "done" ? $0.due_date > $1.due_date : ($0.due_date, $0.title) < ($1.due_date, $1.title) }
        GlassPage {
            GlassHead(title: "Assignments", line: "\(all.filter { !$0.isDone }.count) to do, \(all.filter(\.isDone).count) done")
            Picker("Show", selection: $show) { Text("To Do").tag("open"); Text("Done").tag("done"); Text("Month").tag("month") }.pickerStyle(.segmented).frame(maxWidth: pad ? 480 : .infinity)
            if show == "month" { MonthCalendar(assignments: all).tint(Theme.accent) } else {
                if !pad, show == "open", !all.isEmpty { WorkloadHeatmap(assignments: all).tint(Theme.accent) }
                GlassSides(side: pad && show == "open" && !all.isEmpty ? 400 : 0) {
                if list.isEmpty { GlassEmpty(show == "done" ? "Nothing finished yet." : "All caught up.") } else {
                    LazyVStack(spacing: 0) { ForEach(list) { a in if a.id != list.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 54) }; GlassWork(a, dated: true) } }.background(Ink.row, in: .rect(cornerRadius: 20))
                }
                } right: { if pad, show == "open", !all.isEmpty { WorkloadHeatmap(assignments: all).tint(Theme.accent) } }
            }
        }
        .navigationBarTitleDisplayMode(.inline).toolbar { if pad { GlassTop() } }
    }
}
