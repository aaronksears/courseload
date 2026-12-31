import SwiftUI

/// A celebration in ink. A finished test or project splashes from its circle; a cleared week washes up from the bottom in
/// the colors of its classes and sinks away. Only the week has a note, and with Reduce Motion
/// that's all that shows.
@MainActor @Observable
final class Cheer {
    static let shared = Cheer()
    static let key = "b.celebrate"
    struct Party: Identifiable { let id = UUID(); var finish: Finish, colors: [Color], from: CGPoint?, drops: [Drop] }
    struct Drop { var angle, speed, size, late: Double; var color: Int }
    private(set) var party: Party?
    /// The circle that was tapped, and when.
    @ObservationIgnored var touched: (at: CGPoint, when: Date)?

    /// It couldn't be saved after all.
    func stop() { withAnimation(.easeOut(duration: 0.25)) { party = nil } }
    func finished(_ a: Assignment) {
        guard UserDefaults.standard.object(forKey: Self.key) as? Bool ?? true, let f = Finish(a, all: Store.shared.assignments, today: Day.today) else { return }
        var colors = f.classes.prefix(4).map { Ink.tint(Store.shared.klass($0)?.color) }
        if colors.count < 3 { colors.append(Ink.accent) }; if colors.count < 3 { colors.append(colors[0].mix(with: .white, by: 0.35)) }
        let drops = (0..<(f.week ? 26 : 34)).map { i in Drop(angle: -.pi / 2 + .random(in: -1...1) * .pi * (f.week ? 0.22 : 0.62), speed: .random(in: f.week ? 420...820 : 190...560), size: .random(in: 3...10), late: f.week ? .random(in: 0.25...0.7) : 0, color: i) }
        let recent = touched.flatMap { Date().timeIntervalSince($0.when) < 4 ? $0.at : nil }
        let p = Party(finish: f, colors: colors, from: recent, drops: drops)
        withAnimation(.spring(duration: 0.55, bounce: 0.36)) { party = p }
        Task { try? await Task.sleep(for: .seconds(f.week ? 4.6 : 1.7)); if party?.id == p.id { withAnimation(.easeIn(duration: 0.3)) { party = nil } } }
    }
}

