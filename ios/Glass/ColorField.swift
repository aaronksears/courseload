import SwiftUI

/// The gentle color picker's range, and the exact codes you can type.
enum SoftColor {
    static let top = 0.93, reach = 0.52
    static func light(_ depth: Double) -> Double { top - reach * depth }
    static func clean(_ s: String) -> String? { let t = s.trimmingCharacters(in: ["#", " "]).uppercased(); return t.count == 6 && UInt32(t, radix: 16) != nil ? "#" + t : nil }
}

/// Every hue across, light to deep down.
struct ColorField: View {
    var size: CGSize
    var strength: Double, h: Double, depth: Double, now: Color, pick: (Double, Double) -> Void
    @FocusState private var focused: Bool
    /// Every color at this strength, small, for the Mac to smooth out.
    private static func picture(_ strength: Double) -> Image {
        let w = 90, h = 50
        var px = [UInt8](); px.reserveCapacity(w * h * 4)
        for y in 0..<h { for x in 0..<w { let c = Shade.even(SoftColor.light(Double(y) / Double(h - 1)), strength, Double(x) / Double(w - 1)); px += [UInt8(c >> 16 & 255), UInt8(c >> 8 & 255), UInt8(c & 255), 255] } }
        let cg = CGDataProvider(data: Data(px) as CFData).flatMap { CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) }
        return cg.map { Image(decorative: $0, scale: 1) } ?? Image(systemName: "circle")
    }
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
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
