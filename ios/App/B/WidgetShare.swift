import SwiftUI
import WidgetKit

/// Keeps the widgets' background pictures and class icons up to date while the phone uses Liquid Glass (GlassShare).
struct WidgetShare: ViewModifier {
    @EnvironmentObject private var store: Store
    func body(content: Content) -> some View {
        let look = Look.shared
        content.task(id: Now(scene: look.backdrop, palette: look.palette, own: look.own, tunes: look.tunes + look.ownTunes, classes: store.classes.map { [$0.name, $0.color ?? "", $0.icon ?? "", $0.icon_color ?? "", $0.class_number ?? "", $0.nicknames ?? ""] })) {
            // Waits for the sliders to settle.
            try? await Task.sleep(for: .milliseconds(900)); guard !Task.isCancelled else { return }
            let pictures = Self.draw(look), icons = Self.icons(store.classes)
            if pictures || icons { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
    private struct Now: Equatable { var scene: Backdrop, palette: GlassPalette, own: Own?, tunes: [Tune], classes: [[String]] }

    @MainActor private static func icons(_ classes: [ClassInfo]) -> Bool {
        guard !classes.isEmpty else { return false }
        var out: [String: GlassShare.Tile] = [:]
        // A class kept from an earlier semester gives way to this semester's class of the same name.
        for k in classes.sorted(by: { ($0.archived ?? false) && !($1.archived ?? false) }) {
            let a = GlassTile.shades(k, dark: false), b = GlassTile.shades(k, dark: true)
            out[k.name] = .init(symbol: ClassIcon.of(k).symbol, light: [a.back, a.mark], dark: [b.back, b.mark])
        }
        guard out != GlassShare.tiles else { return false }
        GlassShare.tiles = out; return true
    }

    @MainActor private static func draw(_ look: Look) -> Bool {
        struct Key: Encodable { var version = 1, scene: String, palette: GlassPalette, own: Own?, tunes: [Tune] }
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        let key = (try? e.encode(Key(scene: look.backdrop.rawValue, palette: look.palette, own: look.backdrop == .own ? look.own : nil, tunes: look.backdrop == .own ? look.ownTunes : look.tunes))).map { String(decoding: $0, as: UTF8.self) } ?? ""
        guard key != GlassShare.drawn else { return false }
        for wide in [false, true] { for dark in [false, true] {
            let size = wide ? CGSize(width: 364, height: 172) : CGSize(width: 340, height: 340)
            let one = Film.Look(scene: look.backdrop, inks: .make(dark: dark, time: .afternoon, palette: look.palette), tune: look.tune(dark: dark))
            var image: CGImage?
            if one.scene == .own { image = OwnMedia.shared.picture(one, size) } else if one.scene.drawn != nil { image = Film.shared?.picture(one, size) } else {
                let r = ImageRenderer(content: LookPicture(look: one).frame(width: size.width, height: size.height)); r.scale = 2; r.isOpaque = true; image = r.cgImage
            }
            guard let image, let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.9), (try? data.write(to: GlassShare.file(wide: wide, dark: dark), options: .atomic)) != nil else { return false }
        } }
        GlassShare.drawn = key; return true
    }
}
