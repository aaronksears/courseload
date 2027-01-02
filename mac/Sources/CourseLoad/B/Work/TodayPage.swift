import SwiftUI

struct TodayPage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var calendars = Schedules.shared
    @FocusState private var focused: Bool
    /// Too narrow for two columns: the schedule goes under the work.
    @State private var narrow = false
    @State private var dating = false

    var body: some View {
        TimelineView(.everyMinute) { t in
            let today = Day.today, work = store.visibleAssignments, c = Calendar.current.dateComponents([.hour, .minute], from: t.date), now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            // Each assignment shows once: overdue, else on the day it's planned for.
            let late = work.filter { !$0.isDone && $0.due_date < today }.sorted { ($0.due_date, $0.title) < ($1.due_date, $1.title) }
            let mine = work.filter { $0.plannedDate == today && ($0.isDone || $0.due_date >= today) }.sorted(by: WeekPlan.order)
            let days = (1...3).map { Day.add($0, to: today) }
            let soon = days.map { d in (d, work.filter { !$0.isDone && $0.plannedDate == d && $0.due_date >= today }.sorted(by: WeekPlan.order)) }.filter { !$0.1.isEmpty }
            let plan = DayPlan(today, today: today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[today] ?? [], blocks: store.blocks(on: today), work: work)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    PageHead(title: Day.format(today, "EEEEMMMMd"), line: line(mine, late, plan, now))
                    if store.classes.isEmpty, store.loadedAt != nil { start } else {
                        if !store.classes.isEmpty { semester }
                        let sides = narrow ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                        sides {
                            VStack(spacing: 14) {
                                Panel(title: "Today") {
                                    if mine.isEmpty { Text("Nothing planned for today.").foregroundStyle(Ink.quiet).padding(.horizontal, 4).padding(.vertical, 6) }
                                    ForEach(mine) { WideRow(a: $0) }
                                }
                                if !late.isEmpty { Panel(title: "Overdue") { ForEach(late) { WideRow(a: $0) } } }
                                if !soon.isEmpty {
                                    Panel(title: "Next three days") {
                                        ForEach(soon, id: \.0) { d, list in
                                            HStack(alignment: .top, spacing: 12) {
                                                Text(Day.format(d, "EEE")).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).frame(width: 34, alignment: .leading).padding(.top, 10)
                                                VStack(spacing: 6) { ForEach(list) { WideRow(a: $0) } }
                                            }
                                        }
                                    }
                                }
                            }
                            VStack(spacing: 14) { schedule(plan, now); tests(work, today); TodoPanel() }.frame(width: narrow ? nil : 320)
                        }
                    }
                }
                .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24)
            }
            .scrollIndicators(.never).modifier(EdgeFade()).modifier(EffectPage())
            .onGeometryChange(for: Bool.self) { $0.size.width < 780 } action: { narrow = $0 }
            .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
            .onChange(of: nav.open != nil || nav.adding || nav.jumping) { if !$1 { focused = false; DispatchQueue.main.async { focused = true } } }
            .onKeyPress(phases: [.down, .repeat]) { key($0, mine + late + soon.flatMap(\.1)) }
        }
        .task(id: calendars.version) {
            async let blocks: Void = store.loadBlocks(from: Day.today, to: Day.today)
            async let events: Void = calendars.loadEvents(from: Day.today, to: Day.today)
            _ = await (blocks, events)
        }
    }

    private func line(_ mine: [Assignment], _ late: [Assignment], _ p: DayPlan, _ now: Int) -> String {
        let left = mine.filter { !$0.isDone }.count
        var s = left == 0 ? (mine.isEmpty ? "Nothing to do today" : "Today is done") : "\(left) to do today"
        if !late.isEmpty { s += ", \(late.count) overdue" }
        if let n = p.slots.first(where: { $0.start > now && $0.kind != .block }) { s += ". \(n.title) at \(BlockTime.clock(n.start))" }
        return s + "."
    }

    private var semester: some View {
        let term = TermPick.pick(store.terms, filter: store.semesterFilter)
        return SemesterBar(term: term) { dating = true }.buttonStyle(ClearGlass())
            .padding(.horizontal, 18).padding(.vertical, 15).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }.modifier(Perch("semester"))
            .sheet(isPresented: $dating) { TermEditor(original: term?.name) }
    }

    private var start: some View {
        Panel(title: "No classes yet") {
            Button { nav.setup = true } label: { MainLabel("Set Up a Semester...") }.modifier(MainButton())
        }
    }

    private func schedule(_ p: DayPlan, _ now: Int) -> some View {
        Panel(title: "Schedule") {
            if p.slots.isEmpty, p.allDay.isEmpty { Text("Nothing on today.").foregroundStyle(Ink.quiet).padding(.horizontal, 4).padding(.vertical, 6) }
            ForEach(p.allDay) { e in Label { Text(e.title).foregroundStyle(Ink.ink) } icon: { Circle().fill(Ink.tint(e.color)).frame(width: 10, height: 10) }.padding(.leading, 6) }
            ForEach(p.slots) { s in
                let past = s.end <= now, on = s.start <= now && now < s.end
                Button { nav.day = Day.today; nav.go(.day) } label: {
                    HStack(spacing: 11) {
                        Text(BlockTime.clock(s.start)).font(.callout.monospacedDigit()).foregroundStyle(on ? Ink.accent : Ink.quiet).fontWeight(on ? .semibold : .regular).frame(width: 66, alignment: .trailing)
                        Circle().fill((s.hex.map { Ink.tint($0) } ?? Ink.quiet).opacity(past ? 0.6 : 1)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.title).fontWeight(.medium).strikethrough(s.done).foregroundStyle(past || s.done ? Ink.quiet : Ink.ink).lineLimit(1)
                            Text(on ? "Now, until \(BlockTime.clock(s.end))" : [s.sub, BlockTime.duration(s.minutes)].filter { !$0.isEmpty }.joined(separator: ", ")).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3).contentShape(.rect).modifier(Outline(radius: 9))
                }
                .buttonStyle(.plain).accessibilityHint("Opens Day")
            }
        }
    }

    @ViewBuilder private func tests(_ work: [Assignment], _ today: String) -> some View {
        let next = work.filter { ($0.kind == .exam || $0.kind == .quiz) && !$0.isDone && $0.due_date >= today && $0.due_date <= Day.add(30, to: today) }.sorted { StudyPlan.takeDay($0) < StudyPlan.takeDay($1) }.prefix(4)
        if !next.isEmpty {
            Panel(title: "Tests coming up") {
                ForEach(Array(next)) { a in
                    let day = StudyPlan.takeDay(a), n = max(0, Day.between(today, day)), k = store.klass(a.class_id), sessions = StudyPlan.sessions(a, in: store.assignments)
                    HStack(spacing: 12) {
                        ZStack { Circle().fill(Ink.tint(k?.color).opacity(0.22)); Text("\(n)").font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundStyle(Ink.ink) }.frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(a.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                            Text("\(n == 0 ? "Today" : n == 1 ? "Tomorrow" : "In \(n) days"), \(k?.name ?? "")").font(.callout).foregroundStyle(Ink.quiet).lineLimit(1)
                            if !sessions.isEmpty { Text("\(sessions.filter(\.isDone).count) of \(sessions.count) study sessions done").font(.callout).foregroundStyle(Ink.quiet) }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(4).modifier(OpensWork(a: a, edge: .leading, key: "test:" + a.id))
                }
            }
        }
    }

    private func key(_ k: KeyPress, _ list: [Assignment]) -> KeyPress.Result {
        guard nav.open == nil, !nav.jumping, !list.isEmpty else { return .ignored }
        let i = list.firstIndex { $0.id == nav.picked }
        switch k.key {
        case .downArrow: nav.picked = list[min(list.count - 1, (i ?? -1) + 1)].id
        case .upArrow: nav.picked = list[max(0, (i ?? 1) - 1)].id
        case .return: guard let i else { return .ignored }; nav.look(list[i].id)
        case .space: guard let i else { return .ignored }; Changes.step(list[i], nav.undo)
        default: return .ignored
        }
        return .handled
    }
}
