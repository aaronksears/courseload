import SwiftUI

/// The hint inside an empty text field. Apple's own is too faint on glass.
struct Hint: ViewModifier {
    var text: String, empty: Bool
    func body(content: Content) -> some View {
        content.overlay(alignment: .leading) { if empty { Text(text).foregroundStyle(Ink.quiet).allowsHitTesting(false).accessibilityHidden(true) } }
    }
}

/// Softens the ends of a scrolling list, only where more is hidden past that end.
struct EdgeFade: ViewModifier {
    var axis: Axis = .vertical
    var depth: CGFloat = 36
    @State private var ends = CGSize.zero
    func body(content: Content) -> some View {
        let v = axis == .vertical
        content
            .onScrollGeometryChange(for: CGSize.self) { g in
                let at = v ? g.contentOffset.y + g.contentInsets.top : g.contentOffset.x + g.contentInsets.leading
                let hidden = v ? g.contentSize.height - g.containerSize.height : g.contentSize.width - g.containerSize.width
                return CGSize(width: min(depth, max(0, at)), height: min(depth, max(0, hidden - at)))
            } action: { _, new in ends = new }
            .mask { FadeMask(ends: ends, axis: axis) }
    }
}

struct FadeMask: View {
    var ends: CGSize, axis: Axis = .vertical
    var body: some View {
        let v = axis == .vertical, a = v ? UnitPoint.top : .leading, b = v ? UnitPoint.bottom : .trailing
        let first = LinearGradient(colors: [.clear, .black], startPoint: a, endPoint: b), last = LinearGradient(colors: [.black, .clear], startPoint: a, endPoint: b)
        if v { VStack(spacing: 0) { first.frame(height: ends.width); Color.black; last.frame(height: ends.height) } }
        else { HStack(spacing: 0) { first.frame(width: ends.width); Color.black; last.frame(width: ends.height) } }
    }
}

/// A dropdown made of glass: a glass button, and a glass list that works with the arrow keys.
struct GlassMenu: View {
    struct Item: Identifiable {
        var id: String; var title: String; var symbol: String; var on: Bool
        /// Starts a group with this name above it. Empty is just a gap.
        var head: String?
    }
    var label: String, size: CGFloat, weight: Font.Weight, items: [Item]
    var edge: Edge = .bottom
    /// Fills the width it's given, so the list lines up with it and nothing moves when the choice changes.
    var wide = false
    /// On glass already, as in the sidebar: a quiet fill, since glass on glass shifts and smears under the pointer.
    var flat = false
    /// To match the buttons beside it.
    var height: CGFloat?
    var listWidth: CGFloat = 210
    var pick: (String) -> Void
    @State private var open = false
    @State private var hover = false
    @State private var width: CGFloat = 0
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 7) {
                Text(label).font(.system(size: size, weight: weight)).foregroundStyle(Ink.ink).lineLimit(1)
                if wide { Spacer(minLength: 0) }
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.quiet)
            }
            .padding(.horizontal, 14).frame(height: height ?? (size > 14 ? 36 : 32)).contentShape(.capsule)
            .background { if flat { Capsule().fill(Ink.ink.opacity(open ? 0.16 : hover ? 0.12 : 0.07)) } }
        }
        .buttonStyle(.plain).modifier(GlassUnless(flat)).pointer { let on = $0 != nil; if hover != on { hover = on } }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .popover(isPresented: $open, arrowEdge: edge) {
            // The list closes first; changing the page under it at the same moment makes it stutter.
            GlassList(items: items, small: flat, width: wide ? max(flat ? 0 : 210, width) : listWidth) { t in open = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { pick(t) } }
        }
        .accessibilityValue(items.first(where: \.on)?.title ?? "")
    }
}

/// The open list. It keeps its own place, starting on the current choice.
private struct GlassList: View {
    var items: [GlassMenu.Item], small: Bool, width: CGFloat
    var choose: (String) -> Void
    @State private var at: String?
    @State private var tall: CGFloat = 0
    /// Pointing at a row never scrolls the list; only the arrow keys do.
    @State private var over = false
    @FocusState private var focused: Bool

    init(items: [GlassMenu.Item], small: Bool, width: CGFloat, choose: @escaping (String) -> Void) {
        self.items = items; self.small = small; self.width = width; self.choose = choose
        _at = State(initialValue: items.first(where: \.on)?.id)
    }

