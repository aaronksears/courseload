import SwiftUI

/// Where everything on the week is right now, for dragging. Only the card in the air
/// redraws while the pointer moves.
@MainActor @Observable
final class WeekBoard {
    var held: String?           // an assignment's id, or a to-do's drag id
    var over: String?           // the day under the pointer; nil is Unplanned
    var at = CGPoint.zero
    var size = CGSize.zero
    var tight = false
    var landing = false
    var before: String?         // the to-do a held one goes in front of; nil is last
    @ObservationIgnored var home: (day: String, before: String?)?   // where a held to-do came from
    @ObservationIgnored var renaming: String?
    @ObservationIgnored var grab = CGSize.zero
    @ObservationIgnored var rows: [String: CGRect] = [:]
    @ObservationIgnored var columns: [String: CGRect] = [:]
    @ObservationIgnored var ports: [String: CGRect] = [:]
    static let unplanned = "unplanned"
    /// Rows are kept by day too: after a move, the copy fading out on the old day mustn't take the new one's place with it.
    static func spot(_ id: String, _ day: String?) -> String { "\(day ?? unplanned)|\(id)" }
}

struct WeekPage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var calendars = Schedules.shared
    @State private var board = WeekBoard()
    @State private var tight = false
    @AppStorage("b.week.sunday") private var sunday = true
    static var sunday: Bool { UserDefaults.standard.object(forKey: "b.week.sunday") as? Bool ?? true }
    @FocusState private var focused: Bool

    var body: some View {
        let today = Day.today, shared = calendars.who != "me"
        let plan = WeekPlan(store.visibleAssignments, start: nav.week, today: today, held: board.held.map { ($0, board.over) }, sunday: sunday)
        let todos = heldTodo.map { Todo.moving($0.id, before: board.before, day: board.over, in: store.todos) } ?? store.todos // one in the air already counts where it's over
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .title, spacing: 10) {
                PageHead(title: WeekPage.span(nav.week, sunday: sunday), line: shared ? ScheduleMath.whose(calendars, "week") : line(plan))
                Spacer()
                WhoPicker()
                let hidden = sunday || shared ? 0 : onSunday(plan)
                if hidden > 0 {
                    Button("\(hidden) on Sunday") { withAnimation(.smooth(duration: 0.3)) { sunday = true } }.buttonStyle(ClearGlass(height: 36)).help("Show Sunday")
                }
                Menu { Toggle("Show Sunday", isOn: $sunday.animation(.smooth(duration: 0.3))) } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).buttonStyle(RoundGlass()).menuIndicator(.hidden).accessibilityLabel("Week options").help("Week options")
            }
            if shared { SharedWeek(days: plan.days).padding(.top, 12) } else { GeometryReader { g in
                VStack(spacing: 8) {
                    HStack(alignment: .top, spacing: tight ? 6 : 8) {
                        ForEach(plan.days, id: \.self) { d in
                            WeekColumn(day: d, items: plan.byDay[d]!, todos: Todo.on(d, todos), events: calendars.events[d] ?? [], tight: tight)
                        }
                        if !tight { WeekColumn(day: nil, items: plan.unplanned) }
                    }
                    if tight { UnplannedTray(items: plan.unplanned) }
                }
                .onChange(of: g.size.width < 1080, initial: true) { tight = $1 }
            }
            .padding(.top, 12) }
        }
        .padding(.horizontal, 26).padding(.bottom, 22).padding(.top, 24)
        .overlay(alignment: .topLeading) { LiftedCard() }
        .coordinateSpace(.named("week"))
        .simultaneousGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("week")).onChanged { drag($0, plan) }.onEnded { _ in land() })
        .environment(board)
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
        .onChange(of: nav.open != nil || nav.adding || nav.jumping) { if !$1 { focused = false; DispatchQueue.main.async { focused = true } } }
        .onKeyPress(phases: [.down, .repeat]) { key($0, plan) }
        .task(id: "\(nav.week)|\(calendars.version)") { async let people: Void = calendars.loadPeople(); await calendars.loadEvents(from: nav.week, to: Day.add(6, to: nav.week)); await people }
    }

    static func span(_ week: String, sunday: Bool = true) -> String {
        let start = sunday ? week : Day.add(1, to: week), end = Day.add(6, to: week), same = Day.format(start, "M") == Day.format(end, "M")
        return "\(Day.format(start, "MMMMd")) to \(Day.format(end, same ? "d" : "MMMMd"))"
    }
    private func line(_ p: WeekPlan) -> String {
        if p.all.isEmpty { return "Nothing planned this week." }
        if p.left == 0 { return "Everything here is done." }
        return "\(p.left) left to do, \(p.progress)% of the way there." + (p.fullest.map { " \(Day.format($0, "EEEE")) is the full one." } ?? "")
    }

    /// What's on the hidden Sunday and still open, so it can't be forgotten there.
    private func onSunday(_ p: WeekPlan) -> Int {
        let d = nav.week
        return store.visibleAssignments.filter { a in a.plannedDate == d && !a.isDone && !p.unplanned.contains { $0.id == a.id } }.count + Todo.on(d, store.todos).filter { !$0.isDone }.count + (calendars.events[d] ?? []).count
    }

    // MARK: dragging

    private var heldTodo: Todo? { board.held.flatMap { id in id.hasPrefix("todo:") ? store.todos.first { $0.dragId == id } : nil } }
    /// The to-do under a height on a day, which a held one goes in front of. Finished ones stay below the rest.
    private func next(_ t: Todo, on day: String, below y: CGFloat) -> String? {
        Todo.on(day, store.todos).first { o in o.id != t.id && o.isDone == t.isDone && board.rows[WeekBoard.spot(o.dragId, day)].map { $0.midY > y } ?? false }?.id
    }

    private func row(at p: CGPoint, _ plan: WeekPlan) -> (String, String?, CGRect)? {
        func hit(_ ids: [String], _ day: String?) -> (String, String?, CGRect)? {
            for id in ids { if let f = board.rows[WeekBoard.spot(id, day)], f.contains(p) { return (id, day, f) } }
            return nil
        }
        for d in plan.days { if let r = hit(plan.byDay[d]!.map(\.id) + Todo.on(d, store.todos).map(\.dragId), d) { return r } }
        return hit(plan.unplanned.map(\.id), nil)
    }

    private func drag(_ g: DragGesture.Value, _ plan: WeekPlan) {
        guard calendars.who == "me" else { return }
        if board.held == nil {
            guard !board.landing, let (id, day, f) = row(at: g.startLocation, plan), id != board.renaming else { return }
            let todo = store.todos.first { $0.dragId == id }
            // A card scrolled out of sight can't be picked up through the one covering it.
            guard board.ports[day ?? WeekBoard.unplanned]?.contains(g.startLocation) ?? true else { return }
            nav.open = nil
            board.grab = CGSize(width: g.startLocation.x - f.minX, height: g.startLocation.y - f.minY)
            board.size = f.size; board.at = f.origin; board.tight = tight && day != nil; board.over = day
            board.home = nil; board.before = nil
            if let todo, let day {
                let l = Todo.on(day, store.todos).filter { $0.isDone == todo.isDone }, i = l.firstIndex { $0.id == todo.id }
                board.before = i.flatMap { l.indices.contains($0 + 1) ? l[$0 + 1].id : nil }; board.home = (day, board.before)
            }
            withAnimation(.snappy(duration: 0.18)) { board.held = id }
        }
        guard board.held != nil, !board.landing else { return }
        board.at = CGPoint(x: g.location.x - board.grab.width, y: g.location.y - board.grab.height)
        func gap(_ r: CGRect) -> CGFloat { hypot(max(r.minX - g.location.x, 0, g.location.x - r.maxX), max(r.minY - g.location.y, 0, g.location.y - r.maxY)) }
        let valid = board.columns.filter { $0.key == WeekBoard.unplanned || plan.byDay[$0.key] != nil }
        let key = valid.min { gap($0.value) < gap($1.value) }?.key
        let day = key == WeekBoard.unplanned ? nil : key
        if let t = heldTodo {
            // Unplanned only holds assignments, so over it a to-do goes back where it was.
            guard let home = board.home else { return }
            let to = day ?? home.day, before = day == nil ? home.before : next(t, on: to, below: board.at.y + board.size.height / 2)
            if to != board.over || before != board.before { withAnimation(.snappy(duration: 0.24)) { board.over = to; board.before = before } }
            return
        }
        if day != board.over { withAnimation(.snappy(duration: 0.24)) { board.over = day } }
    }

    private func land() {
        guard let id = board.held, !board.landing else { return }
        let todo = heldTodo, a = store.assignment(id)
        guard todo != nil || a != nil else { board.held = nil; return }
        let day = board.over
        withAnimation(.snappy(duration: 0.24)) {
            board.landing = true
            board.tight = tight && day != nil
            if let f = board.rows[WeekBoard.spot(id, day)] { board.at = f.origin; board.size = f.size }
        } completion: { board.landing = false }
        if let todo {
            let before = board.before
            if let home = board.home, home != (day ?? home.day, before) { Task { await store.moveTodo(todo.id, before: before, day: day) } }
        } else if let a { move(a, to: day) }
        // The saved copy changes at once, so the card is already home when it stops counting as held.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { withAnimation(.snappy(duration: 0.24)) { board.held = nil } }
    }

    private func move(_ a: Assignment, to day: String?) {
        let own = a.preferred_date ?? a.due_date
        Changes.save(a, WeekPlan.move(a, to: day), "Move", nav.undo)
        if day == nil, (0..<7).contains(Day.between(nav.week, own)) { store.say("\(a.title) went back to \(Day.format(own, "EEEE")), the day it's due.") }
        else if let day, day > a.due_date { store.say("That's after it's due, \(Day.inline(a.due_date)).", error: false) }
    }

    // MARK: keys

    /// Arrows choose a card, Return opens it, Space moves it along, and Command with an arrow moves it a day.
    private func key(_ k: KeyPress, _ plan: WeekPlan) -> KeyPress.Result {
        guard calendars.who == "me", nav.open == nil, !nav.jumping else { return .ignored }
        let lists = plan.days.map { plan.byDay[$0]! } + [plan.unplanned]
        let here = lists.enumerated().compactMap { c, l in l.firstIndex { $0.id == nav.picked }.map { (c, $0) } }.first
        let a = here.map { lists[$0.0][$0.1] }
        func pick(_ c: Int, _ r: Int) { nav.picked = lists[c][max(0, min(r, lists[c].count - 1))].id }
        switch k.key {
        case .return: guard let a else { return .ignored }; nav.look(a.id)
        case .space: guard let a else { return .ignored }; Changes.step(a, nav.undo)
        case .upArrow, .downArrow:
            guard let (c, r) = here else { return first(lists, plan.days, pick) }
            pick(c, r + (k.key == .upArrow ? -1 : 1))
        case .leftArrow, .rightArrow:
            let step = k.key == .leftArrow ? -1 : 1
            if k.modifiers.contains(.command) {
                let n = plan.days.count
                guard let a, let (c, _) = here, c < n || step < 0, c + step >= 0 else { return .ignored }
                withAnimation(.snappy(duration: 0.24)) { move(a, to: c == n ? plan.days[n - 1] : c + step == n ? nil : plan.days[c + step]) }
                return .handled
            }
            guard let (c, r) = here else { return first(lists, plan.days, pick) }
            var n = c + step
            while lists.indices.contains(n), lists[n].isEmpty { n += step }
            if lists.indices.contains(n) { pick(n, r) }
        default: return .ignored
        }
        return .handled
    }
    private func first(_ lists: [[Assignment]], _ days: [String], _ pick: (Int, Int) -> Void) -> KeyPress.Result {
        let t = days.firstIndex { $0 >= Day.today } ?? days.count
        guard let c = (Array(t..<lists.count) + Array(0..<t)).first(where: { !lists[$0].isEmpty }) else { return .ignored }
        pick(c, 0); return .handled
    }
}