struct CheerView: View {
    /// How far the note sits from the bottom.
    var foot: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    private var cheer: Cheer { .shared }
    var body: some View {
        ZStack(alignment: .bottom) {
            if let p = cheer.party {
                if !still { InkParty(party: p).id(p.id).ignoresSafeArea().transition(.opacity) }
                if let note = p.finish.note {
                VStack(spacing: 14) {
                    WeekBadge(colors: p.colors, still: still)
                    Text(note).font(.title2.weight(.bold)).foregroundStyle(Ink.ink).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 34).padding(.top, 26).padding(.bottom, 24).modifier(NoteGlass())
                .padding(.horizontal, 24).padding(.bottom, foot).id(p.id).transition(still ? .opacity : .offset(y: 40).combined(with: .scale(scale: 0.8)).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .onAppear { AccessibilityNotification.Announcement(note).post() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).allowsHitTesting(false)
    }
    private struct NoteGlass: ViewModifier {
        func body(content: Content) -> some View {
            if #available(iOS 26.0, *) { content.background(Ink.row.opacity(0.55), in: .rect(cornerRadius: 32)).glassEffect(.regular, in: .rect(cornerRadius: 32)) } else { content.background(.regularMaterial, in: .rect(cornerRadius: 32)) }
        }
    }
}

/// The progress circle, large: it fills with a layer for each class, then its checkmark lands.
private struct WeekBadge: View {
    var colors: [Color], still: Bool
    @State private var level = 0.0
    @State private var slosh = 1.0
    @State private var done = false
    var body: some View {
        ZStack {
            Circle().fill(colors[0].opacity(0.16))
            ForEach(colors.indices, id: \.self) { i in
                Pour(level: level * (1 - Double(i) / Double(colors.count)), slosh: slosh * (i % 2 == 0 ? 1 : -1)).fill(colors[i])
                    .animation(still ? nil : .smooth(duration: 1.0).delay(Double(i) * 0.07), value: level)
            }.clipShape(Circle())
            Image(systemName: "checkmark").font(.system(size: 38, weight: .heavy)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .scaleEffect(done ? 1 : 0.2).opacity(done ? 1 : 0)
        }
        .frame(width: 84, height: 84).scaleEffect(done || still ? 1 : 0.9).accessibilityHidden(true)
        .onAppear {
            level = 1
            if still { slosh = 0; done = true; return }
            withAnimation(.easeOut(duration: 2.2)) { slosh = 0.35 }
            withAnimation(.spring(duration: 0.5, bounce: 0.55).delay(0.8)) { done = true }
        }
    }
}

private struct InkParty: View {
    var party: Cheer.Party
    /// Counted from when it's on screen, so its beginning is never skipped.
    @State private var start = Date()
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let o = g.frame(in: .global).origin
            TimelineView(.animation) { t in
                Canvas { c, s in
                    let t = t.date.timeIntervalSince(start), from = party.from.map { CGPoint(x: $0.x - o.x, y: $0.y - o.y) } ?? CGPoint(x: s.width / 2, y: s.height * 0.6)
                    if party.finish.week { wash(c, s, t) } else { ripple(c, from, t) }
                    drops(c, s, from, t)
                }
            }
        }.accessibilityHidden(true)
    }
    private func color(_ i: Int) -> Color { party.colors[i % party.colors.count] }

    /// Two rings going out from the circle, like a drop landing.
    private func ripple(_ c: GraphicsContext, _ p: CGPoint, _ t: Double) {
        for i in 0..<2 {
            let u = (t - Double(i) * 0.13) / 0.8; guard u > 0, u < 1 else { continue }
            let r = 14 + 104 * (1 - pow(1 - u, 3))
            c.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color(i).opacity((1 - u) * 0.6)), lineWidth: 5 * (1 - u) + 1)
        }
    }
    private func drops(_ c: GraphicsContext, _ s: CGSize, _ from: CGPoint, _ t: Double) {
        let week = party.finish.week, life = week ? 1.7 : 1.5, wide = min(s.width, 900)
        for (i, d) in party.drops.enumerated() {
            let t = t - d.late, u = t / life; guard u > 0, u < 1 else { continue }
            // Slowed by the air a little, and pulled down.
            let drag = (1 - exp(-1.1 * t)) / 1.1, vx = cos(d.angle) * d.speed, vy = sin(d.angle) * d.speed
            let start = week ? CGPoint(x: s.width / 2 + (Double(i) / Double(party.drops.count - 1) - 0.5) * wide * 0.9, y: s.height * 0.8) : from
            let x = start.x + vx * drag, y = start.y + vy * drag + 330 * t * t, fall = vy * exp(-1.1 * t) + 660 * t, side = vx * exp(-1.1 * t)
            // Faster drops are longer, along the way they're going.
            let fast = min(1.9, 1 + hypot(side, fall) / 620), r = d.size * (1 - u * 0.25)
            var g = c; g.translateBy(x: x, y: y); g.rotate(by: .radians(atan2(fall, side)))
            g.fill(Path(ellipseIn: CGRect(x: -r * fast, y: -r / sqrt(fast), width: r * 2 * fast, height: r * 2 / sqrt(fast))), with: .color(color(d.color).opacity(0.9 * (1 - u * u * u))))
        }
    }
    /// Ink rising from the bottom, a wave for each color, then sinking.
    private func wash(_ c: GraphicsContext, _ s: CGSize, _ t: Double) {
        let n = max(3, party.colors.count)
        for i in 0..<n {
            let t = t - Double(i) * 0.12, up = 1 - pow(1 - min(1, max(0, t / 1.0)), 3), down = pow(min(1, max(0, (t - 1.9) / 1.2)), 2)
            let level = (0.40 - Double(i) * 0.075) * (up + 0.05 * sin(min(1, max(0, (t - 0.7) / 0.8)) * .pi)) * (1 - down); guard level > 0.002 else { continue }
            let top = s.height * (1 - level), swell = 16 * (1 - down) * (0.5 + 0.5 * exp(-t)), shift = t * (i % 2 == 0 ? 2.6 : -2.1) + Double(i) * 1.7
            var p = Path(); p.move(to: CGPoint(x: 0, y: s.height))
            for k in stride(from: 0.0, through: 1.0, by: 0.02) { p.addLine(to: CGPoint(x: s.width * k, y: top + swell * sin(k * .pi * 2 * 1.4 + shift) + swell * 0.4 * sin(k * .pi * 2 * 3.1 - shift))) }
            p.addLine(to: CGPoint(x: s.width, y: s.height)); p.closeSubpath()
            // Each wave covers the one behind it, so the colors stay clean instead of mixing to brown.
            var under = c; under.blendMode = .destinationOut; under.fill(p, with: .color(.black))
            let ink = scheme == .dark ? color(i).mix(with: .black, by: 0.25) : color(i).mix(with: .white, by: 0.42)
            c.fill(p, with: .linearGradient(Gradient(colors: [ink.opacity(0.82), ink.opacity(0.6)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: s.height)))
        }
    }
}
