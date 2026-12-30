import SwiftUI
import WidgetKit

// The widgets' Liquid Glass look, for a phone that uses that style. Everything here asks `isGlass` first, so Classic's widgets
// stay as they are.

extension Color {
    /// One color for light mode and one for dark.
    fileprivate init(light: UInt32, dark: UInt32) { self.init(uiColor: UIColor { RGB($0.userInterfaceStyle == .dark ? dark : light).ui }) }
}

/// The background chosen in the app, as a still picture. A clear or tinted Home Screen leaves it out and puts Apple's glass there.
struct WidgetBack<Classic: View>: View {
    @ViewBuilder var classic: Classic
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if PaletteStore.isGlass {
            Theme.paper.overlay {
                if let i = UIImage(contentsOfFile: GlassShare.file(wide: [.systemMedium, .systemExtraLarge].contains(family), dark: scheme == .dark).path) { Image(uiImage: i).resizable().scaledToFill() }
            }
            // The heading sits right on the picture, so its top stays calm.
            .overlay { LinearGradient(colors: [Theme.paper.opacity(0.66), Theme.paper.opacity(0.42), Theme.paper.opacity(0.12)], startPoint: .top, endPoint: .bottom) }
            .clipped()
        } else { classic }
    }
}

/// The clear sheet a group of rows sits on. It reaches past the widget's own margins, to follow its corners.
struct WidgetSheet: ViewModifier {
    var out: CGFloat = 7, down: CGFloat = 7
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        if PaletteStore.isGlass {
            let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
            content.padding(.horizontal, 9).padding(.vertical, 7)
                .background {
                    if mode == .fullColor {
                        shape.fill(Color(light: 0xFFFFFF, dark: 0x1D1F2C).opacity(0.72))
                        shape.strokeBorder(LinearGradient(colors: scheme == .dark ? [.white.opacity(0.24), .white.opacity(0.04), .white.opacity(0.12)] : [.white.opacity(0.75), .white.opacity(0.12), .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8).blendMode(.plusLighter)
                    } else { shape.fill(.primary.opacity(0.1)) }
                }
                .padding(.horizontal, -out).padding(.bottom, -down)
        } else { content }
    }
}

/// A class's icon on its soft color, or a colored dot when the app hasn't saved one.
struct WidgetTile: View {
    var name: String, hex: String, symbol: String? = nil
    var size: CGFloat = 24
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let t = GlassShare.tiles[name], c = scheme == .dark ? t?.dark : t?.light
        let shape = RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
        Group {
            if let c, c.count == 2, let t { icon(t.symbol, RGB(c[0]).ui, RGB(c[1]).ui, shape) }
            else if let symbol { icon(symbol, RGB(hex).mix(RGB(scheme == .dark ? 0x262938 : 0xFFFFFF), 0.72).ui, RGB(hex).mix(RGB(scheme == .dark ? 0xFFFFFF : 0x000000), 0.45).ui, shape) }
            else { Circle().fill(Color(hex: hex)).padding(size * 0.3) }
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }
    @ViewBuilder private func icon(_ s: String, _ back: UIColor, _ mark: UIColor, _ shape: RoundedRectangle) -> some View {
        // One color can't show an icon on a tile, so a tinted Home Screen gets the icon alone.
        let full = mode == .fullColor
        shape.fill(Color(uiColor: back).opacity(full ? 1 : 0.18)).overlay { Image(systemName: s).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(full ? AnyShapeStyle(Color(uiColor: mark)) : AnyShapeStyle(.primary)).widgetAccentable() }
    }
}

/// The red microphone. On a clear or tinted Home Screen, where everything is one color, its circle turns to faint glass.
struct WidgetMic: View {
    @Environment(\.widgetRenderingMode) private var mode
    var body: some View {
        let full = mode == .fullColor
        Image(systemName: "mic.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(full ? .white : .primary).widgetAccentable()
            .frame(width: 34, height: 34).background(full ? AnyShapeStyle(Theme.record) : AnyShapeStyle(.primary.opacity(0.18)), in: .circle)
    }
}

extension Font {
    /// A widget's heading: serif in Classic, the system's own in Liquid Glass.
    static func widgetHead(_ s: Font.TextStyle) -> Font { PaletteStore.isGlass ? .system(s).weight(.bold) : .system(s, design: .serif).weight(.semibold) }
}
