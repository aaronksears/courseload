import SwiftUI

enum Page: Hashable {
    case today, week, day, recordings, notes, klass(String), work(String), lecture(String), note(String)

    static let main: [Page] = [.today, .week, .day, .recordings, .notes]
    var title: String { switch self { case .today: "Today"; case .week: "Week"; case .day: "Day"; case .recordings: "Recordings"; case .notes: "Notes"; case .klass: "Class"; case .work: "Assignment"; case .lecture: "Lecture"; case .note: "Note" } }
    var symbol: String { switch self { case .today: "sun.max"; case .week: "calendar"; case .day: "calendar.day.timeline.left"; case .recordings: "waveform"; case .notes: "note.text"; case .klass: "book.closed"; case .work: "checklist"; case .lecture: "waveform"; case .note: "note.text" } }
    /// The same page on the website, for the ones design B doesn't have yet.
    var webPath: String { switch self { case .today: "/"; case .week: "/week"; case .day: "/day"; case .recordings: "/recordings"; case .notes: "/notes"; case .klass(let id): "/classes/\(id)"; case .work(let id): "/assignments/\(id)"; case .lecture(let id): "/recordings/\(id)"; case .note(let id): "/notes/\(id)" } }
}

/// Where one window is, and where it's been. Every window has its own.
@MainActor @Observable
final class Navigator {
    private(set) var page: Page
    private(set) var past: [Page] = []
    private(set) var future: [Page] = []
    var jumping = false
    /// Undo and redo for changes made in this window, its pop-ups included.
    @ObservationIgnored let undo = UndoManager()
    var adding = false
    /// The new recording panel, and the class it should start with.
    var recording = false
    var recordClass: String?
    /// The note open on the Notes page, and whether it's new and waiting for a name.
    var note: String?
    var naming = false
    /// Where the next lecture should start, in seconds.
    var seek: Double?
    /// The Sunday of the week on screen.
    var week = Day.weekStart(Day.today)
    /// The day on screen in Day.
    var day = Day.today
    /// The assignment chosen with the keyboard or a click, and the one whose pop-up is open.
    var picked: String?
    var open: String?

    var onLecture: Bool { if case .lecture = page { true } else { false } }

    init(_ page: Page = .today) { self.page = page }

    func go(_ to: Page) {
        guard to != page else { return }
        past.append(page); future = []; page = to; open = nil
    }
    /// Shows an assignment on the week it's planned for, with its pop-up open.
    func show(_ a: Assignment) {
        week = Day.weekStart(a.plannedDate); go(.week); picked = a.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.open = a.id }
    }
    func back() { if let p = past.popLast() { future.append(page); page = p } }
    func forward() { if let p = future.popLast() { past.append(page); page = p } }
}
