import SwiftUI

struct ClaudeTab: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    @ObservedObject private var store = Store.shared
    @State private var s: Full?
    @State private var u: Usage?
    @State private var newer: [String] = []
    @State private var key = ""
    @State private var words = ""
    @State private var editing: ClassInfo?
    @State private var amount = ""
    @State private var day = Day.today
    @State private var warn = ""
    @State private var removing = false

    struct Full: Decodable { var has_key: Bool, shared_key_from: String?; var key_hint: String, summary_instructions: String, default_instructions: String, credit_warn_below: Double
        var own: Bool { has_key && (shared_key_from ?? "").isEmpty } }
    struct NewModels: Decodable { struct Item: Decodable { var id: String, name: String }; var models: [Item] }
    struct Usage: Decodable {
        struct Job: Decodable, Identifiable { let id: String; var recording_title: String?; var kind: String?; var status: String, created_at: String, input_tokens: Int?; var output_tokens: Int?; var cost_usd: Double? }
        struct TopUp: Decodable, Identifiable { let id: String; var amount_usd: Double, date: String }
        struct Person: Decodable { var name: String, spent_usd: Double, requests: Int }
        struct Month: Decodable { var month: String, cost_usd: Double, summaries: Int }
        var shared_key_from: String?; var family: [Person]?; var jobs: [Job], topups: [TopUp], spent_usd: Double, added_usd: Double, remaining_usd: Double?; var warn_below: Double, low: Bool, average_cost_usd: Double?; var input_tokens: Int, output_tokens: Int, by_month: [Month]
        var shared: Bool { !(shared_key_from ?? "").isEmpty }
    }

    var body: some View {
        Group { if let s { keyPart(s); modelPart; wordsPart(s); classPart; if let u { usagePart(u) } } else { ProgressView().frame(maxWidth: .infinity).padding(40) } }
            .task { await load() }
            .sheet(item: $editing) { c in ClassWords(klass: c, usual: s.map { $0.summary_instructions.isEmpty ? $0.default_instructions : $0.summary_instructions } ?? "") }
    }

    private func keyPart(_ s: Full) -> some View {
        Panel(title: "Your key") {
            if let who = s.shared_key_from, !who.isEmpty { Say("You're using \(who)'s key, so what you ask Claude is billed to \(who). To pay for your own, save a key here.") }
            else { Say("Claude is billed to your own Anthropic account. The key is kept on your server and never shown again.") }
            SetRow(title: s.own ? "Saved, ending in \(s.key_hint.filter { $0.isLetter || $0.isNumber })" : "Anthropic API key") {
                SecretField(hint: s.own ? "Paste a new one" : "sk-ant-...", text: $key).frame(width: 210)
                Button { let k = key.trimmingCharacters(in: .whitespacesAndNewlines); Task { if await put(["api_key": k], "Key saved.") { key = "" } } } label: { MainLabel(s.own ? "Replace" : "Save") }.modifier(MainButton()).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack {
                Button("Open the Anthropic Console") { NSWorkspace.shared.open(URL(string: "https://console.anthropic.com/settings/keys")!) }
                if s.own { Button("Remove Key", role: .destructive) { removing = true } }
                Spacer()
            }.padding(.top, 2)
        }
        .confirmationDialog("Remove your key?", isPresented: $removing) { Button("Remove", role: .destructive) { Task { await put(["api_key": ""], "Key removed.") } } } message: { Text("Summaries and study guides stop working until you add one again.") }
    }

    private var modelPart: some View {
        let done = (u?.jobs ?? []).filter { $0.status == "done" && $0.kind == "summary" && ($0.input_tokens ?? 0) > 0 }
        let tin = done.isEmpty ? 28000 : done.reduce(0) { $0 + ($1.input_tokens ?? 0) } / done.count, tout = done.isEmpty ? 5000 : done.reduce(0) { $0 + ($1.output_tokens ?? 0) } / done.count
        return Panel(title: "Usual model and speed") {
            Say("What's picked when a Claude panel opens. You always see the price and can change it before anything is sent.")
            ModelTable(choice: Binding(get: { desk.usual }, set: { c in if let c { Task { await put(["summary_model": c.model, "summary_mode": c.mode], nil) } } }), tokensIn: tin, tokensOut: tout)
                .padding(.horizontal, 13).padding(.vertical, 8).background(Ink.row, in: .rect(cornerRadius: 11))
            Say(done.isEmpty ? "Prices are for one typical 50-minute lecture. Longer ones cost more." : "Prices are for one lecture, from your average so far.")
            if !newer.isEmpty { Say("Anthropic has released \(newer.joined(separator: " and ")). This version of CourseLoad can't use \(newer.count == 1 ? "it" : "them") yet, so nothing changes until you update.") }
        }
    }

    private func wordsPart(_ s: Full) -> some View {
        let now = s.summary_instructions.isEmpty ? s.default_instructions : s.summary_instructions
        return Panel(title: "What to ask for in summaries") {
            Say("Used for every lecture, unless its class has its own below.")
            WriteBox(text: $words)
            HStack {
                Button { Task { await put(["summary_instructions": words], "Instructions saved.", fresh: true) } } label: { MainLabel("Save") }.modifier(MainButton()).disabled(words == now || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if words != now { Button("Undo Changes") { words = now } }
                if !s.summary_instructions.isEmpty { Button("Use CourseLoad's") { Task { await put(["summary_instructions": ""], "Back to CourseLoad's own.", fresh: true) } } }
                Spacer()
            }.padding(.top, 2)
        }
    }

    @ViewBuilder private var classPart: some View {
        if !store.visibleClasses.isEmpty {
            Panel(title: "For each class") {
                Say("Give a class its own, like \"list every reaction mechanism\" for chemistry.")
                ForEach(store.visibleClasses) { c in
                    let own = !(c.summary_instructions ?? "").isEmpty
                    Button { editing = c } label: {
                        HStack(spacing: 11) {
                            Circle().fill(Ink.tint(c.color)).frame(width: 11, height: 11); Text(c.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                            Spacer(minLength: 8); Text(own ? "Its own" : "The usual").foregroundStyle(own ? Ink.accent : Ink.quiet)
                        }.padding(.horizontal, 13).frame(height: 40).background(Ink.row, in: .rect(cornerRadius: 11)).contentShape(.rect)
                    }.buttonStyle(.plain).modifier(Outline())
                }
            }
        }
    }

    private func usagePart(_ u: Usage) -> some View {
        Panel(title: "Usage and credit") {
            HStack(alignment: .top, spacing: 10) {
                if u.shared { stat("Paid for by", u.shared_key_from ?? "", "With their key") } else {
                    let left = u.remaining_usd.flatMap { r in u.average_cost_usd.flatMap { $0 > 0 ? Int(max(0, r) / $0) : nil } }
                    stat("Left, about", u.remaining_usd.map { ClaudeSettings.money(max(0, $0)) } ?? "Unknown", u.remaining_usd == nil ? "Add what you've paid in" : left.map { "Around \($0) more summaries" } ?? "", bad: u.low)
                }
                stat("Spent", ClaudeSettings.money(u.spent_usd), Settle.many(u.jobs.filter { $0.status == "done" }.count, "request"))
                stat("Text sent and written", tokens(u.input_tokens + u.output_tokens), "tokens, \(tokens(u.output_tokens)) of them written")
            }
            if let r = u.remaining_usd, u.added_usd > 0, !u.shared { PartBar(part: r / u.added_usd, bad: u.low).padding(.horizontal, 4).padding(.vertical, 2) }
            if u.low { Say("Credit is below \(ClaudeSettings.money(u.warn_below)). Add more in the Anthropic Console, then write it down here.", bad: true) }
            if let f = u.family, !f.isEmpty { Say("Includes " + f.map { "\($0.name): \(ClaudeSettings.money($0.spent_usd)) for \(Settle.many($0.requests, "request"))" }.joined(separator: ", ") + ".") }
            if !u.by_month.isEmpty { head("By month"); ForEach(u.by_month, id: \.month) { m in plain(Day.format(m.month + "-01", "MMMMyyyy"), Settle.many(m.summaries, "request"), ClaudeSettings.money(m.cost_usd)) } }
            if !u.jobs.isEmpty {
                head("Latest requests")
                ForEach(u.jobs.prefix(10)) { j in plain(j.recording_title ?? "Recording", Day.format(String(j.created_at.prefix(10)), "MMMd") + (j.status == "done" ? "" : j.status == "queued" ? ", in progress" : ", failed"), j.status == "queued" ? "" : ClaudeSettings.money(j.cost_usd ?? 0)) }
            }
            if !u.shared {
                head("Credit you've added")
                ForEach(u.topups) { t in
                    HStack { Text(ClaudeSettings.money(t.amount_usd)).fontWeight(.semibold).foregroundStyle(Ink.ink); Text(Day.format(t.date, "MMMMd")).foregroundStyle(Ink.quiet); Spacer()
                        Button("Remove", systemImage: "xmark") { Task { await Settle.run { try await $0.ok("DELETE", "/claude/topups/\(t.id)") }; await load() } }.labelStyle(.iconOnly).buttonStyle(InPill()).help("Remove") }
                        .padding(.leading, 13).padding(.trailing, 6).frame(height: 40).background(Ink.row, in: .rect(cornerRadius: 11))
                }
                SetRow(title: "Add credit you bought") {
                    FormField(hint: "Dollars", text: $amount).frame(width: 90); DatePill(date: day, name: "Bought on") { day = $0 }.frame(width: 150)
                    Button("Add") { Task { if await Settle.run({ try await $0.ok("POST", "/claude/topups", json: ["amount_usd": Double(amount) ?? 0, "date": day]) }) { amount = "" }; await load() } }.disabled((Double(amount) ?? 0) <= 0)
                }
                SetRow(title: "Warn me when it's below") {
                    FormField(hint: "Dollars", text: $warn).frame(width: 90)
                    Button("Save") { if let n = Double(warn), n >= 0 { Task { await put(["credit_warn_below": n], "Saved.") } } }.disabled(Double(warn).map { $0 < 0 || $0 == s?.credit_warn_below } ?? true)
                }
                Say("Anthropic doesn't share your balance with apps, so this is what you've added minus what CourseLoad has spent.")
            }
        }
    }
    private func head(_ t: String) -> some View { Text(t).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 4).padding(.top, 6) }
    private func plain(_ a: String, _ b: String, _ c: String) -> some View {
        HStack(spacing: 10) { Text(a).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 8); Text(b).font(.callout).foregroundStyle(Ink.quiet).fixedSize(); Text(c).monospacedDigit().foregroundStyle(Ink.ink).frame(width: 62, alignment: .trailing) }
            .padding(.horizontal, 13).frame(height: 36).background(Ink.row, in: .rect(cornerRadius: 11))
    }
    private func stat(_ a: String, _ b: String, _ c: String, bad: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(a).font(.callout).foregroundStyle(Ink.quiet); Text(b).font(.system(size: 22, weight: .bold)).foregroundStyle(bad ? Ink.late : Ink.ink).lineLimit(1).minimumScaleFactor(0.6); Text(c).font(.callout).foregroundStyle(Ink.quiet) }
            .padding(13).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Ink.row, in: .rect(cornerRadius: 11)).accessibilityElement(children: .combine)
    }
    private func tokens(_ n: Int) -> String { n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000) : n >= 1000 ? "\(n / 1000)k" : "\(n)" }

    private func load(fresh: Bool = false) async {
        guard let api = APIClient.shared else { return }
        async let a = api.get("/claude/settings", as: Full.self), b = api.get("/claude/usage", as: Usage.self), c: Void = desk.load()
        let first = s == nil
        if let x = try? await a {
            s = x
            if first || fresh { words = x.summary_instructions.isEmpty ? x.default_instructions : x.summary_instructions; warn = String(format: "%g", x.credit_warn_below) }
        } else if first { store.say("Couldn't load the Claude settings.", error: true) }
        u = (try? await b) ?? u; await c
        if first, s?.has_key == true { newer = (try? await api.get("/claude/new-models", as: NewModels.self))?.models.map(\.name) ?? [] }
    }
    @discardableResult private func put(_ body: [String: Any], _ said: String?, fresh: Bool = false) async -> Bool {
        let ok = await Settle.run { try await $0.ok("PUT", "/claude/settings", json: body) }
        if ok { if let said { store.say(said) }; await load(fresh: fresh) }
        return ok
    }
}

/// One class's own instructions for summaries.
private struct ClassWords: View {
    @Environment(\.dismiss) private var dismiss
    var klass: ClassInfo, usual: String
    @State private var text = ""
    @State private var saving = false
    var body: some View {
        let own = !(klass.summary_instructions ?? "").isEmpty
        SetSheet(title: "Summaries for \(klass.name)", width: 560) {
            Say(own ? "This class has its own instructions." : "This class uses the usual ones. Change them here and only this class changes.")
            WriteBox(text: $text, height: 280)
        } buttons: {
            if own { Button("Use the Usual") { save("") } }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button { save(same(text, usual) ? "" : text) } label: { MainLabel("Save") }.modifier(MainButton()).disabled(saving)
        }.onAppear { text = own ? klass.summary_instructions! : usual }
    }
    private func same(_ a: String, _ b: String) -> Bool { a.trimmingCharacters(in: .whitespacesAndNewlines) == b.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func save(_ t: String) { saving = true; Task { var c = klass; c.summary_instructions = t; if await Store.shared.updateClass(c) { dismiss() }; saving = false } }
}