private struct WeekColumn: View {
    @Environment(WeekBoard.self) private var board
    @ObservedObject private var store = Store.shared
    var day: String?
    var items: [Assignment]
    var todos: [Todo] = []
    var events: [CalEvent] = []
    var tight = false
    @State private var todoOver = false

    var body: some View {
        let key = day ?? WeekBoard.unplanned, today = day == Day.today, over = board.held != nil && board.over == day
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                if let day {
                    Text(today ? "Today" : Day.format(day, "EEE")).font(.callout.weight(.semibold)).foregroundStyle(today ? Ink.accent : Ink.quiet)
                    Text(Day.format(day, "d")).font(.system(size: 26, weight: .bold)).foregroundStyle(Ink.ink)
                } else {
                    Text("\(items.count) to place").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet)
                    Text("Unplanned").font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.8).frame(height: 31)
                }
                InkDots(dots: items.map { .init(id: $0.id, color: store.klass($0.class_id)?.color, done: $0.isDone) }).padding(.top, 3)
            }
            .padding(.horizontal, tight ? 9 : 11).padding(.bottom, 10)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(events) { e in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.ink).lineLimit(1)
                            Text(e.time).font(.system(size: 11).monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1)
                        }
                        .padding(.horizontal, 8).help(e.place.isEmpty ? e.title : "\(e.title), \(e.place)")
                    }
                    ForEach(items) { WorkRow(a: $0, day: day, tight: tight) }
                    ForEach(todos) { WeekTodo(todo: $0, day: day) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("week")) } action: { board.ports[key] = $0 }
            .modifier(EdgeFade())
        }
        .padding(tight ? 6 : 8).padding(.top, tight ? 8 : 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(Sheet(over: over || todoOver, today: today))
        .dropDestination(for: String.self) { s, _ in day.map { TodoLine.dropped(s, before: nil, day: $0) } ?? false } isTargeted: { todoOver = $0 && day != nil }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("week")) } action: { board.columns[key] = $0 }
        .onDisappear { board.columns[key] = nil; board.ports[key] = nil }
    }
}

