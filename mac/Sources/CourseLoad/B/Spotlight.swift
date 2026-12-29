import Combine
import CoreSpotlight
import SwiftUI

/// Finds your classes, assignments and lectures in the Mac's own search. Only titles, class names and dates go in,
/// never transcripts, notes or descriptions, and it's emptied when you sign out or go back to design A.
@MainActor
final class Spotlight {
    static let shared = Spotlight()
    struct Entry: Hashable { var id: String, title: String, detail: String }
    private let index = CSSearchableIndex(name: "CourseLoad")
    private var watching: Set<AnyCancellable> = []
    private var recordings: [ClassRecording] = []
    private var last: Set<Entry>?
    private var fetched = Date.distantPast
    private var token: String?
    static var on: Bool { UserDefaults.standard.object(forKey: "b.spotlight") == nil || UserDefaults.standard.bool(forKey: "b.spotlight") }

    func start() {
        guard CSSearchableIndex.isIndexingAvailable(), watching.isEmpty else { return }
        Store.shared.objectWillChange.map { _ in () }.merge(with: Session.shared.$signedIn.map { _ in () })
            .debounce(for: .seconds(4), scheduler: DispatchQueue.main).sink { [weak self] in Task { await self?.update() } }.store(in: &watching)
    }

    func update() async {
        guard Spotlight.on, DesignSwitch.current == .b, Session.shared.signedIn else { clear(); return }
        guard Store.shared.loadedAt != nil else { return }
        if token != SharedStore.token { token = SharedStore.token; recordings = []; fetched = .distantPast }
        if Date().timeIntervalSince(fetched) > 600, let r = try? await APIClient.shared?.get("/recordings", as: [ClassRecording].self) { recordings = r; fetched = Date() }
        // Signed out while that was loading.
        guard Session.shared.signedIn, DesignSwitch.current == .b else { clear(); return }
        let new = Set(Spotlight.entries(Store.shared.classes, Store.shared.assignments, recordings))
        guard new != last else { return }
        let gone = Set((last ?? []).map(\.id)).subtracting(new.map(\.id)), changed = new.subtracting(last ?? [])
        do {
            if last == nil { try await index.deleteAllSearchableItems() } else if !gone.isEmpty { try await index.deleteSearchableItems(withIdentifiers: Array(gone)) }
            try await index.indexSearchableItems(changed.map(Spotlight.item))
            last = new
            if !Session.shared.signedIn || DesignSwitch.current != .b { clear() } // changed while that was running
        } catch { last = nil }
    }
    func clear() {
        guard last?.isEmpty != true else { return }
        last = []; recordings = []; fetched = .distantPast
        index.deleteAllSearchableItems { e in if e != nil { Task { @MainActor in self.last = nil } } }
    }

    /// Everything in classes that aren't archived.
    static func entries(_ classes: [ClassInfo], _ work: [Assignment], _ recs: [ClassRecording]) -> [Entry] {
        let live = Dictionary(classes.filter { $0.archived != true }.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return live.map { Entry(id: "/classes/" + $0.key, title: $0.value, detail: "Class") }
            + work.compactMap { a in live[a.class_id].map { Entry(id: "/assignments/" + a.id, title: a.title, detail: "\($0), due \(Day.format(a.due_date, "MMMd"))") } }
            + recs.compactMap { r in r.class_id.flatMap { live[$0] }.map { Entry(id: "/recordings/" + r.id, title: r.title.isEmpty ? "Lecture" : r.title, detail: "\($0), \(Day.format(r.date, "MMMd"))") } }
    }
    private static func item(_ e: Entry) -> CSSearchableItem {
        let a = CSSearchableItemAttributeSet(contentType: .content); a.title = e.title; a.displayName = e.title; a.contentDescription = e.detail; a.keywords = ["CourseLoad"]
        let i = CSSearchableItem(uniqueIdentifier: e.id, domainIdentifier: "courseload", attributeSet: a); i.expirationDate = .distantFuture; return i
    }
}
