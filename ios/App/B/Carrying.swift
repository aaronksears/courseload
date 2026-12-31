import SwiftUI
import UniformTypeIdentifiers

// Two ways to drag work. The iPhone's Week page has its own: the card itself lifts, follows your finger and settles where
// it's dropped. The iPad uses the system's, which also works between columns and with a mouse.

/// What's being dragged on the planning pages, so days and hours can get ready for it.
@MainActor @Observable
final class Carry {
    static let shared = Carry()
    /// The assignment or to-do that's been picked up.
    var id: String?
    /// The day, list or hours it's held over.
    var over: String?
    /// iOS can ask for the same thing more than once in a drag, so it's over when the last one is let go.
    @ObservationIgnored private var parcels = 0
    @ObservationIgnored fileprivate private(set) var trip = 0
    /// Where each day of the week row is on screen.
    @ObservationIgnored var days: [String: CGRect] = [:]
    fileprivate func pick(_ id: String) -> Int { self.id = id; parcels += 1; return trip }
    fileprivate func letGo(_ t: Int) { guard t == trip else { return }; parcels -= 1; if parcels == 0 { id = nil } }
    /// It's been dropped. iOS can hold on to it for a while after that.
    func done() { id = nil; over = nil; card = nil; loose = false; landed = false; hours?.aim(nil); parcels = 0; trip += 1 }
    func day(at p: CGPoint) -> String? { days.first { $0.value.contains(p) }.map { String($0.key.prefix(10)) } }

    /// The bottom of the row of days, wherever it is now.
    var foot: CGFloat { let up = days.filter { $0.key.hasSuffix("+") }; return (up.isEmpty ? days : up).values.map(\.maxY).max() ?? 0 }

    // MARK: the iPhone's own drag

    struct Card { var title: String, color: Color?, from: CGRect }
    private(set) var card: Card?
    private(set) var at = CGPoint.zero
    /// It has left its row, so it's small enough to see past.
    private(set) var loose = false
    /// It's going into the place it was dropped on.
    private(set) var landed = false
    @ObservationIgnored private var began = CGPoint.zero
    /// Where the lists are, and whether they'd take something: set by the page.
    @ObservationIgnored var lists: [String: CGRect] = [:]
    @ObservationIgnored var takes: (String, String) -> Bool = { _, _ in false }
    @ObservationIgnored var take: (String, String) -> Void = { _, _ in }
    @ObservationIgnored var page = Reach()
    /// The hours, when they're showing. Aiming says whether that's a place it can go.
    struct Hours { var key: String, area: () -> CGRect, aim: (CGFloat?) -> Void, drop: (String) -> Void }
    @ObservationIgnored var hours: Hours?

