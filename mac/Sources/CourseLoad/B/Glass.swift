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
    struct Item: Identifiable { var id: String; var title: String; var symbol: String; var on: Bool }
    var label: String, size: CGFloat, weight: Font.Weight, items: [Item]
    var edge: Edge = .bottom
    /// Fills the width it's given, so the list lines up with it and nothing moves when the choice changes.
    var wide = false
    /// On glass already, as in the sidebar: a quiet fill, since glass on glass shifts and smears under the pointer.
    var flat = false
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
            .padding(.horizontal, 14).frame(height: size > 14 ? 36 : 32).contentShape(.capsule)
            .background { if flat { Capsule().fill(Ink.ink.opacity(open ? 0.16 : hover ? 0.12 : 0.07)) } }
        }
        .buttonStyle(.plain).onHover { hover = $0 }.glassEffect(flat ? .identity : .regular.interactive(), in: .capsule)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .popover(isPresented: $open, arrowEdge: edge) {
            // The list closes first; changing the page under it at the same moment makes it stutter.
            GlassList(items: items, small: flat, width: wide ? max(flat ? 0 : 210, width) : 210) { t in open = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { pick(t) } }
        }
        .accessibilityValue(items.first(where: \.on)?.title ?? "")
    }
}

/// The open list. It keeps its own place, starting on the current choice.
private struct GlassList: View {
    var items: [GlassMenu.Item], small: Bool, width: CGFloat
    var choose: (String) -> Void
    @State private var at: String?
    @FocusState private var focused: Bool

    init(items: [GlassMenu.Item], small: Bool, width: CGFloat, choose: @escaping (String) -> Void) {
        self.items = items; self.small = small; self.width = width; self.choose = choose
        _at = State(initialValue: items.first(where: \.on)?.id)
    }

    var body: some View {
        VStack(spacing: 2) {
            ForEach(items) { i in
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
                .buttonStyle(.plain).focusable(false).onHover { if $0 { at = i.id } }
                .accessibilityAddTraits(i.on ? .isSelected : [])
            }
        }
        .padding(8).frame(width: width)
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
        .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
        .onKeyPress(.return) { if let at { choose(at) }; return .handled }
    }
    private func step(_ n: Int) -> KeyPress.Result { let i = items.firstIndex { $0.id == at } ?? 0; at = items[(i + n + items.count) % items.count].id; return .handled }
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
    @FocusState private var on: Bool
    var body: some View {
        TextField(hint, text: $text, prompt: Text("")).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.ink).focused($on).onSubmit(submit)
            .modifier(Hint(text: hint, empty: text.isEmpty)).padding(.horizontal, 14).frame(height: 32)
            .background(Color(0xFFFFFF, 0x0F111B).opacity(0.55), in: .capsule).overlay { Capsule().strokeBorder(on ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: on ? 2 : 1) }
            .contentShape(.capsule).onTapGesture { on = true }
    }
}
/// One line of a form: what it is, then its control, filling the same width as the others.
struct FormLine<C: View>: View {
    var name: String
    @ViewBuilder var control: C
    var body: some View {
        HStack(spacing: 12) { Text(name).foregroundStyle(Ink.quiet).frame(width: 62, alignment: .leading); control.frame(maxWidth: .infinity, alignment: .leading) }.frame(minHeight: 32)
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
