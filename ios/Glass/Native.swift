import SwiftUI

// The few color and picture types that have different names on the Mac and on iPhone and iPad.

#if os(macOS)
import AppKit
typealias NativeColor = NSColor
typealias NativeImage = NSImage
#else
import UIKit
typealias NativeColor = UIColor
typealias NativeImage = UIImage
extension UIColor {
    convenience init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init(red: r, green: g, blue: b, alpha: a) }
    /// The Mac's way of reading one part of a color.
    private var parts: (h: CGFloat, s: CGFloat, b: CGFloat) { var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0; getHue(&h, saturation: &s, brightness: &b, alpha: nil); return (h, s, b) }
    private var rgb: (r: CGFloat, g: CGFloat, b: CGFloat) { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0; getRed(&r, green: &g, blue: &b, alpha: nil); return (r, g, b) }
    var hueComponent: CGFloat { parts.h }
    var saturationComponent: CGFloat { parts.s }
    var brightnessComponent: CGFloat { parts.b }
    var redComponent: CGFloat { rgb.r }
    var greenComponent: CGFloat { rgb.g }
    var blueComponent: CGFloat { rgb.b }
}
#endif

extension NativeColor {
    convenience init(hex: UInt32) { self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
    /// A color from its hue, strength and brightness, in the ordinary screen colors.
    static func hsb(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> NativeColor {
        #if os(macOS)
        NSColor(colorSpace: .sRGB, hue: h, saturation: s, brightness: b, alpha: 1)
        #else
        UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        #endif
    }
    var srgb: NativeColor? {
        #if os(macOS)
        usingColorSpace(.sRGB)
        #else
        self
        #endif
    }
}

extension NativeImage {
    static func drawn(_ i: CGImage, _ size: CGSize) -> NativeImage {
        #if os(macOS)
        NSImage(cgImage: i, size: size)
        #else
        UIImage(cgImage: i, scale: CGFloat(i.width) / size.width, orientation: .up)
        #endif
    }
}

extension Color {
    init(native c: NativeColor) {
        #if os(macOS)
        self.init(nsColor: c)
        #else
        self.init(uiColor: c)
        #endif
    }
    /// One color for light mode and one for dark.
    init(_ light: UInt32, _ dark: UInt32) {
        #if os(macOS)
        self = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light) })
        #else
        self = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
        #endif
    }
}
