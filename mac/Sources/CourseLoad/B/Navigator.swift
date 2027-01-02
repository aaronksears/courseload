import SwiftUI

enum Page: Hashable {
    case today, week, day, assignments, recordings, notes, klass(String), work(String), lecture(String), note(String)
    /// A test's study guide, and a lecture nobody recorded.
    case guide(String), missed(String, String)
    /// A file from a class or an assignment.
    case file(FileSpot)

    static let main: [Page] = [.today, .week, .day, .assignments, .recordings, .notes]
    var title: String { switch self { case .today: "Today"; case .week: "Week"; case .day: "Day"; case .assignments: "Assignments"; case .recordings: "Recordings"; case .notes: "Notes"; case .klass: "Class"; case .work: "Assignment"; case .lecture, .missed: "Lecture"; case .note: "Note"; case .guide: "Study guide"; case .file: "File" } }
    var symbol: String { switch self { case .today: "sun.max"; case .week: "calendar"; case .day: "calendar.day.timeline.left"; case .assignments: "checklist"; case .recordings: "waveform"; case .notes: "note.text"; case .klass: "book.closed"; case .work: "doc.text"; case .lecture, .missed: "waveform"; case .note: "note.text"; case .guide: "graduationcap"; case .file: "doc" } }
    /// The same page on the website, for the ones design B doesn't have yet.
    var webPath: String { switch self { case .today: "/"; case .week: "/week"; case .day: "/day"; case .assignments: "/"; case .recordings: "/recordings"; case .notes: "/notes"; case .klass(let id): "/classes/\(id)"; case .work(let id): "/assignments/\(id)"; case .lecture(let id): "/recordings/\(id)"; case .note(let id): "/notes/\(id)"; case .guide(let id): "/exams/\(id)/guide"; case .missed(let c, let d): "/lectures/\(c)/\(d)"; case .file(let f): f.classId.map { "/classes/\($0)" } ?? "/" } }
}

/// Where one window is, and where it's been. Every window has its own.
@MainActor @Observable
final class Navigator {
    private(set) var page: Page
    private(set) var past: [Page] = []
    private(set) var future: [Page] = []
    var jumping = false
    /// An assignment open beside the page, and whether this tab is the one you see.
    var side: String?
    var shown = true
    /// Which way the week or day last moved, so the next one comes in from that side.
    var turn = 0
    /// Adding an audio file, and the recording it or a new part belongs to.
    var uploading = false
    var uploadOnto: FullRecording?
    /// A file dropped on the page, ready to upload.
    var uploadFile: URL?
    /// The lecture an uploaded recording is for, when you start from that lecture's page.
    var uploadFor: (klass: String, date: String)?
    /// Adding a class (empty) or changing one.
    var classForm: String?
    /// The guide that sets up a semester.
    var setup = false
    /// The part of each class page you were last on, and the topic to show there.
    var parts: [String: ClassPart] = [:]
    var topic: String?
    var recordOnto: FullRecording?
    /// The effect on this tab's home page. Kept here so a snowman is still there when you come back.
    @ObservationIgnored let stage = EffectStage()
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
    /// A file the lecture on screen, or the next one, should show on one side.
    var fileBeside: FileSpot?
    /// The Sunday of the week on screen.
    var week = Day.weekStart(Day.today)
    /// The day on screen in Day.
    var day = Day.today
    /// The assignment chosen with the keyboard or a click, and the one whose pop-up is open.
    var picked: String?
    var open: String?

    /// Pages with their own bar at the bottom.
    var barBelow: Bool { switch page { case .lecture, .notes, .note, .missed: true; default: false } }

    init(_ page: Page = .today) { self.page = page }

    func go(_ to: Page) {
        guard to != page else { return }
        if small { DesignSwitch.roomy().nav.go(to); return }
        heading = nil; past.append(page); future = []; turn = 0; page = to; open = nil; tidy()
    }
    /// A class page, on one of its parts.
    func go(class id: String, _ part: ClassPart, topic: String? = nil) {
        if small { DesignSwitch.roomy().nav.go(class: id, part, topic: topic); return }
        parts[id] = part; self.topic = topic; go(.klass(id))
    }
    /// A class's lecture on some day: its recording, or the page for one that has none.
    func lecture(_ klass: String, _ date: String) {
        Task {
            let r = (try? await APIClient.shared?.get("/recordings", query: ["class_id": klass, "date_from": date, "date_to": date], as: [ClassRecording].self)) ?? []
            if let one = r.first(where: { $0.date == date }) { go(.lecture(one.id)) } else { go(.missed(klass, date)) }
        }
    }
    /// Shows an assignment on the week it's planned for, with its pop-up open.
    func show(_ a: Assignment) {
        if small { DesignSwitch.roomy().nav.show(a); return }
        week = Day.weekStart(a.plannedDate); go(.week); picked = a.id
        if side != nil { side = a.id; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { self.open = a.id }
    }
    /// Opens an assignment: beside the page if one is there already, otherwise in its pop-up.
    func look(_ id: String, key: String? = nil) {
        picked = key ?? id
        if side != nil { side = id } else { open = key ?? id }
    }
    func beside(_ id: String) { open = nil; side = id }
    /// The side view stays while you're planning and closes on other pages.
    private func tidy() { if ![.today, .week, .day, .assignments].contains(page), !isClass { side = nil } }
    private var isClass: Bool { if case .klass = page { true } else { false } }
    func back() { if let p = past.popLast() { future.append(page); heading = nil; turn = 0; page = p; tidy() } }
    func forward() { if let p = future.popLast() { past.append(page); heading = nil; turn = 0; page = p; tidy() } }
}

/// The tabs of one window. Every tab keeps its page exactly as you left it, a playing lecture included.
@MainActor @Observable
final class Tabs {
    private(set) var list: [Navigator]
    private(set) var now: Navigator
    init(_ first: Navigator) { list = [first]; now = first }

    func select(_ n: Navigator) {
        guard n !== now else { return }
        n.sidebar = now.sidebar; now.open = nil; now.shown = false; n.shown = true; now = n
    }
    func add(_ n: Navigator) { list.insert(n, at: (index(now) ?? list.count - 1) + 1); select(n) }
    func close(_ n: Navigator) {
        guard list.count > 1, let i = index(n) else { return }
        if n === now { select(list[i == list.count - 1 ? i - 1 : i + 1]) }
        list.remove(at: i)
    }
    func closeOthers(_ n: Navigator) { select(n); list = [n] }
    func step(_ by: Int) { if let i = index(now) { select(list[(i + by + list.count) % list.count]) } }
    func move(_ id: ObjectIdentifier, to n: Navigator) {
        guard let from = list.firstIndex(where: { ObjectIdentifier($0) == id }), let to = index(n), from != to else { return }
        list.insert(list.remove(at: from), at: to)
    }
    private func index(_ n: Navigator) -> Int? { list.firstIndex { $0 === n } }
}
extension Navigator: Identifiable {
    /// What this tab or window is called.
    var name: String { if let heading { heading } else if case .klass(let id) = page { Store.shared.klass(id)?.name ?? "Class" } else { page.title } }
}
