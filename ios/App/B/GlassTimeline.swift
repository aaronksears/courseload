import SwiftUI

/// One day by the hour. Tap an open time to plan something, tap a block to change it, hold one to move it
/// to another time or day, and drag its lower edge to make it longer. Work can be dragged onto an hour.
@available(iOS 26.0, *)
struct GlassTimeline: View {
    var day: String
    /// The iPad lists what needs a time beside the hours, and asks for one from there.
    var asking: Binding<String?>?
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var calendars = Schedules.shared
    @State private var sheet: BlockTarget?
    /// The block being moved or stretched, and where it would land.
    @State private var held: (id: String, start: Int, minutes: Int)?
    /// Work dragged in, and where it would land.
    @State private var coming: (id: String?, start: Int, minutes: Int)?
    @State private var reach = Reach()
    /// How far down the block it was picked up.
    @State private var grip: CGFloat?
    @AppStorage("b.week.others") private var showOthers = true
    static let hour: CGFloat = 62

    var body: some View {
        TimelineView(.everyMinute) { t in
            let plan = DayPlan(day, today: Day.today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[day] ?? [], blocks: store.blocks(on: day), work: store.visibleAssignments)
            let c = Calendar.current.dateComponents([.hour, .minute], from: t.date), now = day == Day.today ? (c.hour ?? 0) * 60 + (c.minute ?? 0) : nil
            VStack(alignment: .leading, spacing: 20) {
                if asking == nil, !plan.needs.isEmpty {
                    GlassPart("Needs a time") {
                        ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(plan.needs) { chip($0, plan, now) } } }.scrollIndicators(.hidden).scrollClipDisabled(!Look.shared.backdrop.strong)
                    }
                }
                if asking == nil {
                    let away = Planning.others(day).filter { a in !plan.needs.contains { $0.id == a.id } && !store.blocks(on: day).contains { $0.assignment_id == a.id } }
                    if !away.isEmpty {
                        GlassPart("Other assignments", open: $showOthers) { Text("\(away.count)").font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).accessibilityLabel("\(away.count) assignments") } content: {
                            ScrollView(.horizontal) { LazyHStack(spacing: 8) { ForEach(away) { chip($0, plan, now, due: true) } } }.scrollIndicators(.hidden).scrollClipDisabled(!Look.shared.backdrop.strong).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !plan.allDay.isEmpty { Text(plan.allDay.map(\.title).joined(separator: ", ")).font(.subheadline.weight(.medium)).foregroundStyle(Ink.ink).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 16)) }
                hours(plan, now)
            }
            .onChange(of: asking?.wrappedValue) { _, id in
                guard let id, let a = store.assignment(id) else { return }
                asking?.wrappedValue = nil
                let n = DayPlan.length(a); sheet = BlockTarget(kind: .schedule, start: plan.firstFree(n, from: now ?? 9 * 60), minutes: n, assignmentId: id)
            }
        }
        .sheet(item: $sheet) { t in
            BlockSheet(target: t, onSave: { save(t, $0) }, onRemove: { id in sheet = nil; Task { await store.deleteBlock(id) } }, onOpenAssignment: { id in sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.openAssignment(id) } }).presentationBackground(Theme.surface).tint(Theme.accent)
        }
        // Let go somewhere that takes nothing.
        .onChange(of: Carry.shared.id) { _, id in if id == nil, coming != nil { reach.aim(nil); coming = nil } }
        .sensoryFeedback(.selection, trigger: held.map { $0.start * 2000 + $0.minutes } ?? 0) { _, n in n != 0 }
    }

    private func chip(_ a: Assignment, _ p: DayPlan, _ now: Int?, due: Bool = false) -> some View {
        Button { let n = DayPlan.length(a); sheet = BlockTarget(kind: .schedule, start: p.firstFree(n, from: now ?? 9 * 60), minutes: n, assignmentId: a.id) } label: {
            HStack(spacing: 9) { Circle().strokeBorder(Ink.tint(store.klass(a.class_id)?.color), lineWidth: 2.4).frame(width: 18, height: 18); VStack(alignment: .leading, spacing: 1) { Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink); if due { Text("Due " + Day.inline(a.due_date)).font(.footnote).foregroundStyle(a.due_date < Day.today ? Ink.late : Ink.quiet) } }.lineLimit(1) }
                .padding(.horizontal, 13).padding(.vertical, due ? 7 : 0).frame(minHeight: 44).frame(maxWidth: 230).background(Ink.row, in: .rect(cornerRadius: 15)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityHint("Picks a time for it").contentShape(.dragPreview, .rect(cornerRadius: 15)).carried(a.id, a.title, Ink.tint(store.klass(a.class_id)?.color))
    }

    private func hours(_ p: DayPlan, _ now: Int?) -> some View {
        let from = p.from, to = p.to, px = Self.hour / 60, lanes = BlockTime.lanes(p.slots.map { ($0.start, $0.end) })
        reach.span = (from, to)
        return HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 0) { ForEach(Array(stride(from: from, to: to, by: 60)), id: \.self) { m in Text(BlockTime.clock(m)).font(.caption.monospacedDigit()).foregroundStyle(Ink.quiet).offset(y: -8).frame(width: 48, height: Self.hour, alignment: .topTrailing) } }.dynamicTypeSize(...DynamicTypeSize.large).accessibilityHidden(true)
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    Canvas { c, s in for i in 0...((to - from) / 60) { c.fill(Path(CGRect(x: 0, y: CGFloat(i) * Self.hour, width: s.width, height: 1)), with: .color(Ink.line)) } }
                        .contentShape(.rect).onTapGesture { at in let m = from + Int(at.y / px) / 30 * 30; sheet = BlockTarget(kind: .new, start: min(m, to - 30), minutes: 60) }
                        .accessibilityElement().accessibilityLabel("Open time").accessibilityHint("Adds a block").accessibilityAction { sheet = BlockTarget(kind: .new, start: p.firstFree(60, from: now ?? 9 * 60), minutes: 60) }
                        .background { ReachView(reach: reach) }
                        .onAppear { if asking == nil { Carry.shared.hours = .init(key: day, area: { reach.area }, aim: { y in if let y { land(at: y - 18, reach.span.0, reach.span.1) } else { coming = nil } }, drop: { place($0) }) } }
                        .onDisappear { if Carry.shared.hours?.key == day { Carry.shared.hours = nil } }
                    if let now, now >= from, now <= to { HStack(spacing: 0) { Circle().fill(Ink.late).frame(width: 9, height: 9); Rectangle().fill(Ink.late).frame(height: 2) }.offset(x: -5, y: CGFloat(now - from) * px - 4).allowsHitTesting(false).accessibilityHidden(true) }
                    ForEach(Array(p.slots.enumerated()), id: \.element.id) { i, s in
                        let l = lanes[i], w = g.size.width / CGFloat(l.lanes), mine = held?.id == s.id, at = mine ? held!.start : s.start, n = mine ? held!.minutes : s.minutes
                        GlassBlock(slot: s, start: at, minutes: n, tall: max(28, CGFloat(n) * px - 3), up: mine, klass: s.kind == .meeting ? store.klass(String(s.id.dropFirst(6))) : nil,
                                   tap: { tap(s) }, moving: { began, p in move(s, began, p, from) }, stretching: { dy in held = (s.id, s.start, min(max(15, BlockTime.snap(s.minutes + Int(dy / px))), 24 * 60 - s.start)) }, drop: { drop(s) })
                            .frame(width: w - (l.lanes > 1 ? 4 : 0)).offset(x: w * CGFloat(l.lane), y: CGFloat(at - from) * px + 2).zIndex(mine ? 2 : 1).opacity(mine && Carry.shared.over != nil ? 0.45 : 1)
                    }
                    if let c = coming {
                        let a = c.id.flatMap(store.assignment), color = Ink.tint(store.klass(a?.class_id)?.color), shape = RoundedRectangle(cornerRadius: 12)
                        VStack(alignment: .leading, spacing: 1) { Text(a?.title ?? "").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink); Text(BlockTime.range(c.start, c.minutes)).font(.caption.monospacedDigit()).foregroundStyle(Ink.quiet).contentTransition(.numericText()) }
                            .lineLimit(1).padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).frame(height: max(28, CGFloat(c.minutes) * px - 3), alignment: .top)
                            .background { shape.fill(Color(0xFFFFFF, 0x262938).opacity(0.9)).overlay { shape.fill(color.opacity(0.16)) }.overlay { shape.strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) } }.clipShape(shape)
                            .offset(y: CGFloat(c.start - from) * px + 2).animation(.snappy(duration: 0.14), value: c.start).zIndex(3).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                // Work dragged in lands at the nearest quarter hour.
                .contentShape(.rect).onDrop(of: [.plainText], delegate: HoursDrop(over: { y in reach.aim(reach.top + y) { land(from, to) } }, left: { reach.aim(nil); coming = nil }, drop: { place($0) }))
            }.frame(height: CGFloat(to - from) * px)
        }
        .padding(.top, 18).padding(.trailing, 12).padding(.leading, 6).padding(.bottom, 8).background(Ink.sheet, in: .rect(cornerRadius: 20))
    }
    private func tap(_ s: DayPlan.Slot) {
        switch s.kind {
        case .block: if let b = store.blocks[s.id] { sheet = BlockTarget(kind: .edit, start: s.start, minutes: s.minutes, assignmentId: b.assignment_id, block: b) }
        case .meeting:
            let id = String(s.id.dropFirst(6))
            if let r = AppModel.shared.recordings.first(where: { $0.class_id == id && $0.date == day && $0.kind == "lecture" }) { router.push(LectureRoute(id: r.id)) } else { router.push(MissedLectureRoute(classId: id, date: day)) }
        case .event: break
        }
    }
    /// Where work held over the hours would go.
    private func land(_ from: Int, _ to: Int) {
        if let y = reach.y { land(at: y, from, to) }
    }
    private func land(at y: CGFloat, _ from: Int, _ to: Int) {
        let id = Carry.shared.id, n = id.flatMap(store.assignment).map(DayPlan.length) ?? 60, m = min(max(from, BlockTime.snap(from + Int((y - reach.top) / (Self.hour / 60)))), to - n)
        if coming?.start != m || coming?.id != id { coming = (id, m, n) }
    }
    private func place(_ id: String?) {
        let at = coming?.start; reach.aim(nil); coming = nil; Carry.shared.done()
        guard let a = id.flatMap(store.assignment), let at else { return }
        let n = DayPlan.length(a)
        Task { _ = await store.createBlock(["date": day, "assignment_id": a.id, "start": BlockTime.hhmm(min(at, 24 * 60 - n)), "minutes": n]) }
    }
    private func move(_ s: DayPlan.Slot, _ began: CGPoint, _ p: CGPoint, _ from: Int) {
        let px = Self.hour / 60, g = grip ?? began.y - reach.top - CGFloat(s.start - from) * px
        if grip == nil { grip = g; if asking == nil { Carry.shared.id = s.id } }
        let over = asking == nil ? Carry.shared.day(at: p) : nil
        if Carry.shared.over != over { Carry.shared.over = over }
        let follow = {
            guard let y = reach.y else { return }
            let m = min(max(from, BlockTime.snap(from + Int((y - g - reach.top) / px))), 24 * 60 - s.minutes)
            if held?.start != m || held?.id != s.id { held = (s.id, m, s.minutes) }
        }
        // Over a day, the hours stay put.
        if over == nil { reach.aim(p.y, moved: follow) } else { reach.aim(nil) }
    }
    private func drop(_ s: DayPlan.Slot) {
        reach.aim(nil); grip = nil
        let to = Carry.shared.over; Carry.shared.over = nil; if Carry.shared.id == s.id { Carry.shared.id = nil }
        if let to, to != day {
            held = nil
            let back = day
            Task { await store.updateBlock(s.id, ["date": to]); if store.blocks[s.id]?.date == to { store.say("Moved to \(to == Day.today ? "today" : Day.format(to, "EEEE")).", action: "Undo") { Task { await store.updateBlock(s.id, ["date": back]) } } } }
            return
        }
        if to != nil { held = nil; return }
        guard let h = held, h.id == s.id else { return }
        guard h.start != s.start || h.minutes != s.minutes else { held = nil; return }
        // It stays where it was let go while the change saves.
        Task { await store.updateBlock(s.id, ["start": BlockTime.hhmm(h.start), "minutes": h.minutes]); held = nil }
    }
    private func save(_ t: BlockTarget, _ v: (start: Int, minutes: Int, title: String)) {
        sheet = nil
        Task {
            switch t.kind {
            case .edit: if let b = t.block { await store.updateBlock(b.id, ["start": BlockTime.hhmm(v.start), "minutes": v.minutes]) }
            case .schedule: _ = await store.createBlock(["date": day, "assignment_id": t.assignmentId ?? "", "start": BlockTime.hhmm(v.start), "minutes": v.minutes])
            case .new: _ = await store.createBlock(["date": day, "title": v.title, "start": BlockTime.hhmm(v.start), "minutes": v.minutes])
            }
        }
    }
}

