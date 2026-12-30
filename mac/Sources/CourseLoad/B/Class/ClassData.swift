import SwiftUI
import UniformTypeIdentifiers

/// The parts of a class page.
enum ClassPart: String, CaseIterable {
    case overview = "Overview", assignments = "Assignments", lectures = "Lectures", topics = "Topics", study = "Study"
    var symbol: String { switch self { case .overview: "square.grid.2x2"; case .assignments: "checklist"; case .lectures: "waveform"; case .topics: "point.3.connected.trianglepath.dotted"; case .study: "graduationcap" } }
    /// The website's name for it, from links.
    init?(web: String) { if let p = ClassPart.allCases.first(where: { $0.rawValue.lowercased() == web }) { self = p } else { return nil } }
}

/// A class's recordings, topics and study materials. Kept while the app is open, so going back to a class is instant.
@MainActor
final class ClassData: ObservableObject {
    private static var kept: [String: ClassData] = [:]
    static func of(_ id: String) -> ClassData { if let d = kept[id] { return d }; let d = ClassData(id); kept[id] = d; return d }
    static func clear() { kept = [:] }

    let id: String
    @Published var recs: [ClassRecording]?
    @Published var topics: ClassTopicsData?
    @Published var study: ClassStudyData?
    @Published var failed = false
    private init(_ id: String) { self.id = id }

    func load() async {
        async let r: Void = loadRecordings()
        async let t: Void = loadTopics()
        async let s: Void = loadStudy()
        _ = await (r, t, s)
        failed = recs == nil && topics == nil && study == nil
    }
    func loadRecordings() async { if let r = await Store.shared.recordings(classId: id) { recs = r } }
    func loadTopics() async { if let t = try? await APIClient.shared?.get("/classes/\(id)/topics", as: ClassTopicsData.self) { topics = t } }
    func loadStudy() async { if let s = try? await APIClient.shared?.get("/classes/\(id)/study", as: ClassStudyData.self) { study = s } }

    /// Every meeting of the class, joined with its recordings and notes, oldest first.
    func schedule(_ k: ClassInfo) -> [Lectures.Row] {
        Lectures.schedule(k, Store.shared.terms.first { $0.name == k.term }, recs ?? [], today: Day.today, notes: NoteStore.shared.inClass(k.id))
    }
}

extension Materials {
    /// Asks for files, then adds them.
    static func choose(_ classId: String, date: String? = nil, kind: String? = nil) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = kind == nil; p.canChooseDirectories = false; p.prompt = "Add"
        if p.runModal() == .OK { let urls = p.urls; Task { await add(classId, urls, date: date, kind: kind) } }
    }
}
