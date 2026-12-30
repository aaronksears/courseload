import Foundation

/// One day's timeline: classes, calendar events and the work you've given a time.
struct DayPlan {
    enum Kind { case meeting, event, block }
    struct Slot: Identifiable, Equatable {
        var id: String, kind: Kind, title: String, sub: String, hex: String?, start: Int, end: Int
        var busy = true, done = false
        var minutes: Int { end - start }
        var line: String { [sub, BlockTime.range(start, minutes)].filter { !$0.isEmpty }.joined(separator: ", ") }
    }
    var slots: [Slot] = []
    var allDay: [CalEvent] = []
    /// Unfinished work for this day, overdue or due within three days, with no time on it yet.
    var needs: [Assignment] = []
    var from = 7 * 60, to = 23 * 60

    init(_ day: String, today: String, classes: [ClassInfo], terms: [TermInfo], events: [CalEvent], blocks: [WorkBlock], work: [Assignment]) {
        let named = Dictionary(classes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), jobs = Dictionary(work.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let weekday = Day.date(day).map { Day.calendar.component(.weekday, from: $0) - 1 }
        for c in classes {
            guard let s = BlockTime.minutes(c.start_time), let e = BlockTime.minutes(c.end_time), e > s, let weekday, Lectures.weekdays(c.meeting_days).contains(weekday) else { continue }
            if let t = terms.first(where: { $0.name == c.term }), let first = t.start_date, let last = t.end_date, day < first || day > last || t.dayOff(on: day) != nil { continue }
            slots.append(Slot(id: "class:" + c.id, kind: .meeting, title: c.name, sub: c.room ?? c.location ?? "", hex: c.color, start: s, end: e))
        }
        for e in events {
            guard !e.all_day, let s = BlockTime.minutes(e.start), let f = BlockTime.minutes(e.end) else { allDay.append(e); continue }
            slots.append(Slot(id: "event:" + e.key, kind: .event, title: e.title, sub: e.place, hex: e.color, start: s, end: max(f, s + 15), busy: e.busy))
        }
        for b in blocks {
            guard let s = BlockTime.minutes(b.start) else { continue }
            let a = b.assignment_id.flatMap { jobs[$0] }
            if b.assignment_id != nil, a == nil { continue } // its class is hidden or it was deleted
            slots.append(Slot(id: b.id, kind: .block, title: a?.title ?? b.title, sub: a.flatMap { named[$0.class_id]?.name } ?? "", hex: a.flatMap { named[$0.class_id]?.color }, start: s, end: s + b.minutes, done: a?.isDone ?? b.done))
        }
        slots.sort { ($0.start, $1.end, $0.id) < ($1.start, $0.end, $1.id) }
        from = min(from, (slots.map(\.start).min() ?? from) / 60 * 60)
        to = min(24 * 60, max(to, ((slots.map(\.end).max() ?? 0) + 59) / 60 * 60))
        let timed = Set(blocks.compactMap(\.assignment_id)), until = Day.add(3, to: day)
        needs = work.filter { a in !a.isDone && !timed.contains(a.id) && (a.plannedDate == day || (a.due_date <= until && (a.due_date >= day || day == today))) }
            .sorted { ($0.due_date, $0.due_time ?? "", $0.title) < ($1.due_date, $1.due_time ?? "", $1.title) }
    }

    /// Minutes of work given a time, not counting classes or events.
    var planned: Int { slots.filter { $0.kind == .block }.map(\.minutes).reduce(0, +) }

    /// The longest open stretch between `start` and 10 PM, half an hour or more.
    func longestFree(from start: Int, until end: Int = 22 * 60) -> (start: Int, end: Int)? {
        var at = start, best: (start: Int, end: Int)?
        for s in slots.filter(\.busy).map({ ($0.start, $0.end) }) + [(end, end)] {
            let stop = min(s.0, end)
            if stop - at >= 30, stop - at > (best.map { $0.end - $0.start } ?? 0) { best = (at, stop) }
            at = max(at, s.1)
        }
        return best
    }

    /// The first open spot that fits, looking from `start` in 15-minute steps.
    func firstFree(_ minutes: Int, from start: Int) -> Int {
        var s = Int((Double(start) / 15).rounded(.up)) * 15
        while let clash = slots.first(where: { $0.busy && s < $0.end && s + minutes > $0.start }) { s = Int((Double(clash.end) / 15).rounded(.up)) * 15 }
        return min(s, 24 * 60 - minutes)
    }

    static func length(_ a: Assignment) -> Int { max(15, BlockTime.snap(a.estimated_minutes ?? 60)) }
}
