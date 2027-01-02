import SwiftUI

/// The effect on one home page: its clock, and where its cards are. Only the home page makes one, so nothing falls anywhere else.
@MainActor @Observable
final class EffectStage {
    @ObservationIgnored let flurry = Flurry()
    /// Goes up with every picture. What's in the air is drawn every time; what lies on the cards only when it changes.
    private(set) var air = 0
    private(set) var rest = 0
    /// Goes up when a snowman may have blinked or looked around.
    private(set) var face = 0
    /// A snowball or loose snow is in the air.
    private(set) var tossed = false
    /// Something is on, or still fading out.
    private(set) var busy = false
    /// How much shows of what's in the air. It fades away before the clock stops, so nothing hangs still in mid-air.
    private(set) var show = 0.0
    @ObservationIgnored private var beat = 0
    @ObservationIgnored private var settled = 0
    /// Set by the view that has the clock.
    @ObservationIgnored var wake: (() -> Void)?
    /// The part of the window the page is in, below the bar at the top.
    @ObservationIgnored var page = CGRect.zero

    /// Somebody can see it move: the window is in front, and neither Reduce Motion nor Low Power Mode is on.
    @ObservationIgnored var awake = false { didSet { if awake != oldValue { if !awake { flurry.drop(); flurry.look(nil) }; wake?() } } }

    func use(_ e: Effect, _ b: Backdrop, dark: Bool) {
        flurry.sparkColors = FlurryBrush.sparks(b, dark: dark); flurry.set(e)
        if e != .none { busy = true }
        air += 1; rest += 1; wake?()
    }
    /// One picture. Returns how many a second it needs next: 0 once there's nothing to move.
    func tick(_ dt: Double) -> Int {
        guard busy else { return 0 }
        show = Flurry.hold(show + (awake ? dt : -dt) / 0.5, 0, 1)
        flurry.advance(dt)
        air += 1; beat += 1
        let quick = flurry.lively
        if tossed != flurry.tossed { tossed.toggle() }
        // Snow builds up too slowly to see, so the cards are redrawn only now and then while nobody touches it.
        let n = flurry.settled, moved = n != settled; settled = n
        if flurry.stirred || moved || n > 0 && (flurry.windy || beat % 3 == 0) || beat % 30 == 0 { rest += 1 }
        if flurry.windy || beat % 3 == 0 { face += 1 }
        if flurry.empty { busy = false; rest += 1; return 0 }
        return !awake && show == 0 ? 0 : quick ? 60 : 30
    }
    func brush(dark: Bool) -> FlurryBrush { FlurryBrush(f: flurry, dark: dark, christmas: Look.shared.backdrop.christmas) }
    func place(_ id: String, _ r: CGRect) { flurry.place(id, r); if busy, !awake { rest += 1 } }
}

extension EnvironmentValues {
    /// Set on the home page only.
    @Entry var stage: EffectStage?
}

