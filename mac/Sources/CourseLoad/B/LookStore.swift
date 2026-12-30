import AppKit
import SwiftUI

/// Which palette this Mac uses, the ones you've made (shared with your other Apple devices), and light or dark.
@MainActor
final class LookStore: ObservableObject {
    static let shared = LookStore()
    enum Mode: String, CaseIterable { case auto, light, dark; var name: String { switch self { case .auto: "Match Mac"; case .light: "Light"; case .dark: "Dark" } } }
    @Published private(set) var mine: [GlassPalette]
    @Published private(set) var mode: Mode
    private let d = UserDefaults.standard

    private init() {
        mine = (d.data(forKey: "b.palettes")).flatMap { try? JSONDecoder().decode([GlassPalette].self, from: $0) } ?? []
        mode = Mode(rawValue: d.string(forKey: "b.mode") ?? "") ?? .auto
        Look.shared.use(chosen); Look.shared.backdrop = Backdrop(rawValue: d.string(forKey: "b.backdrop") ?? "") ?? .ink
    }
    func pick(_ b: Backdrop) { d.set(b.rawValue, forKey: "b.backdrop"); Look.shared.backdrop = b }
    var all: [GlassPalette] { GlassPalette.builtIn + mine }
    private var chosen: GlassPalette { let id = d.string(forKey: "b.palette"); return all.first { $0.id == id } ?? .ink }

    func pick(_ p: GlassPalette) { d.set(p.id, forKey: "b.palette"); withAnimation(.smooth(duration: 0.4)) { Look.shared.use(p) } }
    func set(_ m: Mode) { mode = m; d.set(m.rawValue, forKey: "b.mode"); DesignSwitch.dress() }
    /// nil follows the Mac. Only design B's own windows take this; design A has its own setting.
    var appearance: NSAppearance? { mode == .auto ? nil : NSAppearance(named: mode == .dark ? .darkAqua : .aqua) }

    private struct Reply: Decodable { var palettes: [GlassPalette] }
    func load() async {
        guard let r = try? await APIClient.shared?.get("/preferences/glass-palettes", as: Reply.self) else { return }
        keep(r.palettes)
    }
    /// The list on screen changes only once the server has it. Reads the newest list first, so a palette made on another device isn't lost.
    func save(_ change: (inout [GlassPalette]) -> Void) async -> Bool {
        guard let api = APIClient.shared else { return false }
        do {
            var list = try await api.get("/preferences/glass-palettes", as: Reply.self).palettes
            change(&list)
            let data = try JSONEncoder().encode(list)
            keep(try await api.ok("PUT", "/preferences/glass-palettes", json: ["palettes": JSONSerialization.jsonObject(with: data)]).decode(Reply.self).palettes)
            return true
        } catch { Store.shared.say("Couldn't save the palette. " + error.localizedDescription, error: true); return false }
    }
    private func keep(_ list: [GlassPalette]) { mine = list; d.set(try? JSONEncoder().encode(list), forKey: "b.palettes"); Look.shared.use(chosen) }
}
