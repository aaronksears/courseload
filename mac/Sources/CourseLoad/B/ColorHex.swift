import SwiftUI

extension Color {
    /// "#B5603E", the way the server stores class colors. (The iPhone app's is in Theme.swift.)
    init(hex: String?) {
        var s = (hex ?? "").trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        let v = s.count == 6 ? UInt32(s, radix: 16) ?? 0x7A7F9A : 0x7A7F9A
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
