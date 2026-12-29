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
    /// The formatting tools of the note on screen, for the Format menu.
    @ObservationIgnored weak var tools: NoteTools?
    /// Opens the pop-up on its edit form, and then on its delete question.
    var editing: String?
    var deleting = false
    var sidebar = NavigationSplitViewVisibility.automatic
    /// What the page on screen is about, for the window's name.
    var heading: String?
    /// A window for one assignment or note. Going anywhere else happens in a full window.
    @ObservationIgnored var small = false
    /// Where the next lecture should start, in seconds.
    var seek: Double?
    /// The Sunday of the week on screen.
    var week = Day.weekStart(Day.today)
    /// The day on screen in Day.
    var day = Day.today
    /// The assignment chosen with the keyboard or a click, and the one whose pop-up is open.
    var picked: String?
    var open: String?

    /// Pages with their own bar at the bottom.
    var barBelow: Bool { switch page { case .lecture, .notes, .note: true; default: false } }

    init(_ page: Page = .today) { self.page = page }

    func go(_ to: Page) {
        guard to != page else { return }
        if small { DesignSwitch.roomy().nav.go(to); return }
        heading = nil; past.append(page); future = []; page = to; open = nil
    }
    /// Shows an assignment on the week it's planned for, with its pop-up open.
    func show(_ a: Assignment) {
        if small { DesignSwitch.roomy().nav.show(a); return }
        week = Day.weekStart(a.plannedDate); go(.week); picked = a.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.open = a.id }
    }
    func back() { if let p = past.popLast() { future.append(page); heading = nil; page = p } }
    func forward() { if let p = future.popLast() { past.append(page); heading = nil; page = p } }
}
