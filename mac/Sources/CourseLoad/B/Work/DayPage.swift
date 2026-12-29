import SwiftUI

/// Changes to the times on a day, each with Undo.
@MainActor
enum Times {
    static func add(_ body: [String: Any], _ nav: Navigator, then: ((WorkBlock) -> Void)? = nil) {
        Task {
            guard let b = await Store.shared.createBlock(body) else { return }
            nav.undo.registerUndo(withTarget: Store.shared) { _ in MainActor.assumeIsolated { remove(b, nav) } }
            nav.undo.setActionName("Add Time")
            then?(b)
        }
    }
    static func remove(_ b: WorkBlock, _ nav: Navigator) {
        var body: [String: Any] = ["date": b.date, "start": b.start, "minutes": b.minutes]
        if let a = b.assignment_id { body["assignment_id"] = a } else { body["title"] = b.title }
        nav.undo.registerUndo(withTarget: Store.shared) { _ in MainActor.assumeIsolated { add(body, nav) } }
        nav.undo.setActionName("Remove Time")
        Task { await Store.shared.deleteBlock(b.id) }
    }
    static func set(_ b: WorkBlock, start: Int, minutes: Int, _ nav: Navigator) {
        guard BlockTime.hhmm(start) != b.start || minutes != b.minutes else { return }
        nav.undo.registerUndo(withTarget: Store.shared) { store in
            MainActor.assumeIsolated { if let now = store.blocks[b.id] { set(now, start: BlockTime.minutes(b.start) ?? 0, minutes: b.minutes, nav) } }
        }
        nav.undo.setActionName("Change Time")
        Task { await Store.shared.updateBlock(b.id, ["start": BlockTime.hhmm(start), "minutes": minutes]) }
    }
}

@MainActor @Observable
final class DayBoard {
    enum Hold: Equatable { case card(String), move(String), size(String), new }
    var hold: Hold?
    /// Where it would land. Nil while a card isn't over the day.
    var start: Int?
    var minutes = 60
    /// Exactly where the pointer has it, in minutes; `start` and `minutes` are the nearest quarter hours.
    /// Only the block in hand reads these, so nothing else is redrawn while it moves.
    var top = 0.0
    var length = 60.0
    /// Let go, and gliding to its place.
    @ObservationIgnored var settling = false
    var at = CGPoint.zero
    var width: CGFloat = 0
    @ObservationIgnored var grab = CGSize.zero
    @ObservationIgnored var anchor = 0.0
    @ObservationIgnored var rows: [String: CGRect] = [:]
    @ObservationIgnored var slots: [String: CGRect] = [:]
    @ObservationIgnored var grid = CGRect.zero
    @ObservationIgnored var port = CGRect.zero
    @ObservationIgnored var side = CGRect.zero
}

struct DayPage: View {
    static let perMinute: CGFloat = 1.05
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var calendars = Schedules.shared
    @State private var board = DayBoard()
    @State private var scroll = ScrollPosition()
    @Environment(\.accessibilityReduceMotion) private var still
    @FocusState private var focused: Bool

