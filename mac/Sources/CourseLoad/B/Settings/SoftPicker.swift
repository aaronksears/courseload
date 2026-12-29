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
            ColorField(strength: strength * most, h: h, depth: depth, now: Color(hex: hex)) { h = $0; depth = $1; send() }
            HStack(spacing: 10) {
                Text("Muted").foregroundStyle(Ink.quiet)
                Slider(value: Binding(get: { strength }, set: { strength = $0; send() }), in: 0...1).accessibilityLabel("How strong the color is")
                Text("Vivid").foregroundStyle(Ink.quiet)
            }.font(.callout)
            HStack(spacing: 10) {
                Circle().fill(Color(hex: hex)).frame(width: 30, height: 30).overlay { Circle().strokeBorder(Ink.line) }
                FormField(hint: "#4353C4", text: $typed, submit: enter).frame(width: 110)
                if typed.uppercased() != hex.uppercased() { Button("Use", action: enter).disabled(Self.clean(typed) == nil) }
            }
        }
        .frame(width: Self.size.width).onAppear { read() }.onChange(of: hex) { if hex != mine { read() } else { typed = hex } }
    }
    private func send() { mine = Shade.hex(Shade.even(Self.light(depth), strength * most, h)); hex = mine }
    private func enter() { if let c = Self.clean(typed) { hex = c } }
    private func read() { let c = Shade.evenly(Shade.number(hex)); if c.c > 0.012 { h = c.h }; strength = min(1, c.c / most); depth = min(1, max(0, (Self.top - c.l) / Self.reach)); typed = hex.uppercased() }
    static let top = 0.93, reach = 0.52
    static func light(_ depth: Double) -> Double { top - reach * depth }
    static func clean(_ s: String) -> String? { let t = s.trimmingCharacters(in: ["#", " "]).uppercased(); return t.count == 6 && UInt32(t, radix: 16) != nil ? "#" + t : nil }
}

private struct ColorField: View {
    var strength: Double, h: Double, depth: Double, now: Color, pick: (Double, Double) -> Void
    @FocusState private var focused: Bool
    /// Every color at this strength, small, for the Mac to smooth out.
    private static func picture(_ strength: Double) -> Image {
        let w = 90, h = 50
        var px = [UInt8](); px.reserveCapacity(w * h * 4)
        for y in 0..<h { for x in 0..<w { let c = Shade.even(SoftPicker.light(Double(y) / Double(h - 1)), strength, Double(x) / Double(w - 1)); px += [UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255), 255] } }
        let cg = CGDataProvider(data: Data(px) as CFData).flatMap { CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
        return cg.map { Image(decorative: $0, scale: 1) } ?? Image(systemName: "circle")
    }
    var body: some View {
        let size = SoftPicker.size, shape = RoundedRectangle(cornerRadius: 16)
        Self.picture(strength).resizable().interpolation(.high)
        .frame(width: size.width, height: size.height).clipShape(shape).overlay { shape.strokeBorder(focused ? Ink.accent : Ink.line, lineWidth: focused ? 2 : 1) }
        .overlay(alignment: .topLeading) {
            Circle().fill(now).frame(width: 22, height: 22).overlay { Circle().strokeBorder(.white, lineWidth: 3) }.shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .offset(x: h * size.width - 11, y: depth * size.height - 11).allowsHitTesting(false)
        }
        .contentShape(shape).gesture(DragGesture(minimumDistance: 0).onChanged { pick(min(0.999, max(0, $0.location.x / size.width)), min(1, max(0, $0.location.y / size.height))) })
        .focusable(interactions: .activate).focusEffectDisabled().focused($focused)
        .onKeyPress(.leftArrow) { pick(max(0, h - 0.01), depth); return .handled }.onKeyPress(.rightArrow) { pick(min(0.999, h + 0.01), depth); return .handled }
        .onKeyPress(.upArrow) { pick(h, max(0, depth - 0.02)); return .handled }.onKeyPress(.downArrow) { pick(h, min(1, depth + 0.02)); return .handled }
        .accessibilityElement().accessibilityLabel("Color").accessibilityValue("Hue \(Int(h * 360)), \(Int(depth * 100)) percent deep")
        .accessibilityAdjustableAction { pick(($0 == .increment ? h + 0.03 : h + 0.97).truncatingRemainder(dividingBy: 1), depth) }
    }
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