    var body: some View {
        // Only a list too long for the screen scrolls; the rest stay plain, so they open at their full size.
        Group { if tall > 460 { ScrollViewReader { r in ScrollView { rows }.scrollIndicators(.never).modifier(EdgeFade(depth: 16)).frame(height: 460).onAppear { if let at { r.scrollTo(at, anchor: .center) } }.onChange(of: at) { if !over, let at { r.scrollTo(at) } } } } else { rows } }
        .padding(8).frame(width: width)
        // A list with groups opens over files, and small gray headings need more behind them than bare glass there.
        .background { if items.contains(where: { $0.head != nil }) { Color(0xFFFFFF, 0x1F2130).opacity(0.6).padding(-40) } }
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
        .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.return) { if let at { choose(at) }; return .handled }
    }
    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(items) { i in
                if let h = i.head { if h.isEmpty { Divider().padding(.vertical, 5).padding(.horizontal, 11) } else { Text(h).font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.top, i.id == items.first?.id ? 4 : 10).padding(.bottom, 2).accessibilityAddTraits(.isHeader) } }
                Button { choose(i.id) } label: {
                    HStack(spacing: small ? 8 : 10) {
                        Image(systemName: i.symbol).frame(width: small ? 16 : 18).foregroundStyle(Ink.accent)
                        Text(i.title).foregroundStyle(Ink.ink).lineLimit(1)
                        Spacer(minLength: 2)
                        if i.on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) }
                    }
                    .font(.system(size: small ? 13 : 14, weight: .medium)).padding(.horizontal, small ? 9 : 11).frame(height: 34)
                    .background(at == i.id ? Ink.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 10)).contentShape(.rect)
                }
                .buttonStyle(.plain).focusable(false).onHover { if $0 { over = true; at = i.id } }.id(i.id)
                .accessibilityAddTraits(i.on ? .isSelected : [])
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
    }
    private func step(_ n: Int) -> KeyPress.Result { over = false; let i = items.firstIndex { $0.id == at } ?? 0; at = items[(i + n + items.count) % items.count].id; return .handled }
}

/// The accent outline that shows what the pointer or the arrow keys are on.
struct Outline: ViewModifier {
    var on = false, radius: CGFloat = 11
    @State private var hover = false
    func body(content: Content) -> some View {
        content.overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(on ? Ink.accent : hover ? Ink.accent.opacity(0.45) : .clear, lineWidth: on ? 2 : 1) }.onHover { hover = $0 }
    }
}

/// A glass dropdown inside a form.
struct FormMenu: View {
    var name: String, items: [(id: String, title: String, symbol: String)], choice: String, wide = false, pick: (String) -> Void
    var body: some View {
        GlassMenu(label: items.first { $0.id == choice }?.title ?? "Choose", size: 13, weight: .medium, items: items.map { .init(id: $0.id, title: $0.title, symbol: $0.symbol, on: $0.id == choice) }, wide: wide, pick: pick).fixedSize(horizontal: !wide, vertical: true).accessibilityLabel(name)
    }
    static func classes(_ list: [ClassInfo], none: String) -> [(id: String, title: String, symbol: String)] { [("", none, "minus")] + list.map { ($0.id, $0.name, "book.closed") } }
    static let kinds = AssignmentKind.allCases.map { (id: $0.rawValue, title: $0.label, symbol: $0.symbol) }
    static let recordings = FullRecording.kinds.map { (id: $0.0, title: $0.1, symbol: $0.0 == "lecture" ? "waveform" : $0.0 == "review" ? "arrow.counterclockwise" : "ellipsis.circle") }
}

/// A text field shaped like the dropdowns it stands beside, so a form's edges line up.
struct FormField: View {
    var hint: String
    @Binding var text: String
    var submit: () -> Void = {}
    /// Takes the cursor as soon as it appears.
    var starts = false
    /// More than one lets it grow as you type.
    var lines = 1...1
    @FocusState private var on: Bool
    var body: some View {
        let tall = lines.upperBound > 1, shape = RoundedRectangle(cornerRadius: 16)
        TextField(hint, text: $text, prompt: Text(""), axis: tall ? .vertical : .horizontal).lineLimit(lines).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.ink).focused($on).onSubmit(submit)
            // Return starts a new line where there's room for several.
            .onKeyPress(.return) { guard lines.lowerBound > 1, let v = NSApp.keyWindow?.firstResponder as? NSTextView else { return .ignored }; v.insertNewlineIgnoringFieldEditor(nil); return .handled }
            .overlay(alignment: .topLeading) { if text.isEmpty { Text(hint).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.quiet).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) } }
            .padding(.horizontal, 14).padding(.vertical, tall ? 8 : 0).frame(minHeight: 32).fixedSize(horizontal: false, vertical: true)
            .background(Color(0xFFFFFF, 0x0F111B).opacity(0.55), in: shape).overlay { shape.strokeBorder(on ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: on ? 2 : 1) }
            .contentShape(shape).onTapGesture { on = true }.onAppear { if starts { on = true } }
    }
}
/// One line of a form: what it is, then its control, filling the same width as the others.
struct FormLine<C: View>: View {
    var name: String
    /// Beside a control of several lines, the name goes by the first one.
    var tall = false
    @ViewBuilder var control: C
    var body: some View {
        HStack(alignment: tall ? .top : .center, spacing: 12) { Text(name).foregroundStyle(Ink.quiet).padding(.top, tall ? 8 : 0).frame(width: 62, alignment: .leading); control.frame(maxWidth: .infinity, alignment: .leading) }.frame(minHeight: 32).fixedSize(horizontal: false, vertical: true)
    }
}