    var body: some View {
        TimelineView(.everyMinute) { t in
            let day = nav.day, today = Day.today, c = Calendar.current.dateComponents([.hour, .minute], from: t.date)
            let shared = calendars.who != "me"
            let now = day == today ? (c.hour ?? 0) * 60 + (c.minute ?? 0) : nil
            let plan = DayPlan(day, today: today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[day] ?? [], blocks: store.blocks(on: day), work: store.visibleAssignments)
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) { PageHead(title: Day.format(day, "EEEEMMMMd"), line: shared ? ScheduleMath.whose(calendars, "day") : line(plan, now)); Spacer(); WhoPicker().padding(.top, 6) }
                if shared { SharedDay(day: day, now: now) } else {
                    HStack(alignment: .top, spacing: 14) {
                        timeline(plan, now)
                        side(plan, day)
                    }
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 22).padding(.top, 24)
            .overlay(alignment: .topLeading) { HeldTime() }
            .coordinateSpace(.named("day"))
            .simultaneousGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("day")).onChanged { drag($0, plan) }.onEnded { _ in drop() })
            .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
            .onChange(of: nav.open != nil || nav.adding || nav.jumping) { if !$1 { focused = false; DispatchQueue.main.async { focused = true } } }
            .onKeyPress(phases: [.down, .repeat]) { key($0, plan) }
        }
        .environment(board)
        .task(id: "\(nav.day)|\(calendars.version)") {
            async let blocks: Void = store.loadBlocks(from: nav.day, to: nav.day)
            async let events: Void = calendars.loadEvents(from: nav.day, to: nav.day)
            async let people: Void = calendars.loadPeople()
            _ = await (blocks, events, people)
        }
    }

    private func line(_ p: DayPlan, _ now: Int?) -> String {
        let work = p.planned == 0 ? "No work has a time yet." : "\(BlockTime.duration(p.planned)) of work planned."
        guard let f = p.longestFree(from: max(8 * 60, ((now ?? 0) + 14) / 15 * 15)) else { return work }
        return work + " Longest free stretch: \(BlockTime.range(f.start, f.end - f.start))."
    }

    // MARK: the timeline

    private func timeline(_ p: DayPlan, _ now: Int?) -> some View {
        let lanes = BlockTime.lanes(p.slots.map { ($0.start, $0.end) }), k = Self.perMinute
        return Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(p.allDay) { e in Text(e.title).font(.callout.weight(.medium)).foregroundStyle(Ink.ink).padding(.horizontal, 10).padding(.vertical, 5).background(Ink.tint(e.color).opacity(0.2), in: .rect(cornerRadius: 8)).padding(.leading, 70) }
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(stride(from: p.from, through: p.to, by: 60)), id: \.self) { m in
                            HStack(spacing: 10) {
                                Text(BlockTime.clock(m)).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).frame(width: 56, alignment: .trailing)
                                Rectangle().fill(Ink.line).frame(height: 1)
                            }
                            .frame(height: 18).offset(y: CGFloat(m - p.from) * k)
                        }
                        GeometryReader { g in
                            ForEach(Array(p.slots.enumerated()), id: \.element.id) { i, s in
                                let l = lanes[i], w = g.size.width / CGFloat(l.lanes)
                                PlacedSlot(slot: s, from: p.from).frame(width: w - (l.lanes > 1 ? 4 : 0)).offset(x: w * CGFloat(l.lane))
                            }
                            Landing(from: p.from)
                        }
                        .frame(height: CGFloat(p.to - p.from) * k).padding(.leading, 70).offset(y: 9)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("day")) } action: { board.grid = CGRect(x: $0.minX + 70, y: $0.minY + 9, width: $0.width - 70, height: $0.height) }
                        if let now, now >= p.from, now <= p.to {
                            HStack(spacing: 0) { Circle().fill(Ink.accent).frame(width: 9, height: 9); Rectangle().fill(Ink.accent).frame(height: 2) }
                                .padding(.leading, 62).offset(y: CGFloat(now - p.from) * k + 4.5).allowsHitTesting(false).accessibilityLabel("Now")
                        }
                    }
                    .frame(height: CGFloat(p.to - p.from) * k + 20, alignment: .top)
                }
                .padding(14)
            }
            .scrollIndicators(.never)
            .scrollPosition($scroll)
            // Opens an hour or so before now, or at the morning on another day.
            .task(id: nav.day) { scroll.scrollTo(y: max(0, CGFloat((now.map { $0 - 90 } ?? 8 * 60) - p.from) * k)) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("day")) } action: { board.port = $0 }
        .modifier(EdgeFade())
        .background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }

    private func side(_ p: DayPlan, _ day: String) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Panel(title: "Needs a time") {
                    Text(p.needs.isEmpty ? "Everything for this day has a time." : "Drag one onto the day.").font(.callout).foregroundStyle(Ink.quiet).padding(.leading, 4)
                    ForEach(p.needs) { a in
                        WorkCard(a: a, klass: store.klass(a.class_id), showDue: true)
                            .opacity(board.hold == .card(a.id) ? 0.35 : 1)
                            .modifier(OpensWork(a: a, edge: .leading, give: { give(a, p) }))
                            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("day")) } action: { board.rows[a.id] = $0 }
                            .onDisappear { board.rows[a.id] = nil }
                    }
                }
                TodoPanel(day: day)
            }
        }
        .scrollIndicators(.never)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("day")) } action: { board.side = $0 }
        .modifier(EdgeFade()).frame(width: 290)
    }

    private func give(_ a: Assignment, _ p: DayPlan) {
        let n = DayPlan.length(a), c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        Times.add(["date": nav.day, "assignment_id": a.id, "start": BlockTime.hhmm(p.firstFree(n, from: nav.day == Day.today ? (c.hour ?? 9) * 60 + (c.minute ?? 0) : 9 * 60)), "minutes": n], nav)
    }

    /// Arrows choose, Return opens, Command with an arrow moves a time 15 minutes, Delete takes it off.
    /// On work that needs a time, Return with Command gives it the first free one.
    private func key(_ k: KeyPress, _ p: DayPlan) -> KeyPress.Result {
        guard calendars.who == "me", nav.open == nil, !nav.jumping else { return .ignored }
        let ids = p.slots.filter { $0.kind == .block }.map(\.id) + p.needs.map(\.id), i = ids.firstIndex { $0 == nav.picked }
        let block = nav.picked.flatMap { store.blocks[$0] }
        switch k.key {
        case .upArrow, .downArrow:
            let n = k.key == .upArrow ? -1 : 1
            if k.modifiers.contains(.command) {
                guard let b = block, let s = BlockTime.minutes(b.start) else { return .ignored }
                Times.set(b, start: max(0, min(24 * 60 - b.minutes, s + 15 * n)), minutes: b.minutes, nav)
            } else { guard !ids.isEmpty else { return .ignored }; nav.picked = ids[max(0, min(ids.count - 1, (i ?? -1) + n))] }
        case .return:
            guard i != nil, let id = nav.picked else { return .ignored }
            if k.modifiers.contains(.command), let a = p.needs.first(where: { $0.id == id }) { give(a, p) } else if store.blocks[id] == nil { nav.look(id) } else { nav.open = id }
        case .delete, KeyEquivalent("\u{7F}"): guard let b = block else { return .ignored }; Times.remove(b, nav)
        default: return .ignored
        }
        return .handled
    }

    // MARK: dragging

    private func drag(_ g: DragGesture.Value, _ p: DayPlan) {
        guard calendars.who == "me" else { return }
        let k = Self.perMinute, from = p.from
        func minute(_ y: CGFloat) -> Double { Double(from) + Double((y - board.grid.minY) / k) }
        if board.settling { board.settling = false; board.hold = nil; board.start = nil }
        if board.hold == nil {
            let s = g.startLocation
            if board.side.contains(s), let (id, f) = board.rows.first(where: { $0.value.contains(s) }), let a = store.assignment(id) {
                board.grab = CGSize(width: s.x - f.minX, height: min(s.y - f.minY, 30)); board.width = f.width; board.minutes = DayPlan.length(a); board.hold = .card(id)
            } else if board.port.contains(s), let (id, f) = board.slots.first(where: { $0.value.contains(s) }) {
                guard let b = store.blocks[id] else { return } // classes and events stay put
                let start = BlockTime.minutes(b.start) ?? 0, size = s.y > f.maxY - SlotView.edge(f.height)
                board.minutes = b.minutes; board.start = start; board.top = Double(start); board.length = Double(b.minutes)
                // Held where you took it, so it doesn't jump to the pointer.
                board.anchor = minute(s.y) - Double(size ? start + b.minutes : start)
                board.hold = size ? .size(id) : .move(id)
            } else if board.port.contains(s), board.grid.contains(s) {
                board.anchor = Double(Int(minute(s.y)) / 15 * 15); board.start = Int(board.anchor); board.minutes = 15; board.top = board.anchor; board.length = 15; board.hold = .new
            } else { return }
            nav.open = nil
        }
        let at = minute(g.location.y)
        func fit(_ m: Double) -> Int { max(0, min(24 * 60 - board.minutes, BlockTime.snap(Int(m.rounded())))) }
        // A new quarter hour: say so once, with a tap on a trackpad that has them.
        func land(_ start: Int, _ minutes: Int) {
            guard start != board.start || minutes != board.minutes else { return }
            board.start = start; board.minutes = minutes
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .drawCompleted)
        }
        switch board.hold {
        case .card:
            board.at = CGPoint(x: g.location.x - board.grab.width, y: g.location.y - board.grab.height)
            board.start = board.port.contains(g.location) ? fit(minute(g.location.y - board.grab.height)) : nil
        case .move:
            board.top = max(0, min(Double(24 * 60 - board.minutes), at - board.anchor)); land(fit(board.top), board.minutes)
        case .size:
            let start = board.start ?? 0
            board.length = max(15, min(Double(24 * 60 - start), at - board.anchor - board.top)); land(start, max(15, BlockTime.snap(Int(board.length.rounded()))))
        case .new:
            let end = max(0, min(24 * 60, at)), snapped = BlockTime.snap(Int(end.rounded())), first = Int(board.anchor)
            board.top = min(board.anchor, end); board.length = max(15, abs(end - board.anchor))
            let start = max(0, min(first, snapped)); land(start, max(15, min(24 * 60 - start, abs(snapped - first))))
        case nil: break
        }
    }

    private func drop() {
        guard let hold = board.hold, !board.settling else { return }
        guard let start = board.start else { withAnimation(.snappy(duration: 0.2)) { board.hold = nil }; return }
        switch hold {
        case .move, .size:
            // Glide to the quarter hour; the saved time is the same by then, so nothing jumps.
            board.settling = true
            withAnimation(still ? nil : .spring(duration: 0.26, bounce: 0.12)) { board.top = Double(start); board.length = Double(board.minutes) } completion: {
                guard board.settling, board.hold == hold else { return }
                board.settling = false; board.hold = nil; board.start = nil
            }
        case .card, .new: withAnimation(.snappy(duration: 0.2)) { board.hold = nil; board.start = nil }
        }
        switch hold {
        case .card(let id): Times.add(["date": nav.day, "assignment_id": id, "start": BlockTime.hhmm(start), "minutes": board.minutes], nav)
        case .move(let id), .size(let id): if let b = store.blocks[id] { Times.set(b, start: start, minutes: board.minutes, nav) }
        case .new: Times.add(["date": nav.day, "title": "New block", "start": BlockTime.hhmm(start), "minutes": board.minutes], nav) { nav.open = $0.id }
        }
    }
}