@available(iOS 26.0, *)
private struct GlassBlock: View {
    var slot: DayPlan.Slot, start: Int, minutes: Int, tall: CGFloat, up: Bool, klass: ClassInfo?
    var tap: () -> Void, moving: (CGPoint, CGPoint) -> Void, stretching: (CGFloat) -> Void, drop: () -> Void
    @State private var lifted = false
    var body: some View {
        let mine = slot.kind == .block, color = slot.hex.map { Ink.tint($0) } ?? Ink.accent, shape = RoundedRectangle(cornerRadius: 12), short = tall < 44
        HStack(alignment: .top, spacing: 10) {
            if let klass, !short { GlassTile(klass: klass, size: 30) }
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title).font(.subheadline.weight(.semibold)).strikethrough(slot.done).foregroundStyle(slot.done ? Ink.quiet : Ink.ink).lineLimit(1)
                if !short { Text(BlockTime.range(start, minutes)).font(.caption.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).contentTransition(.numericText()) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, short ? 4 : 8).frame(height: tall, alignment: .top).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .background { shape.fill(Color(0xFFFFFF, 0x262938)).overlay { shape.fill(color.opacity(mine ? 0.10 : 0.2)) }.overlay { if mine { shape.strokeBorder(color.opacity(up ? 1 : 0.7), lineWidth: up ? 2 : 1.5) } } }
        .shadow(color: .black.opacity(up ? 0.22 : 0), radius: 12, y: 6).scaleEffect(up ? 1.02 : 1).contentShape(shape)
        .animation(.snappy(duration: 0.18), value: start).animation(.snappy(duration: 0.18), value: minutes).animation(.snappy(duration: 0.18), value: up)
        .onTapGesture(perform: tap)
        .gesture(LongPressGesture(minimumDuration: 0.28).sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { if case .second(true, let d) = $0 { lifted = true; if let d { moving(d.startLocation, d.location) } } }
            .onEnded { _ in lifted = false; drop() }, isEnabled: mine)
        .overlay(alignment: .bottom) {
            if mine, !short {
                Capsule().fill(color.opacity(0.8)).frame(width: 34, height: 4).padding(.bottom, 5).frame(maxWidth: 120, minHeight: 26, alignment: .bottom).contentShape(.rect)
                    .highPriorityGesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged { stretching($0.translation.height) }.onEnded { _ in drop() }).accessibilityHidden(true)
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, n in n }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(slot.title), \(BlockTime.range(start, minutes))").accessibilityAddTraits(slot.kind == .event ? [] : .isButton).accessibilityAction { tap() }
    }
}
