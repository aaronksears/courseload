import SwiftUI

enum Page: Hashable {
    case today, week, day, recordings, notes, klass(String)

    static let main: [Page] = [.today, .week, .day, .recordings, .notes]
    var title: String { switch self { case .today: "Today"; case .week: "Week"; case .day: "Day"; case .recordings: "Recordings"; case .notes: "Notes"; case .klass: "Class" } }
    var symbol: String { switch self { case .today: "sun.max"; case .week: "calendar"; case .day: "calendar.day.timeline.left"; case .recordings: "waveform"; case .notes: "note.text"; case .klass: "book.closed" } }
    /// The same page on the website, for the ones design B doesn't have yet.
    var webPath: String { switch self { case .today: "/"; case .week: "/week"; case .day: "/day"; case .recordings: "/recordings"; case .notes: "/notes"; case .klass(let id): "/classes/\(id)" } }
}

/// Where one window is, and where it's been. Every window has its own.
@MainActor @Observable
final class Navigator {
    private(set) var page: Page
    private(set) var past: [Page] = []
    private(set) var future: [Page] = []
    var jumping = false

    init(_ page: Page = .today) { self.page = page }

    func go(_ to: Page) {
        guard to != page else { return }
        past.append(page); future = []; page = to
    }
    func back() { if let p = past.popLast() { future.append(page); page = p } }
    func forward() { if let p = future.popLast() { past.append(page); page = p } }
}