/// A slot at its time, or wherever the pointer has it.
private struct PlacedSlot: View {
    @Environment(DayBoard.self) private var board
    var slot: DayPlan.Slot, from: Int
    var body: some View {
        let mine = board.hold == .move(slot.id) || board.hold == .size(slot.id), k = DayPage.perMinute
        ZStack(alignment: .topLeading) {
            if mine, let s = board.start {
                // Where it will settle.
                RoundedRectangle(cornerRadius: 10).fill(Ink.accent.opacity(0.14)).strokeBorder(Ink.accent.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(height: CGFloat(board.minutes) * k - 2).offset(y: CGFloat(s - from) * k)
                    .animation(.snappy(duration: 0.14), value: board.minutes).animation(.snappy(duration: 0.14), value: s)
            }
            SlotView(slot: slot, height: CGFloat(mine ? board.length : Double(slot.minutes)) * k, held: mine ? board.start.map { BlockTime.range($0, board.minutes) } : nil)
                .offset(y: CGFloat((mine ? board.top : Double(slot.start)) - Double(from)) * k)
        }
        .zIndex(mine ? 1 : 0)
    }
}

private struct SlotView: View {
    @Environment(Navigator.self) private var nav
    @Environment(DayBoard.self) private var board
    var slot: DayPlan.Slot, height: CGFloat
    /// The time it would get, while it's being dragged.
    var held: String?
    @State private var hover = false
    /// How much of the bottom resizes it. Short blocks keep room to be picked up by.
    static func edge(_ height: CGFloat) -> CGFloat { min(11, height / 3) }

