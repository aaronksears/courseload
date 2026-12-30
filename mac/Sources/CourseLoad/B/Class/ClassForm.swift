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
                    line("Name") { FormField(hint: "like Organic Chemistry II", text: $c.name, starts: klass == nil) }
                    line("Number") { HStack(spacing: 8) { FormField(hint: "like CHEM 202", text: text(\.class_number)); FormField(hint: "Section", text: text(\.section)).frame(width: 110) } }
                    line("Professor") { FormField(hint: "like Dr. Alvarez", text: text(\.professor)) }
                    line("Term") {
                        if newTerm { FormField(hint: "like Fall 2026", text: text(\.term), starts: true) } else {
                            FormMenu(name: "Term", items: [("", "No term", "minus")] + terms.map { ($0, $0, "calendar") } + [("+", "New term…", "plus")], choice: c.term ?? "", wide: true) { if $0 == "+" { newTerm = true; c.term = "" } else { c.term = $0 } }
                        }
                    }
                    line("Days") {
                        HStack(spacing: 7) { ForEach(Array(Self.days.enumerated()), id: \.offset) { i, d in DayDot(name: d, on: Lectures.weekdays(c.meeting_days).contains(i)) { toggle(i) } } }
                    }
                    line("Time") { HStack(spacing: 8) { TimePill(time: c.start_time ?? "", name: "Starts", none: "Starts") { c.start_time = $0 }; Text("to").foregroundStyle(Ink.quiet); TimePill(time: c.end_time ?? "", name: "Ends", none: "Ends") { c.end_time = $0 } } }
                    line("Place") { HStack(spacing: 8) { FormField(hint: "like Chemistry Hall", text: text(\.location)); FormField(hint: "Room", text: text(\.room)).frame(width: 110) } }
                    line("Color") {
                        ColorDots(colors: Self.colors, hex: Binding(get: { c.color ?? "" }, set: { c.color = $0 }))
                    }
                    line("Icon") { IconPick(klass: $c) }
                    line("Credits") { FormField(hint: "like 4", text: text(\.credits)) }
                    line("Course site") { FormField(hint: "like https://canvas.school.edu/courses/1234", text: text(\.site_url)) }
                    line("Nicknames") { FormField(hint: "like orgo, ochem (for quick add)", text: text(\.nicknames)) }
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
                Button { save() } label: { MainLabel(klass == nil ? "Add Class" : "Save") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(saving)
            }.controlSize(.large)
        }
        .buttonStyle(ClearGlass()).padding(24).frame(width: 520).presentationBackground(Color(0xFFFFFF, 0x1F2130)).interactiveDismissDisabled(saving)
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
            if klass != nil { if await store.updateClass(c) { kept(store.klass(c.id)); dismiss() } else { fail() }; return }
            var body = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(c))) as? [String: Any] ?? [:]
            body.removeValue(forKey: "id")
            if let made = await store.createClass(body) { kept(made); dismiss(); nav.go(.klass(made.id)) } else { fail() }
        }
    }
    private func kept(_ saved: ClassInfo?) {
        func lost(_ k: KeyPath<ClassInfo, String?>) -> Bool { let v = c[keyPath: k] ?? ""; return !v.isEmpty && saved?[keyPath: k] != v }
        if lost(\.icon) || lost(\.icon_color) { store.say("The class is saved, but choosing its icon or icon color needs the newest server. Open Settings, then Server, and press Update now.", error: true) }
    }
    /// The message belongs in the form, not behind it.
    private func fail() { problem = store.notice?.text ?? "Couldn't save the class."; store.notice = nil }
}

struct DayDot: View {
    var name: String, on: Bool, act: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: act) {
            Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.ink).frame(width: 34, height: 34)
                .background(Ink.ink.opacity(hover ? 0.12 : 0), in: .circle).glassEffect(.regular.tint(on ? Ink.accent.opacity(0.35) : nil).interactive(), in: .circle)
                .overlay { if on { Circle().strokeBorder(Ink.accent, lineWidth: 1.5) } }.contentShape(.circle)
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}