    func lift(_ id: String, _ c: Card, at p: CGPoint) {
        done(); began = p; at = p
        withAnimation(.snappy(duration: 0.2)) { card = c }
        self.id = id; UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    func move(to p: CGPoint) {
        guard card != nil, !landed else { return }
        at = p
        if !loose, hypot(p.x - began.x, p.y - began.y) > 10 { withAnimation(.snappy(duration: 0.24)) { loose = true } }
        guard loose else { return }
        aim()
        // Over a day, the page stays put.
        if let over, days[over] != nil || days[over + "+"] != nil { page.aim(nil) } else { page.aim(p.y) { [weak self] in self?.aim() } }
    }
    private func aim() {
        guard let id, loose, !landed else { return }
        var to = day(at: at).flatMap { takes(id, $0) ? $0 : "" } // a day that has it already takes nothing, and hides what's under it
        if to == nil, let h = hours, !id.hasPrefix("todo:") {
            let a = h.area()
            if a.contains(CGPoint(x: a.midX, y: at.y)) { h.aim(at.y); to = "hours" }
        }
        if to != "hours" { hours?.aim(nil) }
        if to == nil { to = lists.first { $0.value.contains(at) && takes(id, $0.key) }?.key }
        if to == "" { to = nil }
        guard to != over else { return }
        withAnimation(.snappy(duration: 0.18)) { over = to }
        if to != nil { UISelectionFeedbackGenerator().selectionChanged() }
    }
    /// Let go: it settles into its new place, or goes back to its row.
    func drop(cancelled: Bool = false) {
        guard let id, let card, !landed else { return }
        page.aim(nil)
        let to = cancelled ? nil : over, t = trip
        if to == "hours" { hours?.drop(id); done(); return }
        if let to {
            let f = days[to + "+"] ?? days[to] ?? lists[to]
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            take(to, id)
            withAnimation(.snappy(duration: 0.24)) { landed = true; if let f { at = CGPoint(x: f.midX, y: lists[to] == nil ? f.midY : at.y) } } completion: { if self.trip == t { self.done() } }
        } else {
            withAnimation(.snappy(duration: 0.28)) { loose = false; over = nil; at = began; self.card = card } completion: { if self.trip == t { withAnimation(.easeOut(duration: 0.12)) { self.done() } } }
        }
    }
}

/// What follows your finger while you drag.
struct CarryChip: View {
    var title: String, color: Color?
    var body: some View {
        HStack(spacing: 10) {
            if let color { Circle().fill(color).frame(width: 12, height: 12) } else { Image(systemName: "square").foregroundStyle(Ink.quiet) }
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(1)
        }
        .padding(.horizontal, 16).frame(height: 46).background(Color(0xFFFFFF, 0x262938), in: .rect(cornerRadius: 16)).contentShape(.dragPreview, .rect(cornerRadius: 16)).fixedSize(horizontal: false, vertical: true)
    }
}

extension EnvironmentValues {
    /// This page moves work with the app's own drag.
    @Entry var lifts = false
}

/// The card you're holding, over everything else on the page.
@available(iOS 26.0, *)
struct CarriedCard: View {
    private var c: Carry { .shared }
    var body: some View {
        GeometryReader { g in
            if let k = c.card {
                let o = g.frame(in: .global).origin, day = c.at.y < c.foot + 46, w: CGFloat = c.loose ? min(290, g.size.width - 20) : k.from.width, h: CGFloat = c.loose ? 50 : k.from.height
                // Above your finger, or under it near the days, so it never covers them.
                let x = c.loose && !c.landed ? min(max(c.at.x, w / 2 + 10), g.size.width - w / 2 - 10) : c.landed ? c.at.x : k.from.midX, y = c.landed ? c.at.y : c.loose ? c.at.y + (day ? 74 : -36) : k.from.midY
                HStack(spacing: 11) {
                    if let color = k.color { Circle().strokeBorder(color, lineWidth: 2.6).frame(width: 22, height: 22) } else { RoundedRectangle(cornerRadius: 6).strokeBorder(Ink.quiet, lineWidth: 2).frame(width: 20, height: 20) }
                    Text(k.title).font(.body.weight(.semibold)).foregroundStyle(Ink.ink).lineLimit(c.loose || h < 56 ? 1 : 2)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 15).frame(width: w, height: h).background(Color(0xFFFFFF, 0x262938), in: .rect(cornerRadius: 16))
                .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
                .scaleEffect(c.landed ? 0.2 : c.over == "hours" ? 0.9 : c.loose ? 1 : 1.03).opacity(c.landed || c.over == "hours" ? 0 : 1)
                .position(x: x - o.x, y: y - o.y).animation(.snappy(duration: 0.22), value: day).transition(.opacity)
            }
        }
        .ignoresSafeArea().dynamicTypeSize(...DynamicTypeSize.xLarge).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Hold, then drag. A quick swipe still scrolls and a tap still opens.
private struct Lift: UIGestureRecognizerRepresentable {
    var began: (CGPoint) -> Void
    /// Taps and scrolling wait to see whether it's a hold. Lifting or moving your finger settles that at once.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { true }
    }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer { let g = UILongPressGestureRecognizer(); g.minimumPressDuration = 0.25; g.delegate = context.coordinator; return g }
    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let p = context.converter.location(in: .global)
        switch g.state {
        case .began: began(p)
        case .changed: Carry.shared.move(to: p)
        case .ended: Carry.shared.drop()
        case .cancelled, .failed: Carry.shared.drop(cancelled: true)
        default: break
        }
    }
}
private struct Carried: ViewModifier {
    var id: String, title: String, color: Color?
    @Environment(\.lifts) private var lifts
    @State private var place = Place()
    private final class Place { var frame = CGRect.zero }
    func body(content: Content) -> some View {
        if lifts {
            content.opacity(Carry.shared.card != nil && Carry.shared.id == id ? 0.3 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.frame = $0 }
                .gesture(Lift { Carry.shared.lift(id, .init(title: title, color: color, from: place.frame), at: $0) })
        } else { content.dragged(id, title, color) }
    }
}

/// Work dropped on one of the iPad's days. Saying it moves keeps iOS from showing a plus, as if it made a copy.
struct DayDrop: DropDelegate {
    @Binding var over: Bool
    var take: (String) -> Void
    func dropEntered(info: DropInfo) { withAnimation(.easeOut(duration: 0.12)) { over = true } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { withAnimation(.easeOut(duration: 0.12)) { over = false } }
    func performDrop(info: DropInfo) -> Bool {
        over = false
        guard let p = info.itemProviders(for: [.plainText]).first else { return false }
        _ = p.loadObject(ofClass: String.self) { s, _ in if let s { Task { @MainActor in take(s) } } }
        return true
    }
}

extension View {
    /// Hold and drag, whichever way the page does it.
    func carried(_ id: String, _ title: String, _ color: Color? = nil) -> some View { modifier(Carried(id: id, title: title, color: color)) }
    /// The system's drag. Says what's been picked up, which `draggable` doesn't.
    @ViewBuilder fileprivate func dragged(_ id: String, _ title: String, _ color: Color? = nil) -> some View {
        let v = onDrag { Parcel(id, Carry.shared.pick(id)) } preview: { CarryChip(title: title, color: color) }
        if #available(iOS 27.0, *) {
            // A moment later, so whatever it was dropped on goes first.
            v.onDragSessionUpdated { s in if case .ended = s.phase { let t = Carry.shared.trip; Task { try? await Task.sleep(for: .milliseconds(80)); if t == Carry.shared.trip { Carry.shared.done() } } } }
        } else { v }
    }
}
/// What's handed over in a drag. iOS lets go of it when the drag is over, sometimes a while after. iOS 27 also says so
/// itself; on iOS 26 scrolling the page clears it too.
private final class Parcel: NSItemProvider, @unchecked Sendable {
    private var trip = 0
    convenience init(_ id: String, _ trip: Int) { self.init(object: id as NSString); self.trip = trip }
    deinit { let t = trip; Task { @MainActor in try? await Task.sleep(for: .milliseconds(120)); Carry.shared.letGo(t) } }
}

/// Finds the hours on screen while something is held over them, and scrolls when it's held near the top or
/// bottom. iOS scrolls for work dragged from a list, but stops over the tab bar, so this only moves when iOS isn't.
@MainActor
final class Reach: NSObject {
    fileprivate(set) weak var hours: UIView?
    private(set) var y: CGFloat?
    /// The first and last minute shown.
    var span = (0, 24 * 60)
    private var link: CADisplayLink?
    private var moved: () -> Void = {}, last: CGFloat?
    /// Where the hours start, on screen.
    var area: CGRect { hours.map { $0.convert($0.bounds, to: nil) } ?? .zero }
    var top: CGFloat { hours.map { $0.convert($0.bounds, to: nil).minY } ?? 0 }

