import Foundation

// The to-do list's data (the web's lib/todos.js). The screens are in App/Native/Todos.swift.

struct Todo: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    /// The day it shows on in Week and Day; nil = any time.
    var date: String?
    var status: String

    var workStatus: WorkStatus { WorkStatus(rawValue: status) ?? .notStarted }
    var isDone: Bool { status == "done" }
    var isLate: Bool { !isDone && date.map { $0 < Day.today } == true }

    /// Same order as lib/todos.js: by day, undated last, and otherwise as they were added.
    static func open(_ list: [Todo]) -> [Todo] { sorted(list.filter { !$0.isDone }) { ($0.date ?? "9999") < ($1.date ?? "9999") } }
    static func done(_ list: [Todo]) -> [Todo] { sorted(list.filter(\.isDone)) { ($0.date ?? "") > ($1.date ?? "") } }
    static func on(_ day: String, _ list: [Todo]) -> [Todo] {
        let mine = list.filter { $0.date == day }
        return mine.filter { !$0.isDone } + mine.filter(\.isDone)
    }
    /// Unfinished ones that aren't on the days shown: other weeks, and any time.
    static func other(_ list: [Todo], days: [String]) -> [Todo] { open(list).filter { t in t.date.map { !days.contains($0) } ?? true } }
    /// The whole list with one to-do moved in front of another, or last. It takes the day it's dropped on, or the day of the one it's dropped on.
    static func moving(_ id: String, before other: String?, day: String? = nil, in list: [Todo]) -> [Todo] {
        guard id != other, var t = list.first(where: { $0.id == id }) else { return list }
        var out = list.filter { $0.id != id }
        if let other, let i = out.firstIndex(where: { $0.id == other }) { t.date = out[i].date; out.insert(t, at: i) } else { out.append(t) }
        if let day, let i = out.firstIndex(where: { $0.id == id }) { out[i].date = day }
        return out
    }
    /// Assignments and to-dos drag side by side in Week, so a to-do's drag id is marked.
    var dragId: String { "todo:\(id)" }
    private static func sorted(_ list: [Todo], _ before: (Todo, Todo) -> Bool) -> [Todo] {
        list.enumerated().sorted { a, b in
            before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset)
        }.map(\.element)
    }
}
