import SwiftUI

extension FileShelf {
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
        if shelf.classId != nil, shelf.now != nil || !(shelf.lecture + shelf.others + shelf.work).isEmpty {
            GlassMenu(label: shelf.now?.title ?? "Choose a file", size: 13, weight: .medium, items: shelf.menu, listWidth: 310) { shelf.choose($0) }.help("Choose which file to show").accessibilityLabel("File")
        }
    }
}

/// One side of a lecture, showing a file.
struct FileSide: View {
    @ObservedObject var shelf: FileShelf
    var body: some View {
        if let f = shelf.now { FileView(file: f).id(f) } else if shelf.classId == nil {
            Text("To add files, choose a class in Edit Details.").foregroundStyle(Ink.quiet).padding(.horizontal, 24)
        } else if !shelf.ready { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if let p = shelf.problem { Text(p).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
                    DropSlot(title: "Add files to this lecture", hint: "Or drop them here") { shelf.choose("+") }
                    part("This lecture", shelf.lecture)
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
