import SwiftUI

/// Which palette this device uses, the ones you've made (shared with your other Apple devices), and light or dark.
@MainActor
final class LookStore: ObservableObject {
    static let shared = LookStore()
    enum Mode: String, CaseIterable {
        #if os(macOS)
        static let device = "Mac"
        #else
        static let device = "Device"
        #endif
        case auto, light, dark; var name: String { switch self { case .auto: "Match \(Self.device)"; case .light: "Light"; case .dark: "Dark" } }
    }
    @Published private(set) var mine: [GlassPalette]
    @Published private(set) var mode: Mode
    /// Whether the seasonal backgrounds are listed. The one in use always is.
    @Published private(set) var holidays = true
    func set(holidays on: Bool) { holidays = on; d.set(on, forKey: "b.holidays") }
    var scenes: [Backdrop] { Backdrop.allCases.filter { ($0.drawn == nil || Film.shared != nil) && (holidays || $0.sky == nil || $0 == Look.shared.backdrop) } }
    private let d = UserDefaults.standard

    private init() {
        mine = (d.data(forKey: "b.palettes")).flatMap { try? JSONDecoder().decode([GlassPalette].self, from: $0) } ?? []
        mode = Mode(rawValue: d.string(forKey: "b.mode") ?? "") ?? .auto
        holidays = d.object(forKey: "b.holidays") as? Bool ?? true
        let b = Backdrop(rawValue: d.string(forKey: "b.backdrop") ?? "") ?? .ink
        Look.shared.own = OwnMedia.saved()
        Look.shared.backdrop = b.drawn != nil && Film.shared == nil || b == .own && Look.shared.own == nil ? .ink : b
        Look.shared.tunes = Self.tuneKeys.map { d.data(forKey: $0).flatMap { try? JSONDecoder().decode(Tune.self, from: $0) } ?? Tune() }
        Look.shared.ownTunes = Self.ownKeys.map { d.data(forKey: $0).flatMap { try? JSONDecoder().decode(Tune.self, from: $0) } ?? .own }
        Look.shared.effect = Effect(rawValue: d.string(forKey: "b.effect") ?? "") ?? .none
        Look.shared.use(chosen)
    }
    func pick(_ e: Effect) { d.set(e.rawValue, forKey: "b.effect"); Look.shared.effect = e }
    /// Film backgrounds are strong and the others are pale, so each kind remembers the palette you like with it.
    func pick(_ b: Backdrop) {
        d.set(b.rawValue, forKey: "b.backdrop"); Look.shared.backdrop = b
        // Without an animation, so the background and its colors change in one step.
        if chosen != Look.shared.palette { Look.shared.use(chosen) }
    }
    private static let tuneKeys = ["b.tune.light", "b.tune.dark"], ownKeys = ["b.tune.own.light", "b.tune.own.dark"]
    func tune(dark: Bool, _ t: Tune) { let i = dark ? 1 : 0, own = Look.shared.backdrop == .own; if own { Look.shared.ownTunes[i] = t } else { Look.shared.tunes[i] = t }; d.set(try? JSONEncoder().encode(t), forKey: (own ? Self.ownKeys : Self.tuneKeys)[i]) }
    /// A seasonal background's own palette comes first while it's on.
    var all: [GlassPalette] { (GlassPalette.matching(Look.shared.backdrop).map { [$0] } ?? []) + GlassPalette.builtIn + mine }
    private func key(_ b: Backdrop) -> String { b.sky != nil ? "b.palette." + b.rawValue : b.film ? "b.palette.film" : "b.palette" }
    private func saved(_ b: Backdrop) -> GlassPalette {
        let own = GlassPalette.matching(b), id = d.string(forKey: key(b)) ?? own?.id ?? (b.film ? "sunset" : "ink")
        return own?.id == id ? own! : (GlassPalette.builtIn + mine).first { $0.id == id } ?? own ?? .ink
    }
    /// The palette a background would have if you picked it now.
    func palette(for b: Backdrop) -> GlassPalette {
        key(b) == key(Look.shared.backdrop) ? Look.shared.palette : saved(b)
    }
    private var chosen: GlassPalette { saved(Look.shared.backdrop) }

    func pick(_ p: GlassPalette) { d.set(p.id, forKey: key(Look.shared.backdrop)); withAnimation(.smooth(duration: 0.4)) { Look.shared.use(p) } }
    // nil follows the device. Only design B takes this; design A has its own setting.
    #if os(macOS)
    func set(_ m: Mode) { mode = m; d.set(m.rawValue, forKey: "b.mode"); DesignSwitch.dress(); DockIcon.match() }
    var appearance: NSAppearance? { mode == .auto ? nil : NSAppearance(named: mode == .dark ? .darkAqua : .aqua) }
    #else
    func set(_ m: Mode) { mode = m; d.set(m.rawValue, forKey: "b.mode") }
    var scheme: ColorScheme? { mode == .auto ? nil : mode == .dark ? .dark : .light }
    #endif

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
