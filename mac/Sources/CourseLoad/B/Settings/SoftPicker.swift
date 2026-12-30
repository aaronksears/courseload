import SwiftUI

/// A color picker that stays gentle: hues across, light to deep down, and how strong they are. For an exact color, type its code.
struct SoftPicker: View {
    /// "#4353C4"
    @Binding var hex: String
    /// The strongest it gets: background shapes need less than buttons and classes do.
    var most = 0.125
    @State private var h = 0.6
    @State private var depth = 0.4
    @State private var strength = 0.7
    @State private var typed = ""
    @State private var mine = ""
    static let size = CGSize(width: 268, height: 150)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ColorField(size: Self.size, strength: strength * most, h: h, depth: depth, now: Color(hex: hex)) { h = $0; depth = $1; send() }
            HStack(spacing: 10) {
                Text("Muted").foregroundStyle(Ink.quiet)
                Slider(value: Binding(get: { strength }, set: { strength = $0; send() }), in: 0...1).accessibilityLabel("How strong the color is")
                Text("Vivid").foregroundStyle(Ink.quiet)
            }.font(.callout)
            HStack(spacing: 10) {
                Circle().fill(Color(hex: hex)).frame(width: 30, height: 30).overlay { Circle().strokeBorder(Ink.line) }
                FormField(hint: "#4353C4", text: $typed, submit: enter).frame(width: 110)
                if typed.uppercased() != hex.uppercased() { Button("Use", action: enter).disabled(SoftColor.clean(typed) == nil) }
            }
        }
        .frame(width: Self.size.width).onAppear { read() }.onChange(of: hex) { if hex != mine { read() } else { typed = hex } }
    }
    private func send() { mine = Shade.hex(Shade.even(SoftColor.light(depth), strength * most, h)); hex = mine }
    private func enter() { if let c = SoftColor.clean(typed) { hex = c } }
    private func read() { let c = Shade.evenly(Shade.number(hex)); if c.c > 0.012 { h = c.h }; strength = min(1, c.c / most); depth = min(1, max(0, (SoftColor.top - c.l) / SoftColor.reach)); typed = hex.uppercased() }
}

/// A round color you can pick: it grows a little under the pointer.
struct DotButton: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration c: Configuration) -> some View {
        c.label.scaleEffect(c.isPressed ? 0.94 : hover ? 1.13 : 1).pointerStyle(.link)
            .pointer { let on = $0 != nil; if hover != on { hover = on } }.animation(.easeOut(duration: 0.12), value: hover)
    }
}
/// A round swatch that opens the picker.
struct PickSwatch: View {
    var name: String
    @Binding var hex: String
    var on = false, size: CGFloat = 24, ring = true
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            ZStack {
                if on { Circle().fill(Color(hex: hex)) } else { Circle().fill(AngularGradient(colors: stride(from: 0.0, through: 1, by: 0.125).map { Color(nsColor: NSColor(hex: Shade.even(0.82, 0.09, $0))) }, center: .center)) }
                if !on { Image(systemName: "plus").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(Color(nsColor: NSColor(hex: 0x20233A))) }
            }
            .frame(width: size, height: size).overlay { Circle().strokeBorder(on && ring ? Ink.ink : .clear, lineWidth: 2).padding(-4) }.contentShape(.circle)
        }
        .buttonStyle(DotButton()).help(name).accessibilityLabel(name)
        .popover(isPresented: $open, arrowEdge: .bottom) { SoftPicker(hex: $hex).padding(18).background { Ink.under.padding(-40) } }
    }
}
