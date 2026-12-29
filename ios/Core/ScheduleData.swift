import CryptoKit
import Foundation

// Class times, calendars and family schedules, without any screens.

struct CalEvent: Codable, Hashable, Identifiable {
    var key: String
    var title: String
    var place: String
    var calendar: String
    var color: String
    var all_day: Bool
    var busy: Bool
    var start: String
    var end: String
    var id: String { key }

    var time: String {
        guard !all_day, let s = BlockTime.minutes(start), let e = BlockTime.minutes(end) else { return "All day" }
        return s == e ? BlockTime.clock(s) : BlockTime.range(s, e - s)
    }
}

struct DaySchedule: Codable, Hashable {
    struct Meeting: Codable, Hashable { var title: String; var color: String; var place: String; var start: String; var end: String }
    struct Block: Codable, Hashable {
        var title: String; var klass: String; var color: String; var start: String; var minutes: Int
        enum CodingKeys: String, CodingKey { case title, color, start, minutes, klass = "class" }
    }
    struct Work: Codable, Hashable {
        var title: String; var klass: String; var color: String; var type: String
        var due: Bool; var due_date: String; var due_time: String?
        enum CodingKeys: String, CodingKey { case title, color, type, due, due_date, due_time, klass = "class" }
    }
    var date: String
    var meetings: [Meeting]
    var events: [CalEvent]
    var blocks: [Block]
    var work: [Work]
}

struct PersonSchedule: Codable {
    struct Person: Codable { var id: String; var name: String }
    struct Shares: Codable { var classes: Bool; var week: Bool; var day: Bool }
    struct Klass: Codable, Hashable { var name: String; var color: String; var days: String; var start: String; var end: String; var place: String }
    var person: Person
    var shares: Shares
    var days: [DaySchedule]
    var classes: [Klass]
    var first: String { ScheduleMath.first(person.name) }
}

struct FamilyPerson: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var me: Bool
    var classes: Bool
    var week: Bool
    var day: Bool
}

enum ScheduleMath {
    enum Kind { case klass, event, block }
    struct Item: Identifiable, Hashable {
        var id: String
        var kind: Kind
        var title: String
        var sub: String
        var color: String
        var start: Int
        var end: Int
        var busy: Bool
    }
    struct Gap: Hashable { var start: Int; var end: Int }

    static func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    static func items(_ day: DaySchedule) -> [Item] {
        var out: [Item] = []
        for (i, m) in day.meetings.enumerated() {
            guard let s = BlockTime.minutes(m.start), let e = BlockTime.minutes(m.end) else { continue }
            out.append(Item(id: "m\(i)", kind: .klass, title: m.title, sub: m.place, color: m.color, start: s, end: e, busy: true))
        }
        for x in day.events where !x.all_day {
            guard let s = BlockTime.minutes(x.start), let e = BlockTime.minutes(x.end) else { continue }
            out.append(Item(id: x.key, kind: .event, title: x.title, sub: x.place, color: x.color, start: s, end: e, busy: x.busy))
        }
        for (i, b) in day.blocks.enumerated() {
            guard let s = BlockTime.minutes(b.start) else { continue }
            out.append(Item(id: "b\(i)", kind: .block, title: b.title, sub: b.klass, color: b.color, start: s, end: s + b.minutes, busy: true))
        }
        return out.sorted { ($0.start, $1.end) < ($1.start, $0.end) }
    }

    /// The stretches between 8 AM and 10 PM when nobody has anything on, 30 minutes or longer.
    static func free(_ days: [DaySchedule], from: Int = 8 * 60, to: Int = 22 * 60, min shortest: Int = 30) -> [Gap] {
        var out: [Gap] = [], at = from
        let taken = days.flatMap(items).filter(\.busy).sorted { $0.start < $1.start }.map { ($0.start, $0.end) }
        for (s, e) in taken + [(to, to)] {
            let end = min(s, to)
            if end - at >= shortest { out.append(Gap(start: at, end: end)) }
            at = max(at, e)
        }
        return out
    }

