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
            .mask {
                let a = v ? UnitPoint.top : .leading, b = v ? UnitPoint.bottom : .trailing
                let first = LinearGradient(colors: [.clear, .black], startPoint: a, endPoint: b), last = LinearGradient(colors: [.black, .clear], startPoint: a, endPoint: b)
                if v { VStack(spacing: 0) { first.frame(height: ends.width); Color.black; last.frame(height: ends.height) } }
                else { HStack(spacing: 0) { first.frame(width: ends.width); Color.black; last.frame(width: ends.height) } }
            }
    }
}

/// A dropdown made of glass: a glass button, and a glass list that works with the arrow keys.
struct GlassMenu: View {
    struct Item: Identifiable { var id: String; var title: String; var symbol: String; var on: Bool }
    var label: String, size: CGFloat, weight: Font.Weight, items: [Item]
    var edge: Edge = .bottom
    var pick: (String) -> Void
    @State private var open = false
    @State private var at: String?
    @FocusState private var focused: Bool
    var body: some View {
        Button { at = items.first(where: \.on)?.id; open = true } label: {
            HStack(spacing: 7) {
                Text(label).font(.system(size: size, weight: weight)).foregroundStyle(Ink.ink)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.quiet)
            }
            .padding(.horizontal, 14).padding(.vertical, 8).contentShape(.capsule)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
        .popover(isPresented: $open, arrowEdge: edge) {
            VStack(spacing: 2) {
                ForEach(items) { i in
                    Button { choose(i.id) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: i.symbol).frame(width: 18).foregroundStyle(Ink.accent)
                            Text(i.title).foregroundStyle(Ink.ink)
                            Spacer(minLength: 20)
                            if i.on { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.accent) }
                        }
                        .font(.system(size: 14, weight: .medium)).padding(.horizontal, 11).frame(height: 34)
                        .background(at == i.id ? Ink.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 10)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).focusable(false).onHover { if $0 { at = i.id } }
                    .accessibilityAddTraits(i.on ? .isSelected : [])
                }
            }
            .padding(8).frame(width: 210)
            .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
            .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
            .onKeyPress(.return) { if let at { choose(at) }; return .handled }
        }
        .accessibilityValue(items.first(where: \.on)?.title ?? "")
    }
    private func choose(_ t: String) { open = false; pick(t) }
    private func step(_ n: Int) -> KeyPress.Result { let i = items.firstIndex { $0.id == at } ?? 0; at = items[(i + n + items.count) % items.count].id; return .handled }
}