    var body: some View {
        let color = slot.hex.map { Ink.tint($0) } ?? Ink.quiet, own = slot.kind == .block
        HStack(alignment: .top, spacing: 9) {
            if own { Capsule().fill(color).frame(width: 4) }
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.title).fontWeight(.semibold).strikethrough(slot.done).foregroundStyle(slot.done ? Ink.quiet : Ink.ink).lineLimit(1)
                if height > 42 { Text(held ?? slot.line).monospacedDigit().font(.callout).foregroundStyle(Ink.quiet).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if let held, height <= 42 { Text(held).font(.callout.weight(.medium).monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize() }
            if slot.kind == .meeting { Text("Class").font(.callout).foregroundStyle(Ink.quiet) }
        }
        .padding(.horizontal, 10).padding(.vertical, height > 30 ? 6 : 1).frame(height: max(16, height - 2), alignment: .top).clipped()
        .background(own ? AnyShapeStyle(Ink.row) : AnyShapeStyle(color.opacity(0.2)), in: .rect(cornerRadius: 10))
        .modifier(SlotOutline(own: own, on: held != nil || nav.open == slot.id || nav.picked == slot.id))
        .overlay(alignment: .bottom) {
            if own {
                Capsule().fill(Ink.quiet.opacity(hover || held != nil ? 0.7 : 0)).frame(width: 30, height: 3).padding(.bottom, 3)
                    .frame(maxWidth: .infinity).frame(height: Self.edge(height), alignment: .bottom).contentShape(.rect).pointerStyle(.rowResize)
            }
        }
        .background { if held != nil { RoundedRectangle(cornerRadius: 10).fill(Color(0xFFFFFF, 0x262938)).shadow(color: .black.opacity(0.2), radius: 10, y: 5) } }.contentShape(.rect).onHover { hover = $0 }
        .help(own ? "Drag to move, or drag the bottom edge to change how long" : slot.kind == .meeting ? "Open this lecture" : slot.line)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("day")) } action: { board.slots[slot.id] = $0 }
        .onDisappear { board.slots[slot.id] = nil }
        .onTapGesture { if own { nav.picked = slot.id; nav.open = slot.id } else { openLecture() } }
        .pointerStyle(slot.kind == .meeting ? .link : nil)
        .popover(isPresented: Binding(get: { nav.open == slot.id }, set: { if !$0, nav.open == slot.id { nav.open = nil } }), arrowEdge: .trailing) {
            if let b = Store.shared.blocks[slot.id] { BlockDetail(block: b).environment(nav).buttonStyle(ClearGlass()) }
        }
        .contextMenu { if own, let b = Store.shared.blocks[slot.id] { Button("Remove This Time") { Times.remove(b, nav) } } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(slot.kind == .event ? [] : .isButton)
        .accessibilityAction { if own { nav.open = slot.id } else { openLecture() } }
    }
    private func openLecture() { if slot.kind == .meeting { nav.lecture(String(slot.id.dropFirst(6)), nav.day) } }
}

private struct SlotOutline: ViewModifier {
    var own: Bool, on: Bool
    func body(content: Content) -> some View { if own { content.modifier(Outline(on: on, radius: 10)) } else { content } }
}

/// The shaded place where what you're dragging will land.
private struct Landing: View {
    @Environment(DayBoard.self) private var board
    var from: Int
    var body: some View {
        if show, let s = board.start {
            let new = board.hold == .new, top = new ? board.top : Double(s), length = new ? board.length : Double(board.minutes)
            Text(BlockTime.range(s, board.minutes)).font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Ink.ink)
                .padding(.horizontal, 10).padding(.vertical, 2).frame(maxWidth: .infinity, alignment: .topLeading).frame(height: CGFloat(length) * DayPage.perMinute - 2, alignment: .topLeading)
                .background(Ink.accent.opacity(0.22), in: .rect(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Ink.accent, lineWidth: 1.5) }
                .offset(y: CGFloat(top - Double(from)) * DayPage.perMinute).allowsHitTesting(false)
                .animation(new ? nil : .snappy(duration: 0.14), value: s)
        }
    }
    private var show: Bool { switch board.hold { case .card, .new: true; default: false } }
}

