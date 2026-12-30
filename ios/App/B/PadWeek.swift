import SwiftUI

/// The whole week at once. Hold a card, then drag it to another day.
@available(iOS 26.0, *)
struct PadWeek: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var calendars = Schedules.shared
    @Environment(\.scenePhase) private var phase
    @AppStorage("week.showSunday", store: AppGroup.defaults) private var sunday = false
    @AppStorage("b.week.others") private var showOthers = true

    private var start: String { router.weekStart ?? Day.weekStart(Day.today) }
    var body: some View {
        let plan = WeekPlan(store.visibleAssignments, start: start, today: Day.today, sunday: sunday), week = plan.days
        let away = store.visibleAssignments.filter { !week.contains($0.plannedDate) && !$0.isDone }.sorted { ($0.plannedDate, $0.title) < ($1.plannedDate, $1.title) }
        VStack(alignment: .leading, spacing: 14) {
            PadHead(title: span(week), line: WhoseSchedule.line ?? summary(plan)) {
                PadSteps(name: "week", away: start != Day.weekStart(Day.today), back: "This week", step: { turn($0) }) { withAnimation(.snappy) { router.weekStart = nil } }
            }
            if calendars.who != "me" { ScrollView { SharedWeekView(ids: calendars.ids, days: week).tint(Theme.accent) }.scrollIndicators(.hidden) } else {
                GeometryReader { g in
                    let n = CGFloat(week.count), each = max(108, (g.size.width - 8 * (n - 1)) / n)
                    // A narrow window scrolls sideways rather than squeezing the days.
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 8) { ForEach(week, id: \.self) { d in PadColumn(day: d, items: plan.byDay[d] ?? [], events: calendars.events[d] ?? []).frame(width: each) } }.frame(height: g.size.height)
                    }.scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize, axes: .horizontal).scrollClipDisabled()
                }
                    .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { g in
                        // A quick swipe across turns the week. A slow one is somebody scrolling or thinking.
                        if abs(g.translation.width) > 140, abs(g.translation.height) < 70, abs(g.velocity.width) > 400 { turn(g.translation.width < 0 ? 1 : -1) }
                    })
                if !away.isEmpty { others(away) }
            }
        }
        .padding(.horizontal, 28).padding(.top, 4).padding(.bottom, 16)
        .background { GlassBack() }
        .navigationBarTitleDisplayMode(.inline).toolbar { GlassTop() }
        .task(id: "\(start)|\(phase == .active)|\(calendars.version)") { if phase == .active { await calendars.loadPeople(); await calendars.loadEvents(from: start, to: Day.add(6, to: start)) } }
    }
    private func turn(_ n: Int) { withAnimation(.snappy(duration: 0.28)) { router.weekStart = Day.add(7 * n, to: start) } }
    private func span(_ w: [String]) -> String { Day.format(w[0], "MMMMd") + " to " + Day.format(w.last!, w[0].prefix(7) == w.last!.prefix(7) ? "d" : "MMMMd") }
    private func summary(_ p: WeekPlan) -> String {
        var s = p.all.isEmpty ? "Nothing planned this week" : p.left == 0 ? "All done this week" : "\(p.left) left to do, \(p.progress)% done"
        // Something hidden still counts.
        if !sunday { let n = store.visibleAssignments.filter { $0.plannedDate == start && !$0.isDone }.count; if n > 0 { s += ", \(n) on Sunday" } }
        return s
    }

    /// Work due or left in some other week. Folded, only its name shows.
    private func others(_ list: [Assignment]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { withAnimation(.snappy(duration: 0.28)) { showOthers.toggle() } } label: {
                HStack(spacing: 8) {
                    Text("From other weeks").font(.headline).foregroundStyle(Ink.ink)
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Ink.quiet).rotationEffect(.degrees(showOthers ? 90 : 0))
                    Spacer(); Text("\(list.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet)
                }.padding(.horizontal, 8).frame(minHeight: 40).contentShape(.rect)
            }.buttonStyle(.plain).accessibilityValue(showOthers ? "Open" : "Closed")
            if showOthers {
                ScrollView(.horizontal) { LazyHStack(alignment: .top, spacing: 8) { ForEach(list) { PadCard(a: $0, due: true).frame(width: 190) } } }.scrollIndicators(.hidden).frame(height: 104)
                    .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 24) } }
            }
        }.padding(8).background(Ink.sheet, in: .rect(cornerRadius: 20))
    }
}

/// A page's name, whose schedule it is, and its controls. Without room for a line of it all, the people go under it.
@available(iOS 26.0, *)
private struct PadHead<C: View>: View {
    var title: String, line: String
    @ViewBuilder var controls: C
    @ObservedObject private var calendars = Schedules.shared
    @State private var wide = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                GlassHead(title: title, line: line).frame(maxWidth: .infinity, alignment: .leading)
                if wide, !calendars.others.isEmpty { WhoseSchedule().frame(width: 250) }
                controls.fixedSize()
            }
            if !wide { WhoseSchedule() }
        }.onGeometryChange(for: Bool.self) { $0.size.width >= 780 } action: { wide = $0 }
    }
}

