import AppKit

extension Materials {
    /// Asks for files, then adds them.
    static func choose(_ classId: String, date: String? = nil, kind: String? = nil) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = kind == nil; p.canChooseDirectories = false; p.prompt = "Add"
        if p.runModal() == .OK { let urls = p.urls; Task { await add(classId, urls, date: date, kind: kind) } }
    }
}