/// Which groups you've collapsed, remembered between launches.
@MainActor
final class Folds: ObservableObject {
    static let shared = Folds()
    @Published private(set) var shut = Set(UserDefaults.standard.stringArray(forKey: "b.folded") ?? [])
    func toggle(_ k: String) { set([k], shut: !shut.contains(k)) }
    func set(_ keys: [String], shut on: Bool) { withAnimation(.snappy(duration: 0.25)) { if on { shut.formUnion(keys) } else { shut.subtract(keys) } }; UserDefaults.standard.set(shut.sorted(), forKey: "b.folded") }
}
/// A group's heading. Click it to collapse the group; Option-click does all of them.
struct FoldHead<L: View>: View {
    var key: String, all: [String], count: Int, shut: Bool
    @ViewBuilder var label: L
    @State private var hover = false
    var body: some View {
        Button { if NSEvent.modifierFlags.contains(.option) { Folds.shared.set(all, shut: !shut) } else { Folds.shared.toggle(key) } } label: {
            HStack(spacing: 8) {
                label
                if shut { Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet) }
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(hover ? Ink.ink : Ink.quiet).rotationEffect(.degrees(shut ? -90 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hover = $0 }.help(shut ? "Expand (Option-click for all)" : "Collapse (Option-click for all)")
        .contextMenu { Button("Collapse All") { Folds.shared.set(all, shut: true) }; Button("Expand All") { Folds.shared.set(all, shut: false) } }
        .accessibilityValue(shut ? "Collapsed, \(count)" : "Expanded").accessibilityAddTraits(.isHeader)
    }
}

/// The words on a filled button. The Mac grays the button when it's disabled or its window is behind another, so they darken too.
struct OnFill: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.appearsActive) private var active
    func body(content: Content) -> some View { content.foregroundStyle(enabled && active ? Ink.onAccent : Ink.quiet) }
}
struct MainLabel: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).modifier(OnFill()) }
}

/// Follows the pointer with the Mac's own tracking, which also works on top of a text view.
struct PointerSpot: NSViewRepresentable {
    /// Where the pointer is from the left edge, or nil once it leaves.
    var moved: (CGFloat?) -> Void
    // Unclipped, a view counts as visible past its own edges, and everything nearby would light up too.
    func makeNSView(context: Context) -> Spot { let v = Spot(); v.clipsToBounds = true; return v }
    func updateNSView(_ v: Spot, context: Context) { v.moved = moved }
    final class Spot: NSView {
        var moved: ((CGFloat?) -> Void)?
        override func updateTrackingAreas() {
            super.updateTrackingAreas(); trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
        }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func mouseEntered(with e: NSEvent) { moved?(convert(e.locationInWindow, from: nil).x) }
        override func mouseMoved(with e: NSEvent) { moved?(convert(e.locationInWindow, from: nil).x) }
        override func mouseExited(with e: NSEvent) { moved?(nil) }
    }
}
extension View {
    func pointer(_ f: @escaping (CGFloat?) -> Void) -> some View { overlay { PointerSpot(moved: f).allowsHitTesting(false).accessibilityHidden(true) } }
}