/// Earlier, later, and a way back to now.
@available(iOS 26.0, *)
struct PadSteps: View {
    var name: String, away: Bool, back: String, step: (Int) -> Void, home: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            if away { Button(back, action: home).font(.subheadline.weight(.semibold)).buttonStyle(.glass).controlSize(.large).fixedSize() }
            HStack(spacing: 0) {
                Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 48, height: 44).contentShape(.rect) }.accessibilityLabel("Earlier \(name)")
                Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 48, height: 44).contentShape(.rect) }.accessibilityLabel("Later \(name)")
            }.buttonStyle(.plain).font(.body.weight(.semibold)).glassEffect(.regular.interactive(), in: .capsule)
        }.foregroundStyle(Ink.accent)
    }
}

@available(iOS 26.0, *)
private struct PadColumn: View {
    var day: String, items: [Assignment], events: [CalEvent]
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var model: AppModel
    @State private var over = false
    var body: some View {
        let today = day == Day.today, todos = Todo.on(day, store.todos)
        VStack(alignment: .leading, spacing: 0) {
            Button { router.day = day; model.tab = .day } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(today ? "Today" : Day.format(day, "EEE")).font(.subheadline.weight(.semibold)).foregroundStyle(today ? Ink.accent : Ink.quiet)
                    Text(Day.format(day, "d")).font(.system(size: 26, weight: .bold)).foregroundStyle(Ink.ink)
                    GlassDots(work: items, todos: todos)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 8).contentShape(.rect)
            }.buttonStyle(.plain).hoverEffect(.highlight).accessibilityLabel("\(Day.format(day, "EEEEMMMMd")), \(items.count + todos.count) planned").accessibilityHint("Opens the day")
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(events) { e in VStack(alignment: .leading, spacing: 1) { Text(e.title).fontWeight(.medium).foregroundStyle(Ink.ink); Text(e.time).monospacedDigit().foregroundStyle(Ink.quiet) }.font(.caption).lineLimit(1).padding(.horizontal, 6).accessibilityElement(children: .combine) }
                    ForEach(items) { PadCard(a: $0) }
                    ForEach(todos) { t in
                        Button { Task { await store.updateTodo(t.id, ["status": t.isDone ? "not_started" : "done"]) } } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: t.isDone ? "checkmark.square.fill" : "square").foregroundStyle(t.isDone ? Ink.accent : Ink.quiet); Text(t.title).strikethrough(t.isDone).foregroundStyle(t.isDone ? Ink.quiet : Ink.ink).multilineTextAlignment(.leading) }
                                .font(.subheadline).padding(.horizontal, 6).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading).contentShape(.rect)
                        }.buttonStyle(.plain).draggable(t.dragId).accessibilityValue(t.isDone ? "Done" : "Not done")
                    }
                }.padding(.horizontal, 7).padding(.top, 4).padding(.bottom, 18).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .scrollIndicators(.hidden)
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22) } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background { RoundedRectangle(cornerRadius: 20).fill(Ink.sheet).overlay { RoundedRectangle(cornerRadius: 20).fill(over ? Ink.accent.opacity(0.16) : .clear) } }
        .overlay { if today || over { RoundedRectangle(cornerRadius: 20).strokeBorder(Ink.accent, lineWidth: 2) } }
        .contentShape(.rect(cornerRadius: 20))
        .dropDestination(for: String.self) { ids, _ in ids.first.map { id in withAnimation(.snappy) { Planning.move(id, to: day) } } ?? false } isTargeted: { h in withAnimation(.easeOut(duration: 0.12)) { over = h } }
    }
}

/// One assignment on the week.
@available(iOS 26.0, *)
struct PadCard: View {
    var a: Assignment, due = false
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    var body: some View {
        let k = store.klass(a.class_id), late = !a.isDone && a.due_date < Day.today, pct = a.effectiveProgress
        VStack(alignment: .leading, spacing: 0) {
            Button { router.openAssignment(a.id) } label: {
                Text(a.title).font(.subheadline.weight(.semibold)).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink).lineLimit(due ? 2 : 4).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.top, 10).contentShape(.rect)
            }.buttonStyle(.plain)
            HStack(spacing: 0) {
                GlassRing(a: a, color: Ink.tint(k?.color), size: 21, room: 42)
                Text(due || late ? Day.format(a.due_date, "MMMd") : !a.isDone && pct > 0 ? "\(pct)%" : a.due_date != a.plannedDate ? "Due " + Day.format(a.due_date, "EEE") : Day.time(a.due_time) ?? "Any time")
                    .font(.footnote.monospacedDigit()).foregroundStyle(late ? Ink.late : Ink.quiet).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .background(Ink.row, in: .rect(cornerRadius: 14)).contentShape(.rect(cornerRadius: 14)).contentShape([.dragPreview, .hoverEffect, .contextMenuPreview], .rect(cornerRadius: 14)).hoverEffect(.lift)
        .draggable(a.id) {
            HStack(spacing: 10) { Circle().fill(Ink.tint(k?.color)).frame(width: 12, height: 12); Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1) }
                .padding(.horizontal, 16).frame(height: 46).background(Color(0xFFFFFF, 0x262938), in: .rect(cornerRadius: 16))
        }
        .contextMenu { GlassWorkMenu(a: a) }
        .accessibilityElement(children: .contain)
    }
}

