import CoreGraphics

/// What moves behind the glass. Each one uses the palette's own five colors, so any of them goes with any palette.
enum Backdrop: String, CaseIterable, Identifiable {
    case ink, waves, bubbles, aurora, ribbons, plain
    var id: String { rawValue }
    var name: String { switch self { case .ink: "Soft Shapes"; case .waves: "Waves"; case .bubbles: "Bubbles"; case .aurora: "Aurora"; case .ribbons: "Ribbons"; case .plain: "Still" } }

    /// One shape, drawn for a 1440 by 900 window and scaled to fill the real one.
    struct Piece {
        var path: CGPath, color: Int, blur: CGFloat, alpha: CGFloat = 0.9
        /// How far it drifts each way, about how many seconds that takes, and how much it tilts as it goes.
        var sway: CGSize, period: Double, tilt: CGFloat = 0
        /// Clearer in the middle, like a bubble.
        var hollow = false
    }

    static let base = CGSize(width: 1440, height: 900)
    /// Whether it drifts and answers you at all.
    var moves: Bool { self != .plain }

    var pieces: [Piece] { Self.all[self] ?? [] }
    private static let all: [Backdrop: [Piece]] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, make($0)) })

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static func draw(_ f: (CGMutablePath) -> Void) -> CGPath { let m = CGMutablePath(); f(m); m.closeSubpath(); return m }
    private static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, turn: CGFloat = 0) -> CGPath {
        var t = CGAffineTransform(translationX: x, y: y).rotated(by: turn)
        return CGPath(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), transform: &t)
    }

    private static func make(_ b: Backdrop) -> [Piece] {
        switch b {
        case .ink:
            let shapes = [
                draw { $0.move(to: pt(-160, -160)); $0.addLine(to: pt(620, -160)); $0.addCurve(to: pt(210, 580), control1: pt(700, 240), control2: pt(540, 540)); $0.addCurve(to: pt(-160, 300), control1: pt(-100, 620), control2: pt(-160, 480)) },
                draw { $0.addEllipse(in: CGRect(x: 840, y: -480, width: 860, height: 880)) },
                draw { $0.move(to: pt(280, 1060)); $0.addCurve(to: pt(860, 500), control1: pt(310, 640), control2: pt(560, 440)); $0.addCurve(to: pt(1230, 1060), control1: pt(1160, 560), control2: pt(1260, 700)) },
                draw { $0.move(to: pt(960, 1060)); $0.addCurve(to: pt(1620, 510), control1: pt(990, 680), control2: pt(1180, 480)); $0.addLine(to: pt(1620, 1060)) },
                draw { $0.move(to: pt(-160, 620)); $0.addCurve(to: pt(410, 1060), control1: pt(120, 570), control2: pt(350, 670)); $0.addLine(to: pt(-160, 1060)) },
            ]
            return shapes.enumerated().map { i, p in Piece(path: p, color: i, blur: 60, sway: CGSize(width: [60, 75, 70, 60, 55][i], height: [40, 50, 45, 50, 35][i]), period: 80 + Double(i) * 13) }
        case .waves:
            // Back to front, each lower and a little nearer.
            return [(0, 330, 74, 760), (4, 450, 62, 620), (1, 560, 70, 880), (3, 675, 56, 700), (2, 780, 48, 820)].enumerated().map { i, w in
                let (color, top, tall, long) = w
                let p = draw { m in
                    m.move(to: pt(-420, 1200))
                    for x in stride(from: -420.0, through: 1860, by: 20) { m.addLine(to: pt(x, CGFloat(top) + CGFloat(tall) * sin((x / Double(long) + Double(i) * 0.31) * 2 * .pi) * 0.7 + CGFloat(tall) * 0.35 * sin((x / Double(long) * 0.47 + Double(i) * 0.7) * 2 * .pi))) }
                    m.addLine(to: pt(1860, 1200))
                }
                return Piece(path: p, color: color, blur: 5, alpha: 0.62, sway: CGSize(width: 130 + 30 * CGFloat(i % 3), height: 16), period: 58 + Double(i) * 9)
            }
        case .bubbles:
            let spots: [(CGFloat, CGFloat, CGFloat, Int)] = [(210, 200, 400, 0), (1180, 170, 520, 1), (640, 700, 440, 2), (1330, 720, 380, 3), (120, 790, 340, 4), (720, 150, 230, 4), (960, 480, 200, 0), (400, 500, 170, 1), (1120, 860, 180, 0), (330, 900, 140, 3), (880, 270, 110, 2), (1400, 440, 130, 4), (560, 390, 90, 3)]
            return spots.enumerated().map { i, s in Piece(path: oval(s.0, s.1, s.2, s.2), color: s.3, blur: 4, alpha: 0.85, sway: CGSize(width: 34 + CGFloat(i * 17 % 40), height: 42 + CGFloat(i * 23 % 38)), period: 46 + Double(i * 11 % 37), hollow: true) }
        case .aurora:
            return [(60, 0, 300, 0.34), (330, 3, 210, 0.26), (590, 4, 330, 0.4), (850, 1, 200, 0.3), (1090, 0, 290, 0.36), (1350, 2, 240, 0.28), (1560, 3, 260, 0.38)].enumerated().map { i, a in
                let (x, color, wide, turn) = a
                return Piece(path: oval(CGFloat(x), 430 + CGFloat(i % 3) * 70, CGFloat(wide), 1250, turn: CGFloat(turn)), color: color, blur: 34, alpha: 0.8, sway: CGSize(width: 90 + CGFloat(i * 29 % 60), height: 40), period: 52 + Double(i * 13 % 41), tilt: 0.05)
            }
        case .ribbons:
            return [(0, 120, 150, -90), (1, 330, 96, 120), (4, 520, 176, -130), (3, 700, 84, 150), (2, 860, 130, -80)].enumerated().map { i, r in
                let (color, y, wide, bend) = (r.0, CGFloat(r.1), CGFloat(r.2), CGFloat(r.3))
                let line = CGMutablePath(); line.move(to: pt(-300, y + bend)); line.addCurve(to: pt(720, y), control1: pt(60, y - bend * 1.9), control2: pt(420, y + bend * 1.9)); line.addCurve(to: pt(1740, y - bend), control1: pt(1020, y - bend * 1.9), control2: pt(1380, y + bend * 1.6))
                return Piece(path: line.copy(strokingWithWidth: wide, lineCap: .round, lineJoin: .round, miterLimit: 4), color: color, blur: 5, alpha: 0.72, sway: CGSize(width: 70, height: 38 + CGFloat(i * 19 % 30)), period: 54 + Double(i * 17 % 38), tilt: 0.035)
            }
        case .plain:
            return [Piece(path: oval(180, 80, 1300, 900), color: 0, blur: 130, sway: .zero, period: 60), Piece(path: oval(1340, 860, 1300, 900), color: 1, blur: 130, sway: .zero, period: 60)]
        }
    }
}
