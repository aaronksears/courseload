import AppKit

extension FileCache {
    /// Another app gets a copy of its own, so changes made there can't look like they were saved here.
    static func openElsewhere(_ f: FileSpot) {
        Task {
            do {
                let from = try await url(f), folder = root.appendingPathComponent("opened/" + UUID().uuidString, isDirectory: true), to = folder.appendingPathComponent(f.name)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: from, to: to)
                if !NSWorkspace.shared.open(to) { Store.shared.say("No app on this Mac opens \(f.name).", error: true) }
            } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
    static func save(_ f: FileSpot) {
        let s = NSSavePanel(); s.nameFieldStringValue = f.name
        guard s.runModal() == .OK, let to = s.url else { return }
        Task { do { try Data(contentsOf: try await url(f)).write(to: to, options: .atomic); Store.shared.say("Saved \(to.lastPathComponent).") } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}