/// One day: its hours on the left, and what's planned and still needs a time on the right. Drag from right to left to plan it.
@available(iOS 26.0, *)
struct PadDay: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var calendars = Schedules.shared
    @Environment(\.scenePhase) private var phase
    @State private var asking: String?
    @State private var wide = true
    @State private var broad = true
    private var day: String { router.day ?? Day.today }
    var body: some View {
        let plan = DayPlan(day, today: Day.today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[day] ?? [], blocks: store.blocks(on: day), work: store.visibleAssignments)
        VStack(alignment: .leading, spacing: 14) {
            PadHead(title: Day.format(day, "EEEEMMMMd"), line: WhoseSchedule.line ?? line(plan)) {
                PadSteps(name: "day", away: day != Day.today, back: "Today", step: { n in withAnimation(.snappy(duration: 0.28)) { router.day = Day.add(n, to: day) } }) { withAnimation(.snappy) { router.day = nil } }
            }.padding(.horizontal, 28)
            if calendars.who != "me" { ScrollView { SharedDayView(ids: calendars.ids, day: day).tint(Theme.accent).padding(.horizontal, 28).padding(.bottom, 24) }.scrollIndicators(.hidden) }
            else if wide {
                HStack(alignment: .top, spacing: 22) {
                    ScrollView { hours.padding(.bottom, 24) }.scrollIndicators(.hidden)
                    ScrollView { lists(plan).padding(.bottom, 24) }.scrollIndicators(.hidden).frame(width: broad ? 350 : 310)
                }.padding(.horizontal, 28)
            } else { ScrollView { VStack(alignment: .leading, spacing: 20) { lists(plan); hours }.padding(.horizontal, 28).padding(.bottom, 24) }.scrollIndicators(.hidden) }
        }
        .padding(.top, 4)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 660 } action: { wide = $0 }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 900 } action: { broad = $0 }
        .background { GlassBack() }
        .navigationBarTitleDisplayMode(.inline).toolbar { GlassTop() }
        .task(id: "\(day)|\(phase == .active)|\(calendars.version)") {
            guard phase == .active else { return }
            async let b: Void = store.loadBlocks(from: day, to: day); async let e: Void = calendars.loadEvents(from: day, to: day); async let p: Void = calendars.loadPeople(); _ = await (b, e, p)
        }
    }
    private var hours: some View { GlassTimeline(day: day, asking: $asking).id(day) }
    private func line(_ p: DayPlan) -> String {
        let work = p.planned == 0 ? "No work has a time yet." : "\(BlockTime.duration(p.planned)) of work planned."
        let c = Calendar.current.dateComponents([.hour, .minute], from: .now), now = day == Day.today ? (c.hour ?? 0) * 60 + (c.minute ?? 0) : 0
        guard let f = p.longestFree(from: max(8 * 60, (now + 14) / 15 * 15)) else { return work }
        return work + " Longest free stretch: \(BlockTime.range(f.start, f.end - f.start))."
    }
    @ViewBuilder private func lists(_ p: DayPlan) -> some View {
        let needs = Set(p.needs.map(\.id)), rest = store.visibleAssignments.filter { $0.plannedDate == day && !needs.contains($0.id) }.sorted(by: WeekPlan.order)
        VStack(alignment: .leading, spacing: 20) {
            if !p.needs.isEmpty {
                GlassPart("Needs a time") { GlassRows(items: p.needs) { a in GlassWork(a) { Button { asking = a.id } label: { Image(systemName: "calendar.badge.clock").font(.body.weight(.medium)).frame(width: 26, height: 28) }.buttonStyle(.glass).buttonBorderShape(.circle).foregroundStyle(Ink.accent).accessibilityLabel("Pick a time for \(a.title)") } } }
            }
            GlassPart(p.needs.isEmpty ? "For this day" : "Also this day") { if rest.isEmpty { GlassEmpty(p.needs.isEmpty ? "Nothing planned for this day." : "Everything else is clear.") } else { GlassRows(items: rest) { GlassWork($0) } } }
            GlassPart("To-dos") { GlassTodos(list: Todo.on(day, store.todos), day: day) }
        }
    }
}
