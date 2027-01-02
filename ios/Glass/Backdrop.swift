import CoreGraphics

/// What moves behind the glass. Most take their colors from the palette, so any of them goes with any palette.
enum Backdrop: String, CaseIterable, Identifiable {
    case ink, edge, bend, cove, rise, swell, dunes, drift, flare, veil, glow, prism, map, winter, strings, village, midnight, rose, clover, blossom, summer, moonlight, harvest, plain, blank, own
    var id: String { rawValue }
    var name: String { switch self { case .ink: "Soft Shapes"; case .plain: "Still"; case .own: "Your Own"; case .strings: "String Lights"; case .village: "Village Lights"; case .summer: "Summer Night"; default: rawValue.capitalized } }

    /// The ones drawn by film.metal, by their number there. The first nine are film gradients: strong color, real black and grain.
    var drawn: Int? { Self.numbered.firstIndex(of: self) }
    private static let numbered: [Backdrop] = [.edge, .bend, .cove, .rise, .swell, .dunes, .drift, .flare, .veil, .glow, .prism, .map, .winter, .strings, .village, .midnight, .rose, .clover, .blossom, .summer, .moonlight, .harvest]
    /// The seasonal ones, with colors of their own (Sky.swift).
    var sky: Sky? { Sky.all[self] }
    var christmas: Bool { self == .strings || self == .village }
    var film: Bool { drawn.map { $0 < 9 } ?? false }

    /// Strong enough that titles and controls need a calmer patch behind them.
    var strong: Bool { film || sky != nil || self == .own }

    /// One shape, drawn for a 1440 by 900 window and scaled to fill the real one.
    struct Piece {
        var path: CGPath, color: Int, blur: CGFloat, alpha: CGFloat = 0.9
        /// How far it drifts each way, and about how many seconds that takes.
        var sway: CGSize, period: Double
    }

    static let base = CGSize(width: 1440, height: 900)
    /// Whether it drifts and answers you at all.
    var moves: Bool { ![.plain, .blank, .own].contains(self) }

    var pieces: [Piece] { Self.all[self] ?? [] }
    private static let all: [Backdrop: [Piece]] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, make($0)) })

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private static func draw(_ f: (CGMutablePath) -> Void) -> CGPath { let m = CGMutablePath(); f(m); m.closeSubpath(); return m }
    private static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), transform: nil) }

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
        case .plain:
            return [Piece(path: oval(180, 80, 1300, 900), color: 0, blur: 130, sway: .zero, period: 60), Piece(path: oval(1340, 860, 1300, 900), color: 1, blur: 130, sway: .zero, period: 60)]
        default: return []
        }
    }
}

/// The photo or video you picked for the background (OwnPicture.swift).
struct Own: Codable, Hashable { var id: String, video: Bool }

/// The sliders in Settings, all from 0 to 1. Light and dark mode each keep their own.
struct Tune: Codable, Hashable {
    var opacity = 1.0, color = 0.5, softness = 0.45, grain = 0.5, speed = 0.4
    /// Your own picture starts sharp, and a little pale so words read over it.
    static let own = Tune(opacity: 0.8, softness: 0)
}
