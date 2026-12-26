import SwiftUI

/// The weekly planner (the web's touch/TouchWeek.jsx).
/// Phone: a row of day buttons pinned at the top and the chosen day's work below;
/// swipe it sideways to change day, or the day buttons to change week. iPad: every day as a column.
/// Moving work: the calendar button on a card picks a day (MoveSheet), or press
/// and hold a card and drag it onto a day.
struct WeekScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @EnvironmentObject var model: AppModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var phase
    @AppStorage("week.showSunday", store: AppGroup.defaults) private var showSunday = false

    @State private var selected = Day.today
    @State private var showOther = false
    @State private var moving: IdentifiedString?
    @State private var dropTarget: String?
    @State private var dragging = false
    /// True while a finger swipes sideways between days, so lifting it on a card
    /// changes the day and doesn't also open that card.
    @State private var swipingDays = false
    /// The row of dates, pulled sideways to another week: how far, and how wide a week is.
    @State private var stripShift: CGFloat = 0
    @State private var stripWidth: CGFloat = 390
    @State private var turning = false
    @ObservedObject private var schedules = Schedules.shared

    private var today: String { Day.today }
    /// The Sunday of the week on screen (Router.weekStart, so Home's workload can pick it).
    private var start: String { router.weekStart ?? Day.weekStart(today) }
    private var days: [String] { week(from: start) }
    private func week(from sunday: String) -> [String] {
        Array((0..<7).map { Day.add($0, to: sunday) }.dropFirst(showSunday ? 0 : 1))
    }
    private var wide: Bool { sizeClass == .regular }

    private var byDay: [String: [Assignment]] { byDay(days) }
    private func byDay(_ days: [String]) -> [String: [Assignment]] {
        var map = Dictionary(uniqueKeysWithValues: days.map { ($0, [Assignment]()) })
        for a in store.visibleAssignments where map[a.plannedDate] != nil { map[a.plannedDate]!.append(a) }
        for (k, list) in map {
            map[k] = list.sorted { a, b in
                if a.isDone != b.isDone { return !a.isDone }
                return (a.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99:99") < (b.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99:99")
            }
        }
        return map
    }

    private var otherWeeks: [Assignment] {
        let shown = Set(days)
        return store.visibleAssignments
            .filter { !shown.contains($0.plannedDate) && !$0.isDone }
            .sorted { $0.plannedDate < $1.plannedDate }
            .prefix(40).map { $0 }
    }

    /// Average progress, a done one counting as 100 (lib/progress.js averageProgress).
    static func average(_ list: [Assignment]) -> Int {
        guard !list.isEmpty else { return 0 }
        return Int((Double(list.map(\.effectiveProgress).reduce(0, +)) / Double(list.count)).rounded())
    }

    var body: some View {
        let map = byDay
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.section, pinnedViews: [.sectionHeaders]) {
                header
                PersonPicker(schedules: schedules)
                if schedules.who == "me" { progressCard(map) }
                if schedules.who != "me" {
                    SharedWeekView(ids: schedules.ids, days: days)
                } else if wide {
                    columns(map)
                    otherWeeksCard
                } else {
                    // The other weeks sit in the same section, so the day strip stays
                    // pinned above them and their cards can be dragged onto a day.
                    Section {
                        dayList(map)
                        otherWeeksCard
                    } header: {
                        dayStrip(map)
                    }
                }
            }
            .pageInsets()
            .padding(.bottom, 24)
        }
        .refreshable { await store.load(); await loadSchedules() }
        .paperBackground()
        // Again when you come back to the app, or change a calendar in Settings.
        .task(id: "\(days.first ?? "")|\(phase == .active)|\(schedules.version)") { if phase == .active { await loadSchedules() } }
        .onChange(of: days) { keepSelectionInWeek() }
        .onAppear(perform: keepSelectionInWeek)
        .sheet(item: $moving) { item in
            MoveSheet(assignmentId: item.id)
                .presentationDetents([.medium, .large])
                .presentationBackground(Theme.surface)
        }
    }

    private func loadSchedules() async {
        await schedules.loadPeople()
        await schedules.loadEvents(from: days.first!, to: days.last!)
    }

    // MARK: header

    private var header: some View {
        PageHeader(eyebrow: "\(Day.format(days.first!, "MMMd")) to \(Day.format(days.last!, "MMMd"))", title: "Your week") {
            DateSwitcher(previous: "Previous week", next: "Next week",
                         onPrevious: { goWeek(-1) },
                         onToday: {
                             withAnimation(.snappy) {
                                 router.weekStart = nil
                                 selected = today
                             }
                         },
                         onNext: { goWeek(1) })
        }
    }

    private func progressCard(_ map: [String: [Assignment]]) -> some View {
        let items = days.flatMap { map[$0] ?? [] }
        let pct = Self.average(items)
        return HStack(spacing: 16) {
            Text("\(pct)%")
                .displayFont(36, relativeTo: .largeTitle)
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
            VStack(alignment: .leading, spacing: 6) {
                ProgressBar(value: Double(pct) / 100)
                Text("\(items.filter(\.isDone).count) of \(items.count) done this week")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .card(padding: 0)
        .accessibilityElement(children: .combine)
        .animation(.snappy, value: pct)
    }

    // MARK: phone

    private func dayStrip(_ map: [String: [Assignment]]) -> some View {
        VStack(spacing: 6) {
            // The weeks on either side wait past the edges, so a pull brings one in under the finger.
            pills(days, map)
                .overlay { sideWeek(-1) }
                .overlay { sideWeek(1) }
                .offset(x: stripShift)
                .gesture(SidewaysPan(changed: { if !turning { stripShift = $0 } }, ended: endPull))
                .accessibilityAction(named: "Previous week") { goWeek(-1) }
                .accessibilityAction(named: "Next week") { goWeek(1) }
            if dragging {
                Text("Drop it on a day")
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 16)
        .background(.ultraThinMaterial)
        .background(Theme.paper.opacity(0.75))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stripWidth = $0 }
        .clipped()
        .padding(.horizontal, -16)
    }

    private func pills(_ days: [String], _ map: [String: [Assignment]]) -> some View {
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { iso in
                pill(iso, map[iso] ?? [])
            }
        }
    }

    private func sideWeek(_ n: Int) -> some View {
        let days = week(from: Day.add(7 * n, to: start))
        let map = byDay(days)
        // Pictures of the days, not buttons: nothing to press or drop on until they arrive.
        return HStack(spacing: 6) {
            ForEach(days, id: \.self) { pillFace($0, map[$0] ?? []) }
        }
            .offset(x: CGFloat(n) * stripWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Lets go of the row: far enough, or a quick flick, turns the week. `speed` is nil when the system
    /// took the touch away.
    private func endPull(_ speed: CGFloat?) {
        guard !turning else { return }
        let forward = stripShift < 0
        let flick = (speed ?? 0) * (forward ? -1 : 1) > 500
        guard let speed, flick || (abs(stripShift) > stripWidth * 0.3 && speed * (forward ? -1 : 1) > -500) else {
            withAnimation(.snappy) { stripShift = 0 }
            return
        }
        // The new week takes the middle place exactly where it is on screen, then slides home.
        turning = true
        stripShift += forward ? stripWidth : -stripWidth
        router.weekStart = Day.add(forward ? 7 : -7, to: start)
        DispatchQueue.main.async {
            withAnimation(.snappy(duration: 0.3)) { stripShift = 0 }
            turning = false
        }
    }

    private func pillFace(_ iso: String, _ items: [Assignment]) -> some View {
        let on = iso == selected
        let isToday = iso == today
        let over = dropTarget == iso
        let pct = Self.average(items)
        return VStack(spacing: 1) {
            Text(Day.format(iso, "EEE").uppercased())
                .font(.system(size: 11, weight: .semibold)).tracking(0.9)
                .foregroundStyle(on ? Theme.paper.opacity(0.75) : isToday ? Theme.accent : Theme.ink.opacity(0.55))
            Text(Day.format(iso, "d"))
                .displayFont(20)
                .foregroundStyle(on ? Theme.paper : Theme.ink)
            HStack(spacing: 2) {
                if items.count > 4 {
                    Text("\(items.count)").font(.system(size: 10, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(on ? Theme.paper.opacity(0.8) : Theme.ink.opacity(0.55))
                } else {
                    ForEach(0..<items.count, id: \.self) { _ in
                        Circle()
                            .fill(on ? Theme.paper.opacity(0.8) : pct == 100 ? Theme.success : Theme.ink.opacity(0.4))
                            .frame(width: 4, height: 4)
                    }
                }
            }
            .frame(height: 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 72)
        .background(over ? Theme.accent.opacity(0.2) : on ? Theme.ink : Theme.surface.opacity(isToday ? 1 : 0.8),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(over ? Theme.accent : on ? Theme.ink : isToday ? Theme.accent.opacity(0.6) : Theme.line))
        .scaleEffect(over ? 1.05 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func pill(_ iso: String, _ items: [Assignment]) -> some View {
        let on = iso == selected
        let over = dropTarget == iso
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selected = iso }
        } label: {
            pillFace(iso, items)
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .animation(.snappy(duration: 0.2), value: over)
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            return move(id, to: iso)
        } isTargeted: { hit in
            if hit { dropTarget = iso; dragging = true } else if dropTarget == iso { dropTarget = nil }
        }
        .accessibilityLabel("\(Day.format(iso, "EEEEMMMMd")), \(items.count) planned")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func dayList(_ map: [String: [Assignment]]) -> some View {
        let items = map[selected] ?? []
        let isToday = selected == today
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text((isToday ? "Today" : Day.format(selected, "EEEE")).uppercased())
                        .font(.system(size: 11, weight: .semibold)).tracking(1.1)
                        .foregroundStyle(isToday ? Theme.accent : Theme.ink.opacity(0.55))
                    Text(Day.format(selected, "MMMMd"))
                        .displayFont(24, relativeTo: .title2)
                        .foregroundStyle(Theme.ink)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { planHours(selected) } label: {
                    Label("Plan hours", systemImage: "calendar.badge.clock")
                }
                .buttonStyle(.ghost)
            }
            if let events = schedules.events[selected], !events.isEmpty { EventList(events: events) }
            DayTodos(day: selected, onDrag: { dragging = $0 }, swiping: swipingDays)
            if items.isEmpty {
                Text("Nothing planned. Tap the calendar button on any assignment, or hold one and drag it onto a day.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24).padding(.vertical, 40)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            } else {
                VStack(spacing: 8) {
                    ForEach(items) { card($0) }
                }
            }
        }
        // No minimum height: on a light day, "Bring in from other weeks" follows
        // right after the list instead of sitting far down behind the dock.
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .id(selected)
        .transition(.opacity)
        .contentShape(Rectangle())
        // Swipe sideways to go to the next or previous day.
        .simultaneousGesture(DragGesture(minimumDistance: 24)
            .onChanged { g in
                if abs(g.translation.width) >= 24, abs(g.translation.width) >= abs(g.translation.height) { swipingDays = true }
            }
            .onEnded { g in
                swiped(g)
                // Cleared after the card's button has seen the same lift.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { swipingDays = false }
            })
    }

    // MARK: iPad

    private func columns(_ map: [String: [Assignment]]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)], spacing: 12) {
            ForEach(days, id: \.self) { iso in
                column(iso, map[iso] ?? [])
            }
        }
    }

    private func column(_ iso: String, _ items: [Assignment]) -> some View {
        let isToday = iso == today
        let over = dropTarget == iso
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text((isToday ? "Today" : Day.format(iso, "EEEE")).uppercased())
                        .font(.system(size: 11, weight: .semibold)).tracking(1.1)
                        .foregroundStyle(isToday ? Theme.accent : Theme.ink.opacity(0.55))
                    Text(Day.format(iso, "MMMd")).displayFont(20).foregroundStyle(Theme.ink)
                }
                Spacer()
                if !items.isEmpty {
                    Text("\(Self.average(items))%").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.muted)
                }
                RoundIconButton(symbol: "calendar.badge.clock", label: "Plan the hours of \(Day.format(iso, "EEEE"))") { planHours(iso) }
            }
            .padding(.horizontal, 6)
            if let events = schedules.events[iso], !events.isEmpty { EventList(events: events) }
            DayTodos(day: iso, onDrag: { dragging = $0 })
            if items.isEmpty {
                Text("Nothing planned")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            } else {
                ForEach(items) { card($0) }
            }
        }
        .padding(10)
        .background(over ? Theme.accent.opacity(0.1) : Theme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(over ? Theme.accent : Theme.line))
        .dropDestination(for: String.self) { ids, _ in
            guard let id = ids.first else { return false }
            return move(id, to: iso)
        } isTargeted: { hit in
            if hit { dropTarget = iso } else if dropTarget == iso { dropTarget = nil }
        }
    }

    // MARK: other weeks

    private var otherWeeksCard: some View {
        let list = otherWeeks, todos = Todo.other(store.todos, days: days)
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { showOther.toggle() } } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bring in from other weeks").displayFont(20).foregroundStyle(Theme.ink)
                        Text("\(list.count + todos.count) still to do").font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.body.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.5))
                        .rotationEffect(.degrees(showOther ? 180 : 0))
                }
                .padding(.horizontal, 20)
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showOther ? "Expanded" : "Collapsed")
            if showOther {
                VStack(spacing: 8) {
                    if list.isEmpty && todos.isEmpty {
                        Text("Nothing else pending.").font(.caption).foregroundStyle(Theme.muted).padding(.vertical, 16)
                    } else {
                        ForEach(list) { card($0, showDate: true) }
                        TodoRows(list: todos, showDate: true, onDrag: { dragging = $0 })
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .card(padding: 0)
    }

    // MARK: cards and moves

    private func card(_ a: Assignment, showDate: Bool = false) -> some View {
        AssignmentRow(data: store.row(a, dateField: \.plannedDate, showDate: showDate),
                      onStatus: { s in Task { await store.setStatus(a.id, s) } },
                      onOpen: { if !swipingDays { router.openAssignment(a.id) } }) {
            RoundIconButton(symbol: "calendar", label: "Move \(a.title) to another day") {
                moving = IdentifiedString(id: a.id)
            }
        }
        .accessibilityAction(named: "Move to another day") { moving = IdentifiedString(id: a.id) }
        // Hold and drag onto a day. (No long-press menu here: holding a card picks it up.)
        .draggable(a.id) {
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(store.klass(a.class_id)?.name ?? "").font(.caption).foregroundStyle(a.kind.color)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(width: 200, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear { dragging = true }
            .onDisappear { dragging = false }
        }
    }

    /// Plans an assignment for a day (its scheduled_date), as dropping it on the web does.
    private func move(_ id: String, to iso: String) -> Bool {
        dropTarget = nil
        dragging = false
        if let t = store.todos.first(where: { $0.dragId == id }) {
            guard t.date != iso else { return false }
            Task { await store.updateTodo(t.id, ["date": iso]) }
            withAnimation(.snappy) { selected = iso }
            return true
        }
        guard let a = store.assignment(id), a.plannedDate != iso else { return false }
        Task { await store.update(id, ["scheduled_date": iso]) }
        withAnimation(.snappy) { selected = iso }
        return true
    }

    private func goWeek(_ n: Int) {
        withAnimation(.snappy) { router.weekStart = Day.add(7 * n, to: start) }
    }

    /// Keep a day of the shown week selected: today if it's in view, else the first day.
    private func keepSelectionInWeek() {
        if !days.contains(selected) { selected = days.contains(today) ? today : days[0] }
    }

    private func swiped(_ g: DragGesture.Value) {
        let dx = g.translation.width, dy = g.translation.height
        guard abs(dx) >= 70, abs(dx) >= abs(dy) * 1.5 else { return }
        let forward = dx < 0
        withAnimation(.snappy(duration: 0.25)) {
            if let i = days.firstIndex(of: selected), days.indices.contains(i + (forward ? 1 : -1)) {
                selected = days[i + (forward ? 1 : -1)]
            } else {
                let step = showSunday ? 1 : 2
                let next = Day.add(forward ? step : -step, to: selected)
                router.weekStart = Day.weekStart(next)
                selected = next
            }
        }
    }

    private func planHours(_ iso: String) {
        router.day = iso
        model.tab = .day
    }
}

/// A thin accent bar on the wash color (the web's progress track).
struct ProgressBar: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Theme.wash)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.accent).frame(width: g.size.width * max(0, min(1, value)))
                }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// A pan that only starts sideways, so dragging up or down from the same place still scrolls the page,
/// and one that has started doesn't also press the button under the finger.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    var changed: (CGFloat) -> Void
    /// The sideways speed at the end, or nil if it was cancelled.
    var ended: (CGFloat?) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let v = (g as? UIPanGestureRecognizer)?.velocity(in: g.view) else { return false }
            return abs(v.x) > abs(v.y)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed: changed(pan.translation(in: nil).x)
        case .ended: ended(pan.velocity(in: nil).x)
        case .cancelled, .failed: ended(nil)
        default: break
        }
    }
}