private struct HeldTime: View {
    @Environment(DayBoard.self) private var board
    var body: some View {
        if case .card(let id) = board.hold, let a = Store.shared.assignment(id) {
            WorkCard(a: a, klass: Store.shared.klass(a.class_id), showDue: true)
                .background(Color(0xFFFFFF, 0x262938), in: .rect(cornerRadius: 11)).frame(width: board.width)
                .opacity(board.start == nil ? 1 : 0.85).shadow(color: .black.opacity(0.22), radius: 16, y: 9)
                .offset(x: board.at.x, y: board.at.y).allowsHitTesting(false)
        }
    }
}

/// A block's own pop-up: when, how long, and the progress of what it's for.
private struct BlockDetail: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    var block: WorkBlock
    @State private var title = ""

    var body: some View {
        let b = store.blocks[block.id] ?? block, a = b.assignment_id.flatMap { store.assignment($0) }, start = BlockTime.minutes(b.start) ?? 0
        VStack(alignment: .leading, spacing: 16) {
            if let a {
                VStack(alignment: .leading, spacing: 4) {
                    Text(a.title).font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                    Text([store.klass(a.class_id)?.name, "due " + Day.inline(a.due_date)].compactMap { $0 }.joined(separator: ", ")).foregroundStyle(Ink.quiet)
                }
            } else {
                FormField(hint: "What's this time for?", text: $title, submit: rename)
            }
            VStack(spacing: 9) {
                FormLine(name: "Starts") {
                    TimePill(time: String(format: "%02d:%02d", start / 60, start % 60), name: "Starts", none: nil) { Times.set(b, start: min(24 * 60 - b.minutes, BlockTime.minutes($0) ?? start), minutes: b.minutes, nav) }
                }
                FormLine(name: "Lasts") {
                    LengthPill(text: BlockTime.duration(b.minutes), less: { Times.set(b, start: start, minutes: max(15, b.minutes - 15), nav) }, more: { Times.set(b, start: start, minutes: min(24 * 60 - start, b.minutes + 15), nav) })
                }
            }
            if let a { ProgressPart(a: a) }
            HStack {
                Button("Remove This Time") { nav.open = nil; Times.remove(b, nav) }.controlSize(.large)
                Spacer()
                if let a { Button("Details") { nav.beside(a.id) }.controlSize(.large) }
            }
        }
        .padding(22).frame(width: 340).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .onAppear { title = b.title == "New block" ? "" : b.title }.onDisappear(perform: rename)
    }
    private func rename() {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard block.assignment_id == nil, !t.isEmpty, let b = store.blocks[block.id], t != b.title else { return }
        Task { await store.updateBlock(b.id, ["title": t]) }
    }
}