private struct Sheet: ViewModifier {
    var over = false, today = false
    func body(content: Content) -> some View {
        content.background(over ? Ink.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 18))
            .background(Ink.sheet, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(today ? Ink.accent : Ink.line, lineWidth: today ? 2 : 1) }
    }
}

/// Where unplanned work waits when the window has no room for an eighth column.
private struct UnplannedTray: View {
    @Environment(WeekBoard.self) private var board
    var items: [Assignment]
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Unplanned").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink)
                Text("\(items.count) to place").font(.callout).foregroundStyle(Ink.quiet)
            }.fixedSize()
            ScrollView(.horizontal) { HStack(spacing: 6) { ForEach(items) { WorkRow(a: $0, day: nil).frame(width: 200) } } }
                .scrollIndicators(.never)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("week")) } action: { board.ports[WeekBoard.unplanned] = $0 }
                .modifier(EdgeFade(axis: .horizontal))
        }
        .padding(8).padding(.leading, 8).frame(height: 108)
        .modifier(Sheet(over: board.held != nil && board.over == nil))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("week")) } action: { board.columns[WeekBoard.unplanned] = $0 }
        .onDisappear { board.columns[WeekBoard.unplanned] = nil; board.ports[WeekBoard.unplanned] = nil }
    }
}

