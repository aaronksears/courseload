import SwiftUI
import UniformTypeIdentifiers

/// What's being dragged on the planning pages, so days and hours can get ready for it.
@MainActor @Observable
final class Carry {
    static let shared = Carry()
    /// The assignment or to-do that's been picked up.
    var id: String?
    /// The day a time block is held over.
    var over: String?
    /// Where each day of the week row is on screen.
    /// iOS can ask for the same thing more than once in a drag, so it's over when the last one is let go.
    @ObservationIgnored private var parcels = 0
    @ObservationIgnored fileprivate private(set) var trip = 0
    @ObservationIgnored var days: [String: CGRect] = [:]
    fileprivate func pick(_ id: String) -> Int { self.id = id; parcels += 1; return trip }
    fileprivate func letGo(_ t: Int) { guard t == trip else { return }; parcels -= 1; if parcels == 0 { id = nil } }
    /// It's been dropped. iOS can hold on to it for a while after that.
    func done() { id = nil; over = nil; parcels = 0; trip += 1 }
    func day(at p: CGPoint) -> String? { days.first { $0.value.contains(p) }.map { String($0.key.prefix(10)) } }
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

extension View {
    /// Hold and drag. Says what's been picked up, which `draggable` doesn't.
    @ViewBuilder func carried(_ id: String, _ title: String, _ color: Color? = nil) -> some View {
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
    private var link: CADisplayLink?
    private var moved: () -> Void = {}, last: CGFloat?
    /// Where the hours start, on screen.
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
