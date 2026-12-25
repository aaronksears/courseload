import SwiftUI

// The daily planner (the web's touch/TouchDay.jsx and BlockSheet.jsx).
// Tap an open time to add a block, tap a block to change its time, length or
// status, or press and hold a block and drag it. Assignments get time from the
// "To plan" list with the calendar button.

/// Time helpers for the planner (lib/blocks.js). Times are "HH:mm" strings, like the API.
enum BlockTime {
    static func minutes(_ hhmm: String?) -> Int? {
        guard let p = hhmm?.split(separator: ":").compactMap({ Int($0) }), let h = p.first else { return nil }
        return h * 60 + (p.count > 1 ? p[1] : 0)
    }
    static func hhmm(_ mins: Int) -> String {
        let m = max(0, min(24 * 60 - 1, mins))
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
    static func snap(_ mins: Int, step: Int = 15) -> Int { Int((Double(mins) / Double(step)).rounded()) * step }

    /// "9 AM", "9:30", "12 PM".
    static func clock(_ mins: Int, period: Bool = true) -> String {
        let h = (mins / 60) % 24, m = mins % 60
        let h12 = h % 12 == 0 ? 12 : h % 12
        let time = m == 0 ? "\(h12)" : "\(h12):\(String(format: "%02d", m))"
        return period ? "\(time) \(h < 12 ? "AM" : "PM")" : time
    }
    /// "9 to 10:30 AM", "11 AM to 1 PM".
    static func range(_ start: Int, _ minutes: Int) -> String {
        let end = start + minutes
        let same = start / 720 == end / 720
        return "\(clock(start, period: !same)) to \(clock(end))"
    }
    /// "1h 30m", "45m", "2h".
    static func duration(_ mins: Int) -> String {
        let h = mins / 60, m = mins % 60
        return h > 0 && m > 0 ? "\(h)h \(m)m" : h > 0 ? "\(h)h" : "\(m)m"
    }

    /// Side-by-side columns for overlapping items: (lane, lanes) for each, in order.
    static func lanes(_ items: [(start: Int, end: Int)]) -> [(lane: Int, lanes: Int)] {
        var out = Array(repeating: (lane: 0, lanes: 1), count: items.count)
        let order = items.indices.sorted { items[$0].start != items[$1].start ? items[$0].start < items[$1].start : items[$0].end > items[$1].end }
        var cluster: [Int] = [], clusterEnd = -1
        func flush() {
            var ends: [Int] = []
            for i in cluster {
                var lane = ends.firstIndex { $0 <= items[i].start } ?? -1
                if lane == -1 { lane = ends.count; ends.append(0) }
                ends[lane] = items[i].end
                out[i].lane = lane
            }
            for i in cluster { out[i].lanes = ends.count }
            cluster = []
        }
        for i in order {
            if items[i].start >= clusterEnd && !cluster.isEmpty { flush() }
            cluster.append(i)
            clusterEnd = max(clusterEnd, items[i].end)
        }
        if !cluster.isEmpty { flush() }
        return out
    }

    /// Class codes used by meeting_days ("M,W,F"), Sunday first.
    static let dayCodes = ["Su", "M", "Tu", "W", "Th", "F", "Sa"]
}

/// What the block sheet is adding or changing.
struct BlockTarget: Identifiable {
    enum Kind { case new, schedule, edit }
    let id = UUID()
    var kind: Kind
    var start: Int
    var minutes: Int
    var assignmentId: String?
    var block: WorkBlock?
}

struct DayScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var phase

    @State private var tab = "timeline"
    @State private var sheet: BlockTarget?
    @State private var now = Date()
    @State private var loadError: String?
    @ObservedObject private var schedules = Schedules.shared

    /// One hour is 72 points, as on the web.
    static let perMinute: CGFloat = 72 / 60

    private var day: String { router.day ?? Day.today }
    private var isToday: Bool { day == Day.today }
    private var wide: Bool { sizeClass == .regular }

