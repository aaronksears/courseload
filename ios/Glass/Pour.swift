import SwiftUI

/// Ink filled to a level. After a change its surface rocks a moment before it settles.
struct Pour: Shape {
    var level: Double, slosh: Double
    var animatableData: AnimatablePair<Double, Double> { get { .init(level, slosh) } set { level = newValue.first; slosh = newValue.second } }
    func path(in r: CGRect) -> Path {
        guard level > 0 else { return Path() }
        let top = r.maxY - r.height * level, wave = level >= 1 ? 0 : r.height * 0.16 * slosh, shift = slosh * .pi * 3
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            for i in 0...12 { let t = Double(i) / 12; p.addLine(to: CGPoint(x: r.minX + r.width * t, y: top + wave * sin(t * .pi * 2 + shift))) }
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.closeSubpath()
        }
    }
}
