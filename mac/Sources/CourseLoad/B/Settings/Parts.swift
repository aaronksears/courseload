import AppKit
import SwiftUI

/// A line of settings: what it is and why, then its control.
struct SetRow<C: View>: View {
    var title: String, hint = ""
    @ViewBuilder var control: C
    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold).foregroundStyle(Ink.ink)
                if !hint.isEmpty { Text(hint).font(.callout).foregroundStyle(Ink.quiet) }
            }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 16)
            control
        }
        .padding(.horizontal, 13).padding(.vertical, 9).frame(minHeight: 46).background(Ink.row, in: .rect(cornerRadius: 11))
    }
}
struct SetSwitch: View {
    var title: String, hint = ""
    @Binding var on: Bool
    init(_ title: String, _ hint: String = "", on: Binding<Bool>) { self.title = title; self.hint = hint; _on = on }
    var body: some View {
        SetRow(title: title, hint: hint) { Toggle(title, isOn: $on).labelsHidden().toggleStyle(.switch).tint(Ink.accent) }
    }
}
/// The one button that matters most, shaped like the clear ones beside it.
struct MainButton: ViewModifier { func body(content: Content) -> some View { content.buttonStyle(.glassProminent).buttonBorderShape(.capsule).controlSize(.large) } }
/// A few quiet words of explanation.
extension EnvironmentValues { @Entry var sayInset: CGFloat = 4 }
struct Say: View {
    @Environment(\.sayInset) private var inset
    var text: String, bad = false
    init(_ t: String, bad: Bool = false) { text = t; self.bad = bad }
    var body: some View { if !text.isEmpty { Text(text).font(.callout).foregroundStyle(bad ? Ink.late : Ink.quiet).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, inset) } }
}
/// A box for many lines of writing.
struct WriteBox: View {
    @Binding var text: String
    var height: CGFloat = 190
    @FocusState private var on: Bool
    var body: some View {
        TextEditor(text: $text).font(.system(size: 13)).foregroundStyle(Ink.ink).scrollContentBackground(.hidden).focused($on).padding(10).frame(height: height)
            .background(Ink.row, in: .rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(on ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: on ? 2 : 1) }
    }
}
/// A password or key, never shown.
struct SecretField: View {
    var hint: String
    @Binding var text: String
    var submit: () -> Void = {}
    @FocusState private var on: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16)
        SecureField(hint, text: $text, prompt: Text("")).textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.ink).focused($on).onSubmit(submit).modifier(Hint(text: hint, empty: text.isEmpty))
            .padding(.horizontal, 14).frame(height: 32).background(Color(0xFFFFFF, 0x0F111B).opacity(0.55), in: shape).overlay { shape.strokeBorder(on ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: on ? 2 : 1) }
            .contentShape(shape).onTapGesture { on = true }
    }
}
/// A sheet's frame: its title, what's in it, and its buttons.
struct SetSheet<C: View, B: View>: View {
    var title: String, width: CGFloat = 520
    @ViewBuilder var content: C
    @ViewBuilder var buttons: B
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
            content
            HStack { buttons }.controlSize(.large)
        }
        .buttonStyle(ClearGlass()).tint(Ink.accent).environment(\.sayInset, 0).padding(24).frame(width: width).presentationBackground(Color(0xFFFFFF, 0x1F2130))
    }
}

enum Settle {
    /// Does something with the server; if it fails, says why.
    @MainActor @discardableResult
    static func run(_ work: (APIClient) async throws -> Void) async -> Bool {
        guard let api = APIClient.shared else { return false }
        do { try await work(api); return true } catch { Store.shared.say(error.localizedDescription, error: true); return false }
    }
    static func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    static func many(_ n: Int, _ one: String, _ more: String? = nil) -> String { "\(n.formatted()) \(n == 1 ? one : more ?? one + "s")" }
    /// Server times are UTC, with or without saying so.
    static func date(_ s: String?) -> Date? {
        guard var t = s, t.count >= 19 else { return nil }
        t = String(t.prefix(19)) + "Z"; return try? Date(t, strategy: .iso8601)
    }
    static func ago(_ d: Date?) -> String {
        guard let d else { return "" }
        let m = Int(Date().timeIntervalSince(d) / 60)
        return m < 2 ? "just now" : m < 60 ? "\(m) minutes ago" : m < 36 * 60 ? many(Int((Double(m) / 60).rounded()), "hour") + " ago" : many(Int((Double(m) / 1440).rounded()), "day") + " ago"
    }
    /// Asks where to put it, then downloads straight to the disk, since a semester with audio can be gigabytes.
    @MainActor static func save(_ path: String, _ query: [String: String] = [:], name: String) async {
        let p = NSSavePanel(); p.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-"); p.canCreateDirectories = true
        guard await p.begin() == .OK, let to = p.url, let api = APIClient.shared else { return }
        Store.shared.say("Downloading \(to.lastPathComponent)...")
        do {
            let (tmp, r) = try await APIClient.session.download(for: api.makeRequest("GET", path, query: query))
            guard let code = (r as? HTTPURLResponse)?.statusCode, code < 300 else { try? FileManager.default.removeItem(at: tmp); throw APIError.http((r as? HTTPURLResponse)?.statusCode ?? 0, "The download didn't work.") }
            // The save panel already asked about replacing a file that was there.
            if FileManager.default.fileExists(atPath: to.path) { _ = try FileManager.default.replaceItemAt(to, withItemAt: tmp) } else { try FileManager.default.moveItem(at: tmp, to: to) }
            Store.shared.say("Saved \(to.lastPathComponent)", action: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([to]) }
        } catch { Store.shared.say(error.localizedDescription, error: true) }
    }
}

/// Things in a line that goes on to the next one when it's full.
struct FlowRow: Layout {
    var spacing: CGFloat = 8, line: CGFloat = 8
    func sizeThatFits(proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) -> CGSize { let r = place(s, p.width ?? 10_000); return CGSize(width: p.width ?? r.width, height: r.height) }
    func placeSubviews(in b: CGRect, proposal p: ProposedViewSize, subviews s: Subviews, cache: inout ()) { for (i, o) in place(s, b.width).spots.enumerated() { s[i].place(at: CGPoint(x: b.minX + o.x, y: b.minY + o.y), proposal: .unspecified) } }
    private func place(_ s: Subviews, _ width: CGFloat) -> (spots: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, wide: CGFloat = 0, out: [CGPoint] = []
        for v in s {
            let z = v.sizeThatFits(.unspecified)
            if x > 0, x + z.width > width { x = 0; y += tall + line; tall = 0 }
            out.append(CGPoint(x: x, y: y)); x += z.width + spacing; tall = max(tall, z.height); wide = max(wide, x - spacing)
        }
        return (out, wide, y + tall)
    }
}
