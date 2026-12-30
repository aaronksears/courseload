import SwiftUI

/// One day by the hour. Tap an open time to plan something, tap a block to change it, hold one to move it, and drag its
/// lower edge to make it longer.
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
    static let hour: CGFloat = 62

    var body: some View {
        TimelineView(.everyMinute) { t in
            let plan = DayPlan(day, today: Day.today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[day] ?? [], blocks: store.blocks(on: day), work: store.visibleAssignments)
            let c = Calendar.current.dateComponents([.hour, .minute], from: t.date), now = day == Day.today ? (c.hour ?? 0) * 60 + (c.minute ?? 0) : nil
            VStack(alignment: .leading, spacing: 20) {
                if asking == nil, !plan.needs.isEmpty {
                    GlassPart("Needs a time") {
                        ScrollView(.horizontal) { HStack(spacing: 8) { ForEach(plan.needs) { chip($0, plan, now) } } }.scrollIndicators(.hidden).scrollClipDisabled(!Look.shared.backdrop.film)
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
        .sensoryFeedback(.selection, trigger: held.map { $0.start * 2000 + $0.minutes } ?? 0) { _, n in n != 0 }
    }

    private func chip(_ a: Assignment, _ p: DayPlan, _ now: Int?) -> some View {
        Button { let n = DayPlan.length(a); sheet = BlockTarget(kind: .schedule, start: p.firstFree(n, from: now ?? 9 * 60), minutes: n, assignmentId: a.id) } label: {
            HStack(spacing: 9) { Circle().strokeBorder(Ink.tint(store.klass(a.class_id)?.color), lineWidth: 2.4).frame(width: 18, height: 18); Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1) }
                .padding(.horizontal, 13).frame(minHeight: 44).frame(maxWidth: 230).background(Ink.row, in: .rect(cornerRadius: 15)).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityHint("Picks a time for it").contextMenu { GlassWorkMenu(a: a) }
    }

    private func hours(_ p: DayPlan, _ now: Int?) -> some View {
        let from = p.from, to = p.to, px = Self.hour / 60, lanes = BlockTime.lanes(p.slots.map { ($0.start, $0.end) })
        return HStack(alignment: .top, spacing: 8) {
            VStack(spacing: 0) { ForEach(Array(stride(from: from, to: to, by: 60)), id: \.self) { m in Text(BlockTime.clock(m)).font(.caption.monospacedDigit()).foregroundStyle(Ink.quiet).offset(y: -8).frame(width: 48, height: Self.hour, alignment: .topTrailing) } }.dynamicTypeSize(...DynamicTypeSize.large).accessibilityHidden(true)
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    Canvas { c, s in for i in 0...((to - from) / 60) { c.fill(Path(CGRect(x: 0, y: CGFloat(i) * Self.hour, width: s.width, height: 1)), with: .color(Ink.line)) } }
                        .contentShape(.rect).onTapGesture { at in let m = from + Int(at.y / px) / 30 * 30; sheet = BlockTarget(kind: .new, start: min(m, to - 30), minutes: 60) }
                        .accessibilityElement().accessibilityLabel("Open time").accessibilityHint("Adds a block").accessibilityAction { sheet = BlockTarget(kind: .new, start: p.firstFree(60, from: now ?? 9 * 60), minutes: 60) }
                        // Work dragged in from the list lands at the nearest quarter hour.
                        .dropDestination(for: String.self) { ids, at in
                            guard let a = ids.first.flatMap(store.assignment) else { return false }
                            let n = DayPlan.length(a), m = min(max(0, BlockTime.snap(from + Int(at.y / px))), 24 * 60 - n)
                            Task { _ = await store.createBlock(["date": day, "assignment_id": a.id, "start": BlockTime.hhmm(m), "minutes": n]) }
                            return true
                        }
                    if let now, now >= from, now <= to { HStack(spacing: 0) { Circle().fill(Ink.late).frame(width: 9, height: 9); Rectangle().fill(Ink.late).frame(height: 2) }.offset(x: -5, y: CGFloat(now - from) * px - 4).allowsHitTesting(false).accessibilityHidden(true) }
                    ForEach(Array(p.slots.enumerated()), id: \.element.id) { i, s in
                        let l = lanes[i], w = g.size.width / CGFloat(l.lanes), mine = held?.id == s.id, at = mine ? held!.start : s.start, n = mine ? held!.minutes : s.minutes
                        GlassBlock(slot: s, start: at, minutes: n, tall: max(28, CGFloat(n) * px - 3), up: mine, klass: s.kind == .meeting ? store.klass(String(s.id.dropFirst(6))) : nil,
                                   tap: { tap(s) }, moving: { dy in held = (s.id, min(max(0, BlockTime.snap(s.start + Int(dy / px))), 24 * 60 - s.minutes), s.minutes) }, stretching: { dy in held = (s.id, s.start, min(max(15, BlockTime.snap(s.minutes + Int(dy / px))), 24 * 60 - s.start)) }, drop: { drop(s) })
                            .frame(width: w - (l.lanes > 1 ? 4 : 0)).offset(x: w * CGFloat(l.lane), y: CGFloat(at - from) * px + 2).zIndex(mine ? 2 : 1)
                    }
                }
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
    private func drop(_ s: DayPlan.Slot) {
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
    var tap: () -> Void, moving: (CGFloat) -> Void, stretching: (CGFloat) -> Void, drop: () -> Void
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
            .onChanged { if case .second(true, let d) = $0 { lifted = true; moving(d?.translation.height ?? 0) } }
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
