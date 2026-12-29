import SwiftUI

/// Adds a class or changes one.
struct ClassForm: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    var klass: ClassInfo?
    @State private var c = ClassInfo(id: "", name: "")
    @State private var newTerm = false
    @State private var problem: String?
    @State private var saving = false
    static let colors = ["#B5603E", "#6B7F3A", "#C98E82", "#2D6E6A", "#C4952F", "#85608F", "#4F7088", "#8A9A5B", "#9C4A2F", "#B39B72"]
    private static let days = ["Su", "M", "Tu", "W", "Th", "F", "Sa"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(klass == nil ? "New class" : "Edit class").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            ScrollView {
                VStack(spacing: 9) {
                    line("Name") { FormField(hint: "Organic Chemistry II", text: $c.name, starts: klass == nil) }
                    line("Number") { HStack(spacing: 8) { FormField(hint: "CHEM 202", text: text(\.class_number)); FormField(hint: "Section", text: text(\.section)).frame(width: 110) } }
                    line("Professor") { FormField(hint: "Dr. Alvarez", text: text(\.professor)) }
                    line("Term") {
                        if newTerm { FormField(hint: "Fall 2026", text: text(\.term), starts: true) } else {
                            FormMenu(name: "Term", items: [("", "No term", "minus")] + terms.map { ($0, $0, "calendar") } + [("+", "New term…", "plus")], choice: c.term ?? "", wide: true) { if $0 == "+" { newTerm = true; c.term = "" } else { c.term = $0 } }
                        }
                    }
                    line("Days") {
                        HStack(spacing: 7) { ForEach(Array(Self.days.enumerated()), id: \.offset) { i, d in DayDot(name: d, on: Lectures.weekdays(c.meeting_days).contains(i)) { toggle(i) } } }
                    }
                    line("Time") { HStack(spacing: 8) { TimePill(time: c.start_time ?? "", name: "Starts", none: "Starts") { c.start_time = $0 }; Text("to").foregroundStyle(Ink.quiet); TimePill(time: c.end_time ?? "", name: "Ends", none: "Ends") { c.end_time = $0 } } }
                    line("Place") { HStack(spacing: 8) { FormField(hint: "Chemistry Hall", text: text(\.location)); FormField(hint: "Room", text: text(\.room)).frame(width: 110) } }
                    line("Color") {
                        HStack(spacing: 8) {
                            ForEach(Self.colors, id: \.self) { h in swatch(h) }
                            ColorPicker("Another color", selection: Binding(get: { Color(hex: c.color ?? Self.colors[0]) }, set: { n in if let r = NSColor(n).usingColorSpace(.sRGB) { c.color = String(format: "#%02X%02X%02X", Int((r.redComponent * 255).rounded()), Int((r.greenComponent * 255).rounded()), Int((r.blueComponent * 255).rounded())) } }), supportsOpacity: false).labelsHidden().help("Another color")
                        }
                    }
                    line("Credits") { FormField(hint: "4", text: text(\.credits)) }
                    line("Course site") { FormField(hint: "https://canvas.school.edu/courses/1234", text: text(\.site_url)) }
                    line("Nicknames") { FormField(hint: "orgo, ochem (for quick add)", text: text(\.nicknames)) }
                    line("Notes", tall: true) { FormField(hint: "Textbook, office hours, syllabus links", text: text(\.notes), lines: 3...6) }
                    line("Summaries", tall: true) { FormField(hint: "Instructions for this class's lecture summaries. Empty uses your usual ones.", text: text(\.summary_instructions), lines: 2...6) }
                }
                .padding(.horizontal, 3).padding(.vertical, 2)
            }
            .scrollIndicators(.never).modifier(EdgeFade(depth: 20)).frame(maxHeight: 540).padding(.horizontal, -3)
            if let problem { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button { save() } label: { MainLabel(klass == nil ? "Add Class" : "Save") }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction).disabled(saving)
            }.controlSize(.large)
        }
        .buttonStyle(ClearGlass()).padding(24).frame(width: 520).interactiveDismissDisabled(saving)
        .onAppear {
            if let klass { c = klass } else {
                let used = Set(store.classes.compactMap(\.color))
                c.color = Self.colors.first { !used.contains($0) } ?? Self.colors[0]
                c.term = store.semesterFilter.hasPrefix("term:") ? String(store.semesterFilter.dropFirst(5)) : store.classes.last { $0.archived != true }?.term ?? ""
            }
        }
    }

    private var terms: [String] { var t = store.termNames; if let mine = c.term, !mine.isEmpty, !t.contains(mine) { t.append(mine) }; return t }
    private func text(_ k: WritableKeyPath<ClassInfo, String?>) -> Binding<String> { Binding(get: { c[keyPath: k] ?? "" }, set: { c[keyPath: k] = $0; problem = nil }) }
    private func line<C: View>(_ n: String, tall: Bool = false, @ViewBuilder _ v: @escaping () -> C) -> some View {
        HStack(alignment: tall ? .top : .center, spacing: 12) { Text(n).foregroundStyle(Ink.quiet).padding(.top, tall ? 8 : 0).frame(width: 78, alignment: .leading); v().frame(maxWidth: .infinity, alignment: .leading) }.frame(minHeight: 32)
    }
    private func toggle(_ i: Int) {
        var d = Set(Lectures.weekdays(c.meeting_days)); if d.contains(i) { d.remove(i) } else { d.insert(i) }
        c.meeting_days = d.sorted().map { Self.days[$0] }.joined(separator: ",")
    }
    private func swatch(_ h: String) -> some View {
        let on = c.color?.uppercased() == h
        return Button { c.color = h } label: { Circle().fill(Color(hex: h)).frame(width: 24, height: 24).overlay { Circle().strokeBorder(on ? Ink.ink : .clear, lineWidth: 2).padding(-4) }.contentShape(.circle) }
            .buttonStyle(.plain).pointerStyle(.link).accessibilityLabel("Color \((Self.colors.firstIndex(of: h) ?? 0) + 1)").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save() {
        c.name = c.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.name.isEmpty else { problem = "Give the class a name."; return }
        var site = (c.site_url ?? "").trimmingCharacters(in: .whitespaces)
        if !site.isEmpty {
            if !site.contains("://") { site = "https://" + site }
            guard let u = URL(string: site), ["http", "https"].contains(u.scheme ?? ""), u.host?.contains(".") == true else { problem = "That course site doesn't look like a web address."; return }
        }
        c.site_url = site; c.term = c.term?.trimmingCharacters(in: .whitespaces)
        if let s = BlockTime.minutes(c.start_time), let e = BlockTime.minutes(c.end_time), e <= s { problem = "The class ends before it starts."; return }
        saving = true
        Task {
            defer { saving = false }
            if klass != nil { if await store.updateClass(c) { dismiss() } else { fail() }; return }
            var body = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(c))) as? [String: Any] ?? [:]
            body.removeValue(forKey: "id")
            if let made = await store.createClass(body) { dismiss(); nav.go(.klass(made.id)) } else { fail() }
        }
    }
    /// The message belongs in the form, not behind it.
    private func fail() { problem = store.notice?.text ?? "Couldn't save the class."; store.notice = nil }
}

private struct DayDot: View {
    var name: String, on: Bool, act: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: act) {
            Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.ink).frame(width: 34, height: 34)
                .background { if on { Circle().fill(.clear).glassEffect(.regular.tint(Ink.accent.opacity(0.35)).interactive(), in: .circle) } else { Circle().fill(Ink.ink.opacity(hover ? 0.13 : 0.06)) } }
                .overlay { if on { Circle().strokeBorder(Ink.accent, lineWidth: 1.5) } }.contentShape(.circle)
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}