/// A glass button: it brightens under the pointer and gives a little when pressed.
struct Lift<S: Shape>: ViewModifier {
    var shape: S, under = false
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    init(_ shape: S, under: Bool = false) { self.shape = shape; self.under = under }
    func body(content: Content) -> some View {
        content.contentShape(shape)
            .background(Ink.ink.opacity(hover && enabled ? 0.12 : 0), in: shape).background(under ? Ink.under : Ink.veil, in: shape)
            .glassEffect(.regular.interactive(), in: shape).pointerStyle(.default)
            .pointer { let on = $0 != nil; if hover != on { hover = on } }.animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Clear glass, for every button that isn't the main one. Apple's own takes on the accent color and looks just as important.
struct ClearGlass: ButtonStyle {
    var height: CGFloat = 30, weight = Font.Weight.medium, under = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.font(.system(size: 13, weight: weight)).lineLimit(1).foregroundStyle(!enabled ? Ink.quiet : c.role == .destructive ? Ink.late : Ink.ink)
            .padding(.horizontal, height > 32 ? 16 : 14).frame(minHeight: height).modifier(Lift(.capsule, under: under))
    }
}

// A button takes clicks only where its label is. So the circle or pill belongs in the style, never in a frame
// around the button: there it looks right, but only the icon in the middle works.

/// A round glass button with an icon. All of the circle works.
struct RoundGlass: ButtonStyle {
    var size: CGFloat = 36
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.labelStyle(.iconOnly).font(.system(size: 13, weight: .medium)).foregroundStyle(enabled ? Ink.ink : Ink.quiet).frame(width: size, height: size).modifier(Lift(.circle))
    }
}
/// A small icon button on a sheet or a piece of glass, where more glass wouldn't show: a circle that fills in under the pointer.
struct QuietRound: ButtonStyle {
    var size: CGFloat = 28, color = Ink.quiet
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.labelStyle(.iconOnly).font(.system(size: 12, weight: .semibold)).foregroundStyle(hover ? Ink.ink : color).opacity(enabled ? 1 : 0.4).frame(width: size, height: size)
            .background(Ink.ink.opacity(!enabled ? 0 : c.isPressed ? 0.2 : hover ? 0.13 : 0.06), in: .circle).contentShape(.circle).pointerStyle(.default)
            .pointer { let on = $0 != nil; if hover != on { hover = on } }
    }
}

/// An icon button inside a larger piece of glass: only the icon's own circle lights up.
struct InPill: ButtonStyle {
    /// Wider for a word instead of an icon.
    var width: CGFloat = 30
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.foregroundStyle(Ink.ink.opacity(enabled ? 1 : 0.3)).frame(width: width, height: 30).background(Ink.ink.opacity(!enabled ? 0 : c.isPressed ? 0.2 : hover ? 0.12 : 0), in: .capsule)
            .frame(height: 36).contentShape(.rect).pointer { let on = $0 != nil; if hover != on { hover = on } }
    }
}

/// The piece of glass that sits on the current choice, a little taller than its track so the track's rim bends through it.
struct GlassThumb: View {
    /// 1 at rest, where it has to show what's chosen. Lifted, it clears so you can see through it.
    var fill = 1.0
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Capsule().fill(scheme == .dark ? Look.shared.pill.opacity(0.2 + 0.7 * fill) : .white.opacity(0.24 * fill + 0.1)).overlay { if scheme != .dark { Capsule().fill(Ink.accent.opacity(0.13 * fill)) } }
            .glassEffect(.clear, in: .capsule).shadow(color: .black.opacity(0.14), radius: 5, y: 2)
    }
}
/// What a glass thumb slides along. A quiet groove rather than more glass: glass can't bend other glass.
struct Groove: View { var body: some View { Capsule().fill(Ink.ink.opacity(0.09)).overlay { Capsule().strokeBorder(Ink.ink.opacity(0.1)) } } }

/// The lens in Resources/lens.metal. Without its file the glass still works, only the words don't bend.
enum Lens {
    static let library: ShaderLibrary? = Bundle.main.url(forResource: "lens", withExtension: "metallib").map { ShaderLibrary(url: $0) }
}

/// A row of choices in a groove. Real glass lies on the chosen one. Press or drag and it lifts off, magnifying
/// the words under it and bending them at its rim.
struct Segments: View {
    var items: [(id: String, title: String)], choice: String, name: String, pick: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width: CGFloat = 0
    @State private var held: CGFloat?
    @State private var speed: CGFloat = 0
    /// Lifted a moment longer, so a quick click also shows the glass travel.
    @State private var gliding = 0
    @State private var over: Int?
    @FocusState private var focused: Bool
    static let tall: CGFloat = 34

