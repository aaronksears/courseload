import AppKit
import Foundation

/// What's due in the next week, for the menu bar. Refreshed every 15 minutes and
/// whenever the menu opens (the open menu shows the last list; the next one is fresher).
@MainActor
final class DueSoonMenu {
    static let shared = DueSoonMenu()

    struct Item {
        let id: String
        let title: String
        let className: String
        let color: NSColor
        let due: Date
        let hasTime: Bool
        var overdue: Bool { due < Date() }
    }

    private(set) var items: [Item] = []
    private(set) var loaded = false
    private var timer: Timer?
    private var lastFetch = Date.distantPast
    private var api: API?

    /// How many are due today or overdue, shown next to the menu bar icon.
    var urgentCount: Int { items.filter { $0.overdue || Calendar.current.isDateInToday($0.due) }.count }

    func start(api: API) {
        self.api = api
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
            Task { @MainActor in await DueSoonMenu.shared.refresh() }
        }
        Task { await refresh() }
    }

    func refreshIfStale() {
        if Date().timeIntervalSince(lastFetch) > 60 { Task { await refresh() } }
    }

    func refresh() async {
        guard let api else { return }
        lastFetch = Date()
        do {
            async let a = api.ok("GET", "/assignments")
            async let c = api.ok("GET", "/classes")
            let (ar, cr) = try await (a, c)
            items = DueSoonMenu.build(assignments: ar.list, classes: cr.list)
            loaded = true
            MenuBar.shared?.refresh()
        } catch {
            // Keep the last list; signed out or offline.
        }
    }

    static func build(assignments: [[String: Any]], classes: [[String: Any]], now: Date = Date()) -> [Item] {
        var byId: [String: [String: Any]] = [:]
        for c in classes { if let id = c["id"] as? String { byId[id] = c } }
        let cal = Calendar.current
        let horizon = cal.date(byAdding: .day, value: 7, to: cal.startOfDay(for: now))!
        let oldest = cal.date(byAdding: .day, value: -14, to: cal.startOfDay(for: now))!
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return assignments.compactMap { a -> Item? in
            guard (a["status"] as? String) != "done", let id = a["id"] as? String,
                  let dueStr = a["due_date"] as? String, let day = df.date(from: String(dueStr.prefix(10))) else { return nil }
            let klass = byId[a["class_id"] as? String ?? ""]
            if (klass?["archived"] as? Bool) == true { return nil }
            var due = cal.date(bySettingHour: 23, minute: 59, second: 0, of: day)!
            var hasTime = false
            let bits = (a["due_time"] as? String ?? "").split(separator: ":").compactMap { Int($0) }
            if bits.count >= 2, let t = cal.date(bySettingHour: bits[0], minute: bits[1], second: 0, of: day) {
                due = t
                hasTime = true
            }
            guard due >= oldest, due < horizon else { return nil }
            return Item(id: id, title: a["title"] as? String ?? "", className: klass?["name"] as? String ?? "",
                        color: NSColor(hex: klass?["color"] as? String) ?? .controlAccentColor, due: due, hasTime: hasTime)
        }
        .sorted { $0.due < $1.due }
    }

    static func label(_ i: Item) -> String {
        let cal = Calendar.current
        let tf = DateFormatter()
        tf.timeStyle = .short
        tf.dateStyle = .none
        let time = i.hasTime ? " " + tf.string(from: i.due) : ""
        let wf = DateFormatter()
        wf.dateFormat = "EEE"
        if i.overdue && !cal.isDateInToday(i.due) { return "Overdue · " + wf.string(from: i.due) }
        if cal.isDateInToday(i.due) { return (i.overdue ? "Overdue · today" : "Today") + time }
        if cal.isDateInTomorrow(i.due) { return "Tomorrow" + time }
        return wf.string(from: i.due) + time
    }

    /// Menu rows: a colored dot, the title, and "Class · Today 11:59 PM" in gray.
    func addItems(to menu: NSMenu, target: AnyObject, action: Selector) {
        let head = NSMenuItem(title: items.isEmpty ? (loaded ? "Nothing due this week" : "Due soon") : "Due soon", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for i in items.prefix(8) {
            let row = NSMenuItem(title: i.title, action: action, keyEquivalent: "")
            row.target = target
            row.representedObject = i.id
            let text = NSMutableAttributedString(string: i.title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
            let sub = "\n\(i.className) · \(DueSoonMenu.label(i))"
            text.append(NSAttributedString(string: sub, attributes: [
                .font: NSFont.menuFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: i.overdue ? NSColor.systemRed : NSColor.secondaryLabelColor,
            ]))
            row.attributedTitle = text
            row.image = DueSoonMenu.dot(i.color)
            menu.addItem(row)
        }
        if items.count > 8 {
            let more = NSMenuItem(title: "\(items.count - 8) more this week", action: nil, keyEquivalent: "")
            more.isEnabled = false
            menu.addItem(more)
        }
    }

    static func dot(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }
}

extension NSColor {
    convenience init?(hex: String?) {
        var s = (hex ?? "").trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        if s.count == 3 { s = s.map { "\($0)\($0)" }.joined() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
