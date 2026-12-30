import SwiftUI

/// The files a lecture's side view can show: that lecture's own first, then everything else in its class.
@MainActor
final class FileShelf: ObservableObject {
    struct WorkFile: Decodable { var file: AssignmentFile; var assignment: String }
    /// The last one shown beside each lecture, while the app is open.
    private static var kept: [String: FileSpot] = [:]
    static func clear() { kept = [:] }

    @Published private(set) var lecture: [FileSpot] = []
    @Published private(set) var others: [FileSpot] = []
    @Published private(set) var work: [FileSpot] = []
    @Published private(set) var ready = false
    @Published private(set) var problem: String?
    @Published private(set) var now: FileSpot?
    private(set) var classId: String?
    private var date = ""
    private var key: String { (classId ?? "") + date }

    func load(_ c: String?, _ d: String) async {
        if c != classId || d != date { classId = c; date = d; lecture = []; others = []; work = []; now = Self.kept[key]; ready = false }
        guard let c, let api = APIClient.shared else { ready = true; return }
        do {
            var all: [Materials.File]
            do { all = try await api.get("/classes/\(c)/materials", as: [Materials.File].self) }
            catch APIError.http(let code, _) where code == 405 || code == 404 { all = try await api.get("/classes/\(c)/study", as: ClassStudyData.self).materials } // a server from before files on lectures
            // Older servers don't list these. The rest still works.
            let w = (try? await api.get("/classes/\(c)/files", as: [WorkFile].self)) ?? []
            guard c == classId, d == date, !Task.isCancelled else { return }
            // Slides first, since they're what you'd follow along with. The syllabus leads the rest.
            let first = { (l: [Materials.File], k: String) in (l.filter { $0.kind == k } + l.filter { $0.kind != k }).map { FileSpot($0, c) } }
            all = all.filter { $0.has_file || $0.usable }
            lecture = first(all.filter { $0.lecture_date == d }.reversed(), "slides"); others = first(all.filter { $0.lecture_date != d }, "syllabus"); work = w.map { FileSpot($0.file, c, work: $0.assignment) }
            problem = nil
            if let n = now { now = (lecture + others + work).first { $0 == n } }
            if now == nil { now = lecture.first }
        } catch { if !Task.isCancelled, c == classId { problem = error.localizedDescription } }
        ready = true
    }
    func show(_ f: FileSpot) { now = f; Self.kept[key] = f }

    var menu: [GlassMenu.Item] {
        func part(_ name: String, _ l: [FileSpot]) -> [GlassMenu.Item] { l.enumerated().map { i, f in .init(id: Self.tag(f), title: f.title, symbol: f.symbol, on: f == now, head: i == 0 ? name : nil) } }
        return part("This lecture", lecture) + part("Rest of the class", others) + part("From assignments", work) + [.init(id: "+", title: "Add files to this lecture…", symbol: "plus", on: false, head: "")]
    }
    func choose(_ t: String) {
        if t == "+" { if let classId { Materials.choose(classId, date: date) } } else if let f = (lecture + others + work).first(where: { Self.tag($0) == t }) { show(f) }
    }
    private static func tag(_ f: FileSpot) -> String { (f.home == .materials ? "m" : "a") + f.id }
}

/// The dropdown naming the file on this side.
struct FilePick: View {
    @ObservedObject var shelf: FileShelf
    var body: some View {
        if shelf.classId != nil, shelf.now != nil || !(shelf.others + shelf.work).isEmpty {
            GlassMenu(label: shelf.now?.title ?? "Choose a file", size: 13, weight: .medium, items: shelf.menu, listWidth: 310) { shelf.choose($0) }.help("Choose which file to show").accessibilityLabel("File")
        }
    }
}

/// One side of a lecture, showing a file.
struct FileSide: View {
    @ObservedObject var shelf: FileShelf
    var body: some View {
        if let f = shelf.now { FileView(file: f).id(f) } else if shelf.classId == nil {
            Text("Give this recording a class in Edit Details to see its files here.").foregroundStyle(Ink.quiet).padding(.horizontal, 24)
        } else if !shelf.ready { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if let p = shelf.problem { Text(p).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
                    DropSlot(title: "Add files to this lecture", hint: "Slides or a handout to read beside your notes") { shelf.choose("+") }
                    part("Rest of the class", shelf.others)
                    part("From assignments", shelf.work)
                }.padding(.horizontal, 18).padding(.bottom, 22)
            }.scrollIndicators(.never).modifier(EdgeFade())
        }
    }
    @ViewBuilder private func part(_ name: String, _ l: [FileSpot]) -> some View {
        if !l.isEmpty {
            Text(name).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 4).padding(.top, 14)
            ForEach(l) { f in FileRow(symbol: f.symbol, title: f.title, detail: f.detail, open: { shelf.show(f) }) { Button("Show Here") { shelf.show(f) }; Button("Open in New Tab") { DesignSwitch.newWindow(.file(f), tab: true) }; Button("Open in Another App") { FileCache.openElsewhere(f) } } }
        }
    }
}