    private var blocks: [WorkBlock] {
        store.blocks(on: day).filter { $0.assignment_id == nil || store.assignment($0.assignment_id) != nil }
    }

    private var forToday: [Assignment] {
        store.visibleAssignments.filter { $0.plannedDate == day }.sorted { a, b in
            if a.isDone != b.isDone { return !a.isDone }
            return (a.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99") < (b.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99")
        }
    }

    private var dueSoon: [Assignment] {
        let until = Day.add(3, to: day)
        return store.visibleAssignments
            .filter { !$0.isDone && $0.plannedDate != day && $0.due_date >= day && $0.due_date <= until }
            .sorted { $0.due_date < $1.due_date }
            .prefix(8).map { $0 }
    }

    private func plannedMinutes(_ id: String) -> Int {
        blocks.filter { $0.assignment_id == id }.map(\.minutes).reduce(0, +)
    }

    struct Meeting: Identifiable {
        var klass: ClassInfo
        var start: Int
        var end: Int
        var id: String { klass.id }
    }

    private var meetings: [Meeting] {
        guard let d = Day.date(day) else { return [] }
        let code = BlockTime.dayCodes[Day.calendar.component(.weekday, from: d) - 1]
        return store.visibleClasses.compactMap { c in
            guard let s = BlockTime.minutes(c.start_time), let e = BlockTime.minutes(c.end_time), e > s,
                  (c.meeting_days ?? "").split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }).contains(code),
                  inTerm(c) else { return nil }
            return Meeting(klass: c, start: s, end: e)
        }
    }

    /// Not before its term starts, after it ends, or on a day off (when the term has dates).
    private func inTerm(_ c: ClassInfo) -> Bool {
        guard let t = store.terms.first(where: { $0.name == c.term }), let s = t.start_date, let e = t.end_date else { return true }
        if day < s || day > e { return false }
        return t.dayOff(on: day) == nil
    }

    /// Your calendar's events with a time today; all-day ones sit above the timeline.
    private var timedEvents: [ScheduleMath.Item] {
        ScheduleMath.items(DaySchedule(date: day, meetings: [], events: schedules.events[day] ?? [], blocks: [], work: []))
    }

    private var span: (start: Int, end: Int) {
        let times = blocks.compactMap { b in BlockTime.minutes(b.start).map { ($0, $0 + b.minutes) } } + meetings.map { ($0.start, $0.end) } + timedEvents.map { ($0.start, $0.end) }
        let start = min(7 * 60, times.map { $0.0 / 60 * 60 }.min() ?? 7 * 60)
        let end = min(24 * 60, max(23 * 60, times.map { Int((Double($0.1) / 60).rounded(.up)) * 60 }.max() ?? 0))
        return (start, end)
    }

    private var nowMinute: Int? {
        guard isToday else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        let total = blocks.map(\.minutes).reduce(0, +)
        let list = forToday
        let withTime = list.filter { plannedMinutes($0.id) > 0 }.count
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    header
                    PersonPicker(schedules: schedules)
                    if schedules.who != "me" { SharedDayView(ids: schedules.ids, day: day) } else {
                    summary(total: total, count: list.count, withTime: withTime)
                    if let loadError {
                        Label(loadError, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("To-do").displayFont(20).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                        DayTodos(day: day).id(day)
                    }
                    if wide {
                        HStack(alignment: .top, spacing: 20) {
                            VStack(spacing: 16) {
                                listPanel
                                Button { addFree() } label: { Label("Add a block", systemImage: "plus") }
                                    .buttonStyle(.ghost(fullWidth: true))
                            }
                            .frame(width: 340)
                            timeline
                        }
                    } else {
                        HStack(spacing: 8) {
                            PillSegmented(selection: $tab, options: [
                                ("timeline", "Timeline"),
                                ("list", list.isEmpty ? "To plan" : "To plan (\(list.count - withTime))"),
                            ])
                            Button { addFree() } label: {
                                Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                                    .frame(width: 48, height: 48)
                                    .background(Theme.surface, in: Circle())
                                    .overlay(Circle().strokeBorder(Theme.line))
                                    .shadow(color: Theme.shadow.opacity(0.08), radius: 6, y: 2)
                            }
                            .buttonStyle(PressableStyle(scale: 0.92))
                            .accessibilityLabel("Add a block")
                        }
                        if tab == "timeline" { timeline } else { listPanel }
                    }
                    }
                }
                .pageInsets()
                .padding(.bottom, 24)
            }
            .refreshable { await store.load(); await load(); await schedules.loadPeople(); await schedules.loadEvents(from: day, to: day) }
            .paperBackground()
            // Calendar events, again when you come back to the app or change a calendar in Settings.
            .task(id: "\(day)|\(phase == .active)|\(schedules.version)") {
                if phase == .active { await schedules.loadPeople(); await schedules.loadEvents(from: day, to: day) }
            }
            .task(id: day) {
                await load()
                if isToday && schedules.who == "me" && (tab == "timeline" || wide) {
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation { proxy.scrollTo("now", anchor: .center) }
                }
            }
            .onChange(of: tab) {
                if tab == "timeline" && isToday {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { proxy.scrollTo("now", anchor: .center) }
                }
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .sheet(item: $sheet) { target in
            BlockSheet(target: target, onSave: { save(target, $0) }, onRemove: { id in
                sheet = nil
                Task { await store.deleteBlock(id) }
            }, onOpenAssignment: { id in
                sheet = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { router.openAssignment(id) }
            })
            .presentationDetents([.large])
            .presentationBackground(Theme.surface)
        }
    }

    private func load() async {
        loadError = nil
        let before = store.blocks(on: day).count
        await store.loadBlocks(from: day, to: day)
        if store.offline && before == 0 { loadError = "Couldn't load this day's blocks." }
    }

    // MARK: header and summary

    private var header: some View {
        PageHeader(eyebrow: isToday ? "Today" : Day.format(day, "EEEE"), title: Day.format(day, "MMMd")) {
            DateSwitcher(previous: "Previous day", next: "Next day",
                         onPrevious: { router.day = Day.add(-1, to: day) },
                         onToday: { router.day = nil },
                         onNext: { router.day = Day.add(1, to: day) })
        }
    }

    private func summary(total: Int, count: Int, withTime: Int) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(BlockTime.duration(total))
                    .displayFont(36, relativeTo: .largeTitle).monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1).fixedSize()
                Text("planned").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.55))
            }
            VStack(alignment: .leading, spacing: 6) {
                ProgressBar(value: count == 0 ? 0 : Double(withTime) / Double(count))
                Text(count == 0 ? "Nothing planned for this day" : "\(withTime) of \(count) have time set aside")
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Theme.ink.opacity(0.6))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .card(padding: 0)
        .accessibilityElement(children: .combine)
    }

    // MARK: list

    private var listPanel: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("For this day").displayFont(20).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text("From your weekly planner. Tap the calendar button to give one a time.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    .padding(.bottom, 8)
                if forToday.isEmpty {
                    Text("Nothing planned for this day")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5))
                        .frame(maxWidth: .infinity).padding(.vertical, 32)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                } else {
                    VStack(spacing: 8) { ForEach(forToday) { listRow($0) } }
                }
            }
            if !dueSoon.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Due soon").displayFont(20).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Text("Due in the next three days and planned for another day.")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                        .padding(.bottom, 8)
                    VStack(spacing: 8) { ForEach(dueSoon) { listRow($0) } }
                }
            }
        }
    }

    private func listRow(_ a: Assignment) -> some View {
        var data = store.row(a, showDate: a.plannedDate != day)
        let planned = plannedMinutes(a.id)
        if planned > 0 { data.note = "\(BlockTime.duration(planned)) on the timeline" }
        return AssignmentRow(data: data,
                             onStatus: { s in Task { await store.setStatus(a.id, s) } },
                             onOpen: { router.openAssignment(a.id) }) {
            Button { schedule(a) } label: {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .accessibilityLabel("Set aside time for \(a.title)")
        }
        .accessibilityAction(named: "Set aside time") { schedule(a) }
    }

    // MARK: timeline

    private var timeline: some View {
        // One copy of the day for the positions and the drawing: the drawing can run later,
        // after more has loaded, and would ask for positions that aren't there.
        let meetings = self.meetings, blocks = self.blocks, timedEvents = self.timedEvents
        let (start, end) = span
        let pm = Self.perMinute
        let items: [(start: Int, end: Int)] = meetings.map { ($0.start, $0.end) }
            + blocks.map { b in let s = BlockTime.minutes(b.start) ?? 0; return (s, s + b.minutes) }
            + timedEvents.map { ($0.start, $0.end) }
        let lanes = BlockTime.lanes(items)
        let hours = Array(stride(from: start / 60, to: end / 60, by: 1))
        let allDay = (schedules.events[day] ?? []).filter(\.all_day)
        return VStack(spacing: 12) {
            if !allDay.isEmpty { EventList(events: allDay) }
            HStack(alignment: .top, spacing: 0) {
                // Hour labels
                VStack(spacing: 0) {
                    ForEach(hours, id: \.self) { h in
                        Text(BlockTime.clock(h * 60))
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.ink.opacity(0.5))
                            .frame(width: 52, height: 60 * pm, alignment: .topTrailing)
                            .padding(.trailing, 8)
                            .offset(y: -8)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.large) // fixed hour rows: keep the labels whole
                .accessibilityHidden(true)

                GeometryReader { g in
                    let w = g.size.width
                    ZStack(alignment: .topLeading) {
                        grid(height: CGFloat(end - start) * pm)
                            .contentShape(Rectangle())
                            .onTapGesture(coordinateSpace: .local) { p in
                                let m = start + Int(p.y / pm)
                                let s = max(start, min(end - 30, m / 30 * 30))
                                sheet = BlockTarget(kind: .new, start: s, minutes: 60)
                            }
                            .accessibilityElement()
                            .accessibilityLabel("Timeline")
                            .accessibilityHint("Double-tap to add a block")
                            .accessibilityAction { addFree() }

                        ForEach(Array(meetings.enumerated()), id: \.element.id) { i, m in
                            let l = lanes[i]
                            MeetingView(meeting: m)
                                .frame(width: w * CGFloat(1) / CGFloat(l.lanes) - 6,
                                       height: max(26, CGFloat(m.end - m.start) * pm - 2))
                                .offset(x: w * CGFloat(l.lane) / CGFloat(l.lanes) + 3, y: CGFloat(m.start - start) * pm)
                        }
                        ForEach(Array(timedEvents.enumerated()), id: \.element.id) { k, x in
                            let l = lanes[meetings.count + blocks.count + k]
                            TimelineItem(item: x, height: max(26, CGFloat(x.end - x.start) * pm - 2))
                                .frame(width: w / CGFloat(l.lanes) - 6)
                                .offset(x: w * CGFloat(l.lane) / CGFloat(l.lanes) + 3, y: CGFloat(x.start - start) * pm)
                                .allowsHitTesting(false)
                        }
                        ForEach(Array(blocks.enumerated()), id: \.element.id) { j, b in
                            let l = lanes[meetings.count + j]
                            let s = BlockTime.minutes(b.start) ?? 0
                            TimelineBlock(block: b, assignment: store.assignment(b.assignment_id),
                                          klass: store.klass(store.assignment(b.assignment_id)?.class_id),
                                          height: max(26, CGFloat(b.minutes) * pm - 2),
                                          onTap: { edit(b) },
                                          onDrop: { dy in moveBlock(b, by: dy, start: start, end: end) })
                                .frame(width: w / CGFloat(l.lanes) - 6)
                                .offset(x: w * CGFloat(l.lane) / CGFloat(l.lanes) + 3, y: CGFloat(s - start) * pm)
                        }
                        if let n = nowMinute, n >= start, n <= end {
                            HStack(spacing: 0) {
                                Circle().fill(Theme.bloom).frame(width: 12, height: 12).offset(x: -4)
                                Rectangle().fill(Theme.bloom).frame(height: 2)
                            }
                            // Padding, not an offset, so scrollTo("now") finds where it is.
                            .padding(.top, max(0, CGFloat(n - start) * pm - 6))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .id("now")
                        }
                    }
                }
                .frame(height: CGFloat(end - start) * pm)
            }
            .padding(.top, 8)
            Text("Tap an open time to add a block. Tap a block to change it, or hold and drag to move it.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
        }
        .padding(12)
        .card(padding: 0)
    }

    private func grid(height: CGFloat) -> some View {
        let pm = Self.perMinute
        return Canvas { ctx, size in
            var y: CGFloat = 0
            var half = false
            while y < size.height {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
                ctx.stroke(p, with: .color(Theme.line.opacity(half ? 0.35 : 0.8)), lineWidth: 1)
                y += 30 * pm
                half.toggle()
            }
        }
        .frame(height: height)
        .background(Theme.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
    }

    // MARK: changes

    /// The first open spot that fits, from now (today) or 9 AM, in 15-minute steps.
    private func freeSlot(_ minutes: Int) -> Int {
        let (start, _) = span
        var s = isToday ? max(start, BlockTime.snap((nowMinute ?? 0) + 7)) : 9 * 60
        let taken = blocks.compactMap { b in BlockTime.minutes(b.start).map { ($0, $0 + b.minutes) } } + meetings.map { ($0.start, $0.end) } + timedEvents.filter(\.busy).map { ($0.start, $0.end) }
        for _ in 0..<96 {
            guard let clash = taken.first(where: { s < $0.1 && s + minutes > $0.0 }) else { break }
            s = Int((Double(clash.1) / 15).rounded(.up)) * 15
        }
        return min(s, 24 * 60 - minutes)
    }

    private func addFree() { sheet = BlockTarget(kind: .new, start: freeSlot(60), minutes: 60) }

    private func schedule(_ a: Assignment) {
        let minutes = max(15, BlockTime.snap(a.estimated_minutes ?? 60))
        sheet = BlockTarget(kind: .schedule, start: freeSlot(minutes), minutes: minutes, assignmentId: a.id)
    }

    private func edit(_ b: WorkBlock) {
        sheet = BlockTarget(kind: .edit, start: BlockTime.minutes(b.start) ?? 0, minutes: b.minutes, assignmentId: b.assignment_id, block: b)
    }

    private func save(_ t: BlockTarget, _ patch: (start: Int, minutes: Int, title: String)) {
        sheet = nil
        Task {
            switch t.kind {
            case .edit:
                if let b = t.block { await store.updateBlock(b.id, ["start": BlockTime.hhmm(patch.start), "minutes": patch.minutes]) }
            case .schedule:
                _ = await store.createBlock(["date": day, "assignment_id": t.assignmentId ?? "", "start": BlockTime.hhmm(patch.start), "minutes": patch.minutes])
            case .new:
                _ = await store.createBlock(["date": day, "title": patch.title, "start": BlockTime.hhmm(patch.start), "minutes": patch.minutes])
            }
        }
    }

    private func moveBlock(_ b: WorkBlock, by dy: CGFloat, start: Int, end: Int) {
        guard let s = BlockTime.minutes(b.start) else { return }
        let next = max(start, min(end - b.minutes, BlockTime.snap(s + Int(dy / Self.perMinute))))
        if BlockTime.hhmm(next) != b.start {
            Task { await store.updateBlock(b.id, ["start": BlockTime.hhmm(next)]) }
        }
    }
}

// MARK: timeline pieces

/// A class meeting: dashed and striped in the class color, behind the blocks.
private struct MeetingView: View {
    var meeting: DayScreen.Meeting

    var body: some View {
        let c = Color(hex: meeting.klass.color)
        let place = [meeting.klass.location, meeting.klass.room].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ")
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 1) {
                Text(meeting.klass.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(1)
                if g.size.height > 44 {
                    Label(place.isEmpty ? "Class" : "Class · \(place)", systemImage: "mappin")
                        .labelStyle(TightLabel())
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(1)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .background {
                Canvas { ctx, size in
                    // 135° stripes, 6 on and 6 off, like the web's gradient.
                    var x: CGFloat = -size.height
                    while x < size.width {
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height))
                        p.addLine(to: CGPoint(x: x + size.height, y: 0))
                        ctx.stroke(p, with: .color(c.opacity(0.1)), lineWidth: 6)
                        x += 17
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(c.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(meeting.klass.name) class, \(BlockTime.range(meeting.start, meeting.end - meeting.start))")
    }
}

/// A block of time: tap to change it, hold and drag to move it.
private struct TimelineBlock: View {
    var block: WorkBlock
    var assignment: Assignment?
    var klass: ClassInfo?
    var height: CGFloat
    var onTap: () -> Void
    var onDrop: (CGFloat) -> Void

    @GestureState private var drag: CGFloat = 0
    @State private var lifted = false

    var body: some View {
        let color = klass.map { Color(hex: $0.color) } ?? Theme.accent
        let done = assignment?.isDone ?? block.done
        let short = height < 46
        let start = BlockTime.minutes(block.start) ?? 0
        VStack(alignment: .leading, spacing: 2) {
            Text(assignment?.title ?? block.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .strikethrough(done)
                .opacity(done ? 0.55 : 1)
                .lineLimit(1)
            if !short {
                Text(BlockTime.range(start, block.minutes) + (assignment.map { " · \($0.kind.label)" } ?? ""))
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.65)).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, short ? 0 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: short ? .leading : .topLeading)
        .frame(height: height)
        .background(color.mix(with: Theme.surface, by: 0.84), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(color.opacity(0.45)))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12, style: .continuous).fill(color).frame(width: 5)
        }
        .shadow(color: Theme.shadow.opacity(lifted ? 0.3 : 0), radius: 12, y: 6)
        .scaleEffect(lifted ? 1.02 : 1)
        .offset(y: drag)
        .zIndex(lifted ? 2 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture(perform: onTap)
        .gesture(
            LongPressGesture(minimumDuration: 0.3)
                .onEnded { _ in withAnimation(.snappy(duration: 0.15)) { lifted = true } }
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating($drag) { value, state, _ in
                    if case .second(true, let d?) = value { state = d.translation.height }
                }
                .onEnded { value in
                    withAnimation(.snappy(duration: 0.15)) { lifted = false }
                    if case .second(true, let d?) = value { onDrop(d.translation.height) }
                }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, new in new }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(assignment?.title ?? block.title), \(BlockTime.range(start, block.minutes))\(done ? ", done" : "")")
        .accessibilityHint("Double-tap to change the time")
    }
}

// MARK: the block sheet

/// Add, schedule or change one block of time. Start and length have big steppers
/// (the touch stand-in for dragging a block's edges).
struct BlockSheet: View {
    var target: BlockTarget
    var onSave: ((start: Int, minutes: Int, title: String)) -> Void
    var onRemove: (String) -> Void
    var onOpenAssignment: (String) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var start = 9 * 60
    @State private var minutes = 60
    @State private var loaded = false
    @FocusState private var titleFocused: Bool

    private static let lengths = [15, 30, 45, 60, 90, 120, 180]

    private var assignment: Assignment? { store.assignment(target.assignmentId) }
    private var block: WorkBlock? { target.block.flatMap { store.blocks[$0.id] } ?? target.block }

    private var sheetTitle: String {
        switch target.kind {
        case .new: "Add a block"
        case .schedule: "Set aside time"
        case .edit: assignment?.title ?? block?.title ?? "Block"
        }
    }
    private var canSave: Bool { target.kind != .new || !title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if target.kind == .schedule, let a = assignment {
                        Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                    if target.kind == .new {
                        TextField("", text: $title, prompt: Text("What's this time for? Study group, gym…").foregroundStyle(Theme.ink.opacity(0.35)))
                            .focused($titleFocused)
                            .submitLabel(.done)
                            .modifier(InputFieldStyle(focused: titleFocused))
                    }
                    if target.kind == .edit, let b = block {
                        StatusPicker(status: Binding(
                            get: { assignment?.workStatus ?? (b.done ? .done : .notStarted) },
                            set: { s in
                                if let a = assignment { Task { await store.setStatus(a.id, s) } }
                                else { Task { await store.updateBlock(b.id, ["done": s == .done]) } }
                            }
                        ))
                    }

                    stepper("Starts",
                            minus: { start = clampStart(BlockTime.snap(start) - 15) },
                            plus: { start = clampStart(BlockTime.snap(start) + 15) }) {
                        DatePicker("Start time", selection: Binding(
                            get: { QuickAddSheet.timeDate(BlockTime.hhmm(start)) },
                            set: { d in
                                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                start = clampStart((c.hour ?? 0) * 60 + (c.minute ?? 0))
                            }
                        ), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        stepper("Length",
                                minus: { minutes = max(15, minutes - 15) },
                                plus: { minutes = min(24 * 60 - start, minutes + 15) }) {
                            Text(BlockTime.duration(minutes)).font(.body.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                        }
                        FlowRow(spacing: 6, lineSpacing: 6) {
                            ForEach(Self.lengths, id: \.self) { m in
                                let on = m == minutes
                                Button { minutes = m } label: {
                                    Text(BlockTime.duration(m))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(on ? Theme.paper : Theme.ink.opacity(0.7))
                                        .padding(.horizontal, 14).frame(height: 40)
                                        .background(on ? Theme.ink : Theme.surface, in: Capsule())
                                        .overlay(Capsule().strokeBorder(on ? Theme.ink : Theme.line))
                                }
                                .buttonStyle(PressableStyle(scale: 0.95))
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                    }

                    Text(BlockTime.range(start, minutes))
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                        .frame(maxWidth: .infinity)

                    if target.kind == .edit, let b = block {
                        Divider().overlay(Theme.line)
                        HStack(spacing: 8) {
                            if let a = assignment {
                                Button { onOpenAssignment(a.id) } label: { Label("Details", systemImage: "arrow.up.left.and.arrow.down.right") }
                                    .buttonStyle(.ghost(fullWidth: true))
                            } else {
                                Spacer().frame(maxWidth: .infinity)
                            }
                            Button(role: .destructive) { onRemove(b.id) } label: { Label("Take off", systemImage: "trash") }
                                .buttonStyle(.danger(fullWidth: true))
                        }
                    }
                }
                .padding(16)
            }
            .safeAreaInset(edge: .bottom) {
                Button(target.kind == .edit ? "Save" : target.kind == .schedule ? "Add \(BlockTime.range(start, minutes))" : "Add block") {
                    guard canSave else { return }
                    onSave((start, minutes, title.trimmingCharacters(in: .whitespaces)))
                }
                .buttonStyle(.primary(fullWidth: true))
                .disabled(!canSave)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Theme.surface)
            }
            .background(Theme.surface)
            .navigationTitle(sheetTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            title = target.block?.title ?? ""
            start = target.start
            minutes = target.minutes
            if target.kind == .new { titleFocused = true }
        }
    }

    private func clampStart(_ m: Int) -> Int { max(0, min(24 * 60 - minutes, m)) }

    private func stepper<C: View>(_ label: String, minus: @escaping () -> Void, plus: @escaping () -> Void, @ViewBuilder _ center: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            HStack(spacing: 8) {
                stepButton("minus", "\(label): 15 minutes less", minus)
                center()
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.wash.opacity(0.5), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
                stepButton("plus", "\(label): 15 minutes more", plus)
            }
        }
    }

    private func stepButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                .frame(width: 48, height: 48)
                .background(Theme.surface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.line))
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}