/// A card you can pick, open and drag.
private struct WorkRow: View {
    @Environment(Navigator.self) private var nav
    @Environment(WeekBoard.self) private var board
    @ObservedObject private var store = Store.shared
    var a: Assignment, day: String?
    var tight = false
    @State private var hover = false

    var body: some View {
        let on = nav.picked == a.id, held = board.held == a.id
        WorkCard(a: a, klass: store.klass(a.class_id), tight: tight, showDue: day == nil)
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Ink.accent : hover ? Ink.accent.opacity(0.45) : .clear, lineWidth: on ? 2 : 1) }
            .opacity(held ? 0 : 1)
            .background { if held { RoundedRectangle(cornerRadius: 11).fill(Ink.accent.opacity(0.13)) } }
            .contentShape(.rect).onHover { hover = $0 && board.held == nil }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("week")) } action: { board.rows[WeekBoard.spot(a.id, day)] = $0 }
            .onDisappear { board.rows[WeekBoard.spot(a.id, day)] = nil }
            .onTapGesture { nav.look(a.id) }
            .modifier(WorkPopover(a: a, key: a.id, edge: day.map { Day.between(nav.week, $0) > 3 } ?? true ? .leading : .trailing))
            .contextMenu { WorkMenu(a: a, nav: nav, key: a.id) }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Open") { nav.look(a.id) }
    }
}