    func aim(_ y: CGFloat?, moved: @escaping () -> Void = {}) {
        self.y = y; self.moved = moved
        if y == nil { last = nil; link?.invalidate(); link = nil } else if link == nil { link = CADisplayLink(target: self, selector: #selector(step)); link?.add(to: .main, forMode: .common) }
        moved()
    }
    @objc private func step(_ l: CADisplayLink) {
        guard let y, let hours, let window = hours.window else { aim(nil); return }
        var v = hours.superview
        while let n = v, !(n is UIScrollView) { v = n.superview }
        guard let scroll = v as? UIScrollView else { return }
        let still = last == nil || last == scroll.contentOffset.y
        last = scroll.contentOffset.y
        guard still else { moved(); return }
        // The week row can be at the top and the tab bar is at the bottom, so it starts inside of those.
        let up = window.safeAreaInsets.top + 170, down = window.bounds.height - window.safeAreaInsets.bottom - 130
        let pull = y < up ? max(-1, (y - up) / 90) : y > down ? min(1, (y - down) / 90) : 0
        guard pull != 0 else { return }
        let low = -scroll.adjustedContentInset.top, high = max(low, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
        let to = min(high, max(low, scroll.contentOffset.y + pull * 460 * CGFloat(l.targetTimestamp - l.timestamp)))
        guard to != scroll.contentOffset.y else { return }
        scroll.contentOffset.y = to; last = scroll.contentOffset.y; moved()
    }
}
struct ReachView: UIViewRepresentable {
    var reach: Reach
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; reach.hours = v; return v }
    func updateUIView(_ v: UIView, context: Context) { reach.hours = v }
}

/// Work dragged over the hours: shows where it would land, then puts it there.
struct HoursDrop: DropDelegate {
    var over: (CGFloat) -> Void, left: () -> Void, drop: (String?) -> Void
    func validateDrop(info: DropInfo) -> Bool { !(Carry.shared.id ?? "").hasPrefix("todo:") && info.hasItemsConforming(to: [.plainText]) }
    func dropEntered(info: DropInfo) { over(info.location.y) }
    func dropUpdated(info: DropInfo) -> DropProposal? { over(info.location.y); return DropProposal(operation: .move) }
    func dropExited(info: DropInfo) { left() }
    func performDrop(info: DropInfo) -> Bool {
        if let id = Carry.shared.id { drop(id); return true }
        guard let p = info.itemProviders(for: [.plainText]).first else { left(); return false }
        _ = p.loadObject(ofClass: String.self) { s, _ in Task { @MainActor in drop(s) } }
        return true
    }
}