    /// Events on everyone's calendar show once across all columns, unless something else is on then.
    static func split(_ days: [DaySchedule]) -> (together: [Item], columns: [[Item]]) {
        let columns = days.map(items)
        guard columns.count > 1 else { return ([], columns) }
        let together = columns[0].filter { x in
            x.kind == .event && columns.allSatisfy { c in
                c.contains { $0.id == x.id } && !c.contains { $0.id != x.id && $0.start < x.end && $0.end > x.start }
            }
        }
        let keys = Set(together.map(\.id))
        return (together, columns.map { $0.filter { !keys.contains($0.id) } })
    }

    static func splitEvents(_ days: [DaySchedule]) -> (together: [CalEvent], days: [DaySchedule]) {
        guard days.count > 1 else { return ([], days) }
        let together = days[0].events.filter { e in days.allSatisfy { $0.events.contains { $0.key == e.key } } }
        let keys = Set(together.map(\.key))
        return (together, days.map { var d = $0; d.events.removeAll { keys.contains($0.key) }; return d })
    }
}

/// Who's in the family, whose schedule is on screen, and your own calendar events
/// (kept on the phone, so they still show offline).
@MainActor final class Schedules: ObservableObject {
    static let shared = Schedules()

    @Published private(set) var people: [FamilyPerson] = []
    @Published private(set) var events: [String: [CalEvent]] = [:]
    /// Goes up when a calendar changes in Settings. Week and Day stay loaded behind the other tabs, so
    /// they load again when this does, whichever week they're on.
    @Published private(set) var version = 0
    /// "me", one person's id, or "all". Kept while you move between Day and Week.
    @Published var chosen = "me"
    private var account = ""

    private struct Saved: Codable { var account: String; var events: [String: [CalEvent]] }
    private static let file = URL.cachesDirectory.appending(path: "calendar-events.json")
    private static var currentAccount: String {
        // Only a fingerprint: the sign-in itself never goes in the file.
        let id = "\(SharedStore.serverURL?.absoluteString ?? "")|\(SharedStore.token ?? "")"
        return SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// A different account signed in: nothing from the last one may show.
    private func checkAccount() {
        let now = Self.currentAccount
        guard now != account else { return }
        account = now
        people = []
        chosen = "me"
        let saved = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        events = saved?.account == now ? saved!.events : [:]
    }

    var others: [FamilyPerson] { people.filter { !$0.me && ($0.classes || $0.week || $0.day) } }
    var who: String { chosen == "all" ? (others.isEmpty ? "me" : "all") : others.contains { $0.id == chosen } ? chosen : "me" }
    var ids: [String] { who == "all" ? people.filter(\.me).map(\.id) + others.map(\.id) : [who] }

    func loadPeople() async {
        checkAccount()
        if let p = try? await APIClient.shared?.get("/schedule/people", as: [FamilyPerson].self) { people = p }
    }

    func loadEvents(from start: String, to end: String) async {
        checkAccount()
        guard let mine = try? await Self.fetch("me", view: "week", from: start, to: end) else { return }
        for d in mine.days { events[d.date] = d.events }
        let oldest = Day.add(-14, to: Day.today)
        let keep = Saved(account: account, events: events.filter { $0.key >= oldest })
        if let data = try? JSONEncoder().encode(keep) { try? data.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }

    /// A calendar was added, removed or had events hidden: forget every saved day, then load this week.
    func calendarsChanged() async {
        events = [:]
        await loadEvents(from: Day.weekStart(Day.today), to: Day.add(6, to: Day.weekStart(Day.today)))
        version += 1
    }

    static func fetch(_ person: String, view: String, from start: String, to end: String) async throws -> PersonSchedule {
        guard let api = APIClient.shared else { throw APIError.http(401, "") }
        var query = ["view": view, "start": start, "end": end]
        if person != "me" { query["person"] = person } // the server takes no person as yourself
        return try await api.get("/schedule", query: query, as: PersonSchedule.self)
    }
}