/// A to-do you can drag like the cards.
private struct WeekTodo: View {
    @Environment(WeekBoard.self) private var board
    var todo: Todo, day: String?
    var body: some View {
        let id = todo.dragId, spot = WeekBoard.spot(id, day), held = board.held == id
        TodoLine(todo: todo, lifts: true) { on in if on { board.renaming = id } else if board.renaming == id { board.renaming = nil } }
            .opacity(held ? 0 : 1)
            .background { if held { RoundedRectangle(cornerRadius: 11).fill(Ink.accent.opacity(0.13)) } }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("week")) } action: { board.rows[spot] = $0 }
            .onDisappear { board.rows[spot] = nil; if board.renaming == id { board.renaming = nil } }
    }
}

struct WorkMenu: View {
    var a: Assignment, nav: Navigator, key: String
    var body: some View {
        let undo = nav.undo
        ForEach(WorkStatus.allCases) { s in
            Toggle(s.label, isOn: Binding(get: { a.workStatus == s }, set: { _ in Changes.set(a, s, undo) }))
        }
        if (a.subtasks ?? []).isEmpty, !Store.shared.hasStudyPlan(a.id) {
            Menu("Progress") { ForEach([0, 25, 50, 75, 100], id: \.self) { p in Button("\(p)%") { Changes.save(a, WeekPlan.progress(a, p), "Change Progress", undo) } } }
        }
        Divider()
        Button("Plan for Today") { Changes.save(a, WeekPlan.move(a, to: Day.today), "Move", undo) }
        Button("Plan for Tomorrow") { Changes.save(a, WeekPlan.move(a, to: Day.add(1, to: Day.today)), "Move", undo) }
        Divider()
        Button("Edit…") { nav.editing = a.id; nav.open = key }
        Button("Open Beside the Page") { nav.beside(a.id) }
        Button("Open in New Window") { DesignSwitch.newWindow(.work(a.id)) }
        Divider()
        Button("Delete…", role: .destructive) { nav.editing = a.id; nav.deleting = true; nav.open = key }
    }
}

private struct LiftedCard: View {
    @Environment(WeekBoard.self) private var board
    var body: some View {
        if let id = board.held, let a = Store.shared.assignment(id) {
            WorkCard(a: a, klass: Store.shared.klass(a.class_id), tight: board.tight, showDue: board.over == nil)
                .modifier(Lifted(board: board))
        } else if let id = board.held, let t = Store.shared.todos.first(where: { $0.dragId == id }) {
            TodoLine(todo: t, lifts: true).modifier(Lifted(board: board))
        }
    }
    private struct Lifted: ViewModifier {
        var board: WeekBoard
        func body(content: Content) -> some View {
            content.background(Color(0xFFFFFF, 0x262938), in: .rect(cornerRadius: 11)) // solid, so what's under it can't show through
                .frame(width: board.size.width)
                .shadow(color: .black.opacity(board.landing ? 0 : 0.22), radius: 16, y: 9)
                .scaleEffect(board.landing ? 1 : 1.04)
                .offset(x: board.at.x, y: board.at.y).allowsHitTesting(false)
        }
    }
}