    var body: some View {
        let one = width / CGFloat(max(1, items.count)), now = items.firstIndex { $0.id == choice }
        let up = held != nil || gliding > 0, x = held.map { slide($0 - one / 2, width - one) } ?? one * CGFloat(now ?? 0)
        Color.clear.frame(height: Self.tall).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay { if width > 0 { SegmentsGlass(items: items.map(\.title), width: width, shows: now != nil, over: over, x: x, lift: up ? 1 : 0, stretch: still ? 0 : speed) } }
            .contentShape(.capsule).pointerStyle(.default)
            .pointer { let i = $0.map(at); if over != i { over = i } }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { held = $0.location.x; speed = min(1, abs($0.velocity.width) / 1400) }
                .onEnded { let i = at($0.location.x); held = nil; speed = 0; choose(i) })
            .overlay { if focused { Capsule().strokeBorder(Ink.accent, lineWidth: 2).padding(-4) } }
            .animation(.spring(duration: 0.32, bounce: 0.28), value: x).animation(.spring(duration: 0.34, bounce: 0.36), value: up).animation(.easeOut(duration: 0.18), value: speed).animation(.easeOut(duration: 0.12), value: over)
            .onChange(of: choice) { gliding += 1; Task { try? await Task.sleep(for: .milliseconds(240)); gliding -= 1 } }
            .focusable(interactions: .activate).focusEffectDisabled().focused($focused)
            .onKeyPress(.leftArrow) { step(-1) }.onKeyPress(.rightArrow) { step(1) }
            .accessibilityRepresentation { Picker(name, selection: Binding(get: { choice }, set: { pick($0) })) { ForEach(items, id: \.id) { Text($0.title).tag($0.id) } } }
    }
    /// Past either end it follows only a little, like something on a spring.
    private func slide(_ x: CGFloat, _ end: CGFloat) -> CGFloat { x < 0 ? max(-7, x * 0.12) : x > end ? end + min(7, (x - end) * 0.12) : x }
    private func at(_ x: CGFloat) -> Int { width > 0 ? min(items.count - 1, max(0, Int(x / (width / CGFloat(items.count))))) : 0 }
    private func choose(_ i: Int) { if items[i].id != choice { pick(items[i].id) } }
    private func step(_ n: Int) -> KeyPress.Result { choose(min(items.count - 1, max(0, (items.firstIndex { $0.id == choice } ?? 0) + n))); return .handled }
}

/// The groove and its words, a hole where the glass is, the glass, and in it the same words seen through a lens.
private struct SegmentsGlass: View, Animatable {
    var items: [String], width: CGFloat, shows: Bool, over: Int?
    var x: CGFloat, lift: CGFloat, stretch: CGFloat
    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { .init(x, .init(lift, stretch)) }
        set { x = newValue.first; lift = newValue.second.first; stretch = newValue.second.second }
    }
    private static let room: CGFloat = 16

    var body: some View {
        let one = width / CGFloat(max(1, items.count)), tall = Segments.tall, up = max(0, lift)
        let w = one + 4 + up * 16 + stretch * 14, h = tall + 4 + up * 11 - stretch * 5, mid = CGPoint(x: x + one / 2, y: tall / 2)
        let lit = min(items.count - 1, max(0, Int(mid.x / max(1, one))))
        ZStack {
            if shows, Lens.library != nil { row(one, lit).modifier(Look(mid: mid, size: .init(width: w, height: h), up: up, inside: false, room: Self.room)) } else { row(one, lit) }
            if shows {
                GlassThumb(fill: 1 - min(1, up)).frame(width: w, height: h).position(mid)
                if Lens.library != nil { row(one, lit).modifier(Look(mid: mid, size: .init(width: w, height: h), up: up, inside: true, room: Self.room)) } else { words(one, lit).mask { Capsule().frame(width: w, height: h).position(mid) } }
            }
        }
        .frame(width: width, height: tall).background(Ink.veil, in: .capsule).allowsHitTesting(false)
    }
    private func row(_ one: CGFloat, _ lit: Int) -> some View { words(one, lit).background { Groove() } }
    private func words(_ one: CGFloat, _ lit: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, t in
                Text(t).font(.callout.weight(shows && i == lit ? .semibold : .medium)).foregroundStyle(Ink.ink).lineLimit(1).frame(width: one, height: Segments.tall)
                    .background { if over == i, !shows || i != lit { Capsule().fill(Ink.ink.opacity(0.08)) } }
            }
        }
    }
    private struct Look: ViewModifier {
        var mid: CGPoint, size: CGSize, up: CGFloat, inside: Bool, room: CGFloat
        func body(content: Content) -> some View {
            content.padding(room).compositingGroup()
                .layerEffect(Lens.library!.lens(.float2(mid.x + room, mid.y + room), .float2(size.width / 2, size.height / 2), .float(1 + 0.13 * up), .float(8 + 7 * up), .float(inside ? 1 : 0)), maxSampleOffset: .init(width: 40, height: 40))
                .padding(-room)
        }
    }
}

private struct GlassUnless: ViewModifier {
    var flat: Bool
    init(_ f: Bool) { flat = f }
    func body(content: Content) -> some View { if flat { content.pointerStyle(.default) } else { content.modifier(Lift(.capsule)) } }
}