/// What falls and flies, behind the cards. Goes right over the background.
struct EffectSky: View {
    var stage: EffectStage
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let r = g.frame(in: .global)
            ZStack {
                if stage.busy { Canvas { c, _ in _ = stage.air; c.opacity = stage.show; c.translateBy(x: -r.minX, y: -r.minY); stage.brush(dark: scheme == .dark).air(c) } }
            }
            .onChange(of: r, initial: true) { stage.flurry.set(area: $1) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
/// The snowball in your hand, in front of everything.
struct EffectHands: View {
    var stage: EffectStage
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let r = g.frame(in: .global)
            ZStack {
                if stage.busy, stage.tossed, Look.shared.effect == .snow { Canvas { c, _ in _ = stage.air; c.opacity = stage.show; c.translateBy(x: -r.minX, y: -r.minY); stage.brush(dark: scheme == .dark).hands(c) } }
            }
            .onChange(of: r, initial: true) { stage.page = $1 }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Follows the effect you pick in Settings, and the colors around it.
struct EffectChoice: ViewModifier {
    var stage: EffectStage
    @Environment(\.colorScheme) private var scheme
    private struct Now: Equatable { var effect: Effect, scene: Backdrop, dark: Bool }
    func body(content: Content) -> some View {
        content.onChange(of: Now(effect: Look.shared.effect, scene: Look.shared.backdrop, dark: scheme == .dark), initial: true) { stage.use($1.effect, $1.scene, dark: $1.dark) }
    }
}

/// A card on the home page that snow and leaves can land on. Elsewhere it does nothing.
struct Perch: ViewModifier {
    var id: String
    @Environment(\.stage) private var stage
    /// Higher cards come first.
    @State private var order = 0.0
    init(_ id: String) { self.id = id }
    func body(content: Content) -> some View {
        if let stage {
            // Pop-ups and sheets opened from inside the card aren't part of the page.
            content.environment(\.stage, nil)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { stage.place(id, $0); if order == 0 { order = 100_000 - $0.minY } }
                .onDisappear { stage.flurry.remove(id) }
                .overlay { if stage.busy { PerchArt(id: id, stage: stage) } }
                // Snow lies over the card above it, and bats hang over the one below.
                .zIndex(Look.shared.effect == .bats ? order : 0)
        } else { content }
    }
}
/// Moves with its card, so it stays put on it while the page scrolls.
private struct PerchArt: View {
    var id: String, stage: EffectStage
    @Environment(\.colorScheme) private var scheme
    private static let side: CGFloat = 40, above: CGFloat = 250, below: CGFloat = 30
    private var ledge: Flurry.Ledge? { stage.flurry.ledges.first { $0.id == id } }
    var body: some View {
        // Both are taller than a short card, so each is lined up with its own edge.
        Color.clear
            .overlay(alignment: .top) {
                Canvas { c, _ in
                    _ = stage.rest
                    guard let l = ledge else { return }
                    if stage.flurry.men.contains(where: { $0.on === l }) { _ = stage.face }
                    c.translateBy(x: Self.side - l.x, y: Self.above - l.y); stage.brush(dark: scheme == .dark).ledge(c, l)
                }
                .frame(height: Self.above + Self.below).padding(.horizontal, -Self.side).offset(y: -Self.above)
            }
            .overlay(alignment: .bottom) {
                if Look.shared.effect == .bats || !stage.flurry.bats.isEmpty {
                    Canvas { c, _ in
                        _ = stage.rest
                        guard let l = ledge else { return }
                        c.translateBy(x: -l.x, y: 4 - l.y - l.tall); stage.brush(dark: scheme == .dark).eaves(c, l)
                    }
                    .frame(height: 52).offset(y: 48)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A small picture of an effect, for Settings.
struct EffectPicture: View {
    var effect: Effect
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark, b = Look.shared.backdrop, half = b.sky?.half(dark)
        Canvas { c, size in
            let w = size.width, h = size.height, k = min(w / 78, h / 72)
            let top = half?.top ?? (dark ? 0x232640 : 0xB9CBE8), low = half?.bottom ?? (dark ? 0x14151F : 0xE9EEF7)
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: [Color(native: NativeColor(hex: top)), Color(native: NativeColor(hex: low))]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
            c.translateBy(x: w / 2, y: h / 2); c.scaleBy(x: k, y: k)
            if effect == .none { c.stroke(Path { $0.addEllipse(in: CGRect(x: -11, y: -11, width: 22, height: 22)); $0.move(to: CGPoint(x: -7.5, y: 7.5)); $0.addLine(to: CGPoint(x: 7.5, y: -7.5)) }, with: .color(Ink.ink.opacity(0.55)), lineWidth: 2); return }
            FlurryBrush(f: Self.sample(effect, b, dark), dark: dark, christmas: b.christmas).picture(c)
        }
        .accessibilityHidden(true)
    }
    private static func sample(_ e: Effect, _ b: Backdrop, _ dark: Bool) -> Flurry { let f = Flurry(); f.sparkColors = FlurryBrush.sparks(b, dark: dark); f.pose(e); return f }
}
extension FlurryBrush {
    func picture(_ c: GraphicsContext) { for l in f.ledges { ledge(c, l) }; air(c) }
}
