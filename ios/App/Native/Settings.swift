import SwiftUI
import UserNotifications

// Settings (TouchSettings.jsx and its cards). On the phone each card group gets
// its own page off one short list, instead of one very long scroll.

enum SettingsRoute: Hashable {
    case terms, digest, appearance, templates, recording, claude, account, server, about, sync, importWrapUp, people, calendars
}

struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var store: Store
    @State private var me: Me?
    @State private var settingUp = false

    struct Me: Decodable { var name: String; var username: String; var is_admin: Bool?; var account_requests: Int? }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.card) {
                    PageHeader(title: "Settings")
                    profile
                    Button { settingUp = true } label: {
                        Label("Set up a new semester", systemImage: "sparkles")
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    group([
                        row(.terms, "calendar", "Terms", "\(store.terms.count) \(store.terms.count == 1 ? "term" : "terms")"),
                        row(.digest, "sunrise", "Morning digest", nil),
                        row(.templates, "square.on.square", "Assignment templates", store.templates.isEmpty ? nil : "\(store.templates.count)"),
                        row(.sync, "link", "Canvas and Learning Suite", nil),
                        row(.calendars, "calendar.badge.plus", "Google Calendar", nil),
                        row(.importWrapUp, "tablecells", "Import and wrap up", nil),
                    ])
                    group([
                        row(.appearance, "paintpalette", "Appearance", nil),
                        row(.recording, "waveform", "Recording and storage", nil),
                        row(.claude, "sparkles", "Claude summaries", nil),
                    ])
                    group([
                        row(.account, "person.crop.circle", "Account and password", nil),
                        row(.people, "person.2", me?.is_admin == true ? "Family and account requests" : "Family",
                            (me?.account_requests ?? 0) > 0 ? "\(me?.account_requests ?? 0) waiting" : nil),
                        row(.server, "server.rack", "Server health", nil),
                        row(.about, "info.circle", "This app", nil),
                    ])
                }
                .pageInsets().padding(.bottom, 32)
            }
            .paperBackground()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .terms: TermsSettingsPage()
                case .digest: DigestSettingsPage()
                case .appearance: AppearanceSettingsPage()
                case .templates: TemplatesSettingsPage()
                case .recording: RecordingSettingsPage()
                case .claude: ClaudeSettingsPage()
                case .account: AccountSettingsPage()
                case .people: PeopleSettingsPage()
                case .calendars: CalendarsSettingsPage()
                case .server: ServerHealthPage()
                case .about: AboutAppPage()
                case .sync: SchoolSyncPage()
                case .importWrapUp: ImportWrapUpPage()
                }
            }
            .task { me = try? await APIClient.shared?.get("/auth/me", as: Me.self) }
            .sheet(isPresented: $settingUp) { SemesterSetupSheet() }
        }
        .presentationBackground(Theme.paper)
    }

    private var profile: some View {
        let name = me?.name ?? model.userName
        return HStack(spacing: 14) {
            Text(String(name.prefix(1)).uppercased())
                .displayFont(26, relativeTo: .title).foregroundStyle(Theme.accentInk)
                .frame(width: 56, height: 56).background(Theme.accent, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).displayFont(22, relativeTo: .title2).foregroundStyle(Theme.ink).lineLimit(1)
                Text([me.map { "@\($0.username)" }, SharedStore.serverURL?.host].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 18)
        .accessibilityElement(children: .combine)
    }

    private func group(_ rows: [AnyView]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                if i > 0 { Divider().overlay(Theme.line).padding(.leading, 58) }
                rows[i]
            }
        }
        .card(padding: 0)
    }

    private func row(_ route: SettingsRoute, _ symbol: String, _ title: String, _ detail: String?) -> AnyView {
        AnyView(NavigationLink(value: route) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 30, height: 30).background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(title).font(.body).foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5)) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.3))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14).frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain))
    }
}

/// A settings page: a titled scroll of cards on the paper background.
struct SettingsPage<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.card) { content }
                .pageInsets().padding(.bottom, 32)
        }
        .paperBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .paperBar()
        .scrollDismissesKeyboard(.interactively)
    }
}

struct Note: View {
    var text: String
    var ok = true
    init(_ text: String, ok: Bool = true) { self.text = text; self.ok = ok }
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(ok ? Theme.success : Theme.danger)
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background((ok ? Theme.success : Theme.danger).opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct Blurb: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingToggle: View {
    var label: String
    var hint: String?
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                if let hint { Text(hint).font(.caption).foregroundStyle(Theme.ink.opacity(0.6)) }
            }
        }
        .tint(Theme.accent)
        .padding(.vertical, 6)
    }
}

func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
func errorText(_ e: Error) -> String { (e as? LocalizedError)?.errorDescription ?? e.localizedDescription }

// MARK: terms

private struct TermsSettingsPage: View {
    @EnvironmentObject var store: Store
    @State private var editing: TermEditorTarget?

    var body: some View {
        let sorted = store.terms.sorted { ($0.start_date ?? "") > ($1.start_date ?? "") }
        SettingsPage(title: "Terms") {
            VStack(alignment: .leading, spacing: 12) {
                Blurb("Each term's dates set the week shown on your dashboard and the lectures listed on each class page.")
                Button { editing = .new } label: { Label("New term", systemImage: "plus") }.buttonStyle(.ghost(fullWidth: true))
                if sorted.isEmpty {
                    Blurb("No terms yet. Add one, or give a class a term, and it shows up here.")
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(sorted.enumerated()), id: \.element.name) { i, t in
                            if i > 0 { Divider().overlay(Theme.line) }
                            Button { editing = .term(t.name) } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                            if t.archived == true {
                                                Text("Archived").font(.caption2.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                                                    .padding(.horizontal, 7).padding(.vertical, 2).background(Theme.wash, in: Capsule())
                                            }
                                        }
                                        Text(summary(t)).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "pencil").foregroundStyle(Theme.ink.opacity(0.45))
                                }
                                .padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 56)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edit \(t.name)")
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                }
            }
            .card(padding: 20)
        }
        .sheet(item: $editing) { TermEditorSheet(target: $0) }
    }

    private func summary(_ t: TermInfo) -> String {
        let n = t.classes ?? 0
        var bits = ["\(n) \(n == 1 ? "class" : "classes")"]
        if let s = t.start_date, let e = t.end_date { bits.append("\(Day.format(s, "MMMd")) to \(Day.format(e, "MMMd"))") } else { bits.append("no dates yet") }
        if let fs = t.finals_start {
            let fe = t.finals_end ?? fs
            bits.append(fs == fe ? "finals \(Day.format(fs, "MMMd"))" : "finals \(Day.format(fs, "MMMd")) to \(Day.format(fe, "MMMd"))")
        }
        if let d = t.days_off, !d.isEmpty { bits.append("\(d.count) \(d.count == 1 ? "day off" : "breaks and days off")") }
        return bits.joined(separator: " · ")
    }
}

// MARK: morning digest

/// The digest on this iPhone: the server's digest for the next week, scheduled as
/// local notifications at your digest time and redone every time the app refreshes.
enum DigestScheduler {
    static let key = "digest.thisPhone"
    static var on: Bool {
        get { AppGroup.defaults.bool(forKey: key) }
        set { AppGroup.defaults.set(newValue, forKey: key) }
    }

    struct Upcoming: Decodable {
        struct Device: Decodable, Identifiable { let id: String; var label: String }
        struct Digest: Decodable { var date: String; var title: String; var body: String }
        var enabled: Bool
        var time: String
        var timezone: String
        var devices: [Device]
        var digests: [Digest]
    }

    static func refresh(_ up: Upcoming? = nil) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("digest-") }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard on else { return }
        var data = up
        if data == nil { data = try? await APIClient.shared?.get("/digest/upcoming", query: ["days": "7"], as: Upcoming.self) }
        guard let data, data.enabled else { return }
        let hm = data.time.split(separator: ":").compactMap { Int($0) }
        let zone = TimeZone(identifier: data.timezone) ?? .current
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        for d in data.digests {
            guard hm.count == 2, let day = Day.date(d.date) else { continue }
            var parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
            parts.hour = hm[0]; parts.minute = hm[1]; parts.timeZone = zone
            guard let when = cal.date(from: parts), when > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = d.title
            content.body = d.body
            content.userInfo = ["path": "/day"]
            content.threadIdentifier = "digest"
            let trigger = UNCalendarNotificationTrigger(dateMatching: cal.dateComponents(in: zone, from: when), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "digest-\(d.date)", content: content, trigger: trigger))
        }
    }

    /// Asks for permission the first time. Returns whether notifications are allowed.
    static func allow() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func showNow(_ d: Upcoming.Digest) async {
        let content = UNMutableNotificationContent()
        content.title = d.title
        content.body = d.body
        content.userInfo = ["path": "/day"]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "digest-test", content: content, trigger: trigger))
    }
}

private struct DigestSettingsPage: View {
    @State private var data: DigestScheduler.Upcoming?
    @State private var phone = DigestScheduler.on
    @State private var msg: (ok: Bool, text: String)?
    @State private var busy = false
    @State private var failed: String?
    /// The server answers the settings but not the week of digests (it's from
    /// before 2026-12-18), so this iPhone can't set up its own notifications yet.
    @State private var oldServer = false

    var body: some View {
        SettingsPage(title: "Morning digest") {
            VStack(alignment: .leading, spacing: 16) {
                Blurb("One notification each morning with what you planned for today, what's due soon, your classes and the next test.")
                if oldServer {
                    Note("Your CourseLoad server needs an update before this \(Device.name) can show the digest. Update it, then come back here. Until then you can still turn the digest on and pick its time for your browsers and the Mac app.", ok: false)
                }
                if let d = data { settings(d) } else if let failed { Note(failed, ok: false) } else { ProgressView() }
                if let msg { Note(msg.text, ok: msg.ok) }
            }
            .card(padding: 20)
        }
        .task { await load() }
    }

    @ViewBuilder private func settings(_ d: DigestScheduler.Upcoming) -> some View {
        SettingToggle(label: "Send me a morning digest", isOn: Binding(get: { d.enabled }, set: { v in Task { await save(["enabled": v]) } }))
        if d.enabled {
            HStack {
                Text("At").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Spacer()
                DatePicker("Digest time", selection: Binding(get: { time(d.time) }, set: { v in Task { await save(["time": hhmm(v)]) } }),
                           displayedComponents: .hourAndMinute)
                    .labelsHidden()
            }
        }
        if let first = d.digests.first {
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("Today it would say")
                HStack(alignment: .top, spacing: 12) {
                    AppMark(size: 40, tile: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(first.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(first.body).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Where it shows up")
            VStack(spacing: 0) {
                Toggle(isOn: Binding(get: { phone }, set: { v in Task { await setPhone(v) } })) {
                    Label("This \(Device.name)", systemImage: Device.symbol).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                }
                .tint(Theme.accent).padding(.horizontal, 12).frame(minHeight: 52)
                .disabled(oldServer)
                ForEach(d.devices) { dev in
                    Divider().overlay(Theme.line)
                    HStack {
                        Label(dev.label, systemImage: "globe").font(.subheadline).foregroundStyle(Theme.ink)
                        Spacer()
                        Button { Task { await remove(dev) } } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
                            .foregroundStyle(Theme.ink.opacity(0.55))
                            .accessibilityLabel("Stop sending to \(dev.label)")
                    }
                    .padding(.leading, 12).padding(.trailing, 4)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            Text("On this \(Device.name) the next week's digests are set up whenever the app refreshes, so they're as current as the last time you opened it. Browsers and the Mac app are turned on from the website.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
        }
        HStack {
            Button { Task { await test() } } label: {
                HStack(spacing: 6) { if busy { ProgressView() } else { Image(systemName: "paperplane") }; Text("Send a test now") }
            }
            .buttonStyle(.ghost)
            .disabled(busy)
            Spacer()
        }
        Text("Times are in \(d.timezone.replacingOccurrences(of: "_", with: " ")).").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
    }

    private func time(_ s: String) -> Date {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 7, minute: p.count > 1 ? p[1] : 30, second: 0, of: Date()) ?? Date()
    }

    private func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 7, c.minute ?? 30)
    }

    private struct OlderSettings: Decodable {
        var enabled: Bool
        var time: String
        var timezone: String
        var devices: [DigestScheduler.Upcoming.Device]
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        do {
            data = try await api.get("/digest/upcoming", query: ["days": "7"], as: DigestScheduler.Upcoming.self)
            oldServer = false
            failed = nil
        } catch APIError.http(let code, _) where code == 404 || code == 405 {
            // An older server: it has the settings, just not the digests for this iPhone.
            do {
                let s = try await api.get("/digest/settings", as: OlderSettings.self)
                data = .init(enabled: s.enabled, time: s.time, timezone: s.timezone, devices: s.devices, digests: [])
                oldServer = true
                failed = nil
            } catch {
                failed = "Couldn't load the digest settings: " + ((error as? LocalizedError)?.errorDescription ?? "unknown error")
            }
        } catch {
            failed = "Couldn't load the digest settings: " + ((error as? LocalizedError)?.errorDescription ?? "unknown error")
        }
    }

    private func save(_ patch: [String: Any]) async {
        guard let api = APIClient.shared else { return }
        do {
            try await api.ok("PUT", "/digest/settings", json: patch)
            await load()
            await DigestScheduler.refresh(data)
        } catch { msg = (false, errorText(error)) }
    }

    private func setPhone(_ on: Bool) async {
        let allowed = on ? await DigestScheduler.allow() : true
        if !allowed {
            msg = (false, "Notifications are off for CourseLoad. Turn them on in the Settings app under Notifications, then try again.")
            return
        }
        phone = on
        DigestScheduler.on = on
        await DigestScheduler.refresh(data)
        msg = on ? (true, "This \(Device.name) will get the digest. Send a test to see it.") : nil
    }

    private func remove(_ d: DigestScheduler.Upcoming.Device) async {
        _ = try? await APIClient.shared?.ok("DELETE", "/push/subscriptions/\(d.id)")
        await load()
    }

    private func test() async {
        guard let api = APIClient.shared else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await api.ok("POST", "/digest/test")
            var shown = (r.dict["sent"] as? Int) ?? 0
            if phone, let first = data?.digests.first {
                await DigestScheduler.showNow(first)
                shown += 1
            }
            msg = shown > 0 ? (true, "Sent to \(shown) device\(shown == 1 ? "" : "s").")
                : (false, "No devices get the digest yet. Turn it on for this \(Device.name) first.")
        } catch { msg = (false, errorText(error)) }
    }
}

// MARK: appearance

private struct AppearanceSettingsPage: View {
    @ObservedObject private var appearance = Appearance.shared
    @AppStorage("week.showSunday", store: AppGroup.defaults) private var showSunday = false
    @AppStorage("home.showUpcomingTests", store: AppGroup.defaults) private var showTests = true

    var body: some View {
        SettingsPage(title: "Appearance") {
            StyleCard()
            if #available(iOS 26.0, *), PaletteStore.isGlass { LookOptions().padding(.vertical, 20).card(padding: 0) } else { classicLooks }

            VStack(alignment: .leading, spacing: 4) {
                CardTitle(text: "Planner", symbol: "calendar")
                SettingToggle(label: "Show Sunday in the planner", hint: "Off: the week runs Monday to Saturday, and study plans skip Sundays.", isOn: $showSunday)
                Divider().overlay(Theme.line)
                SettingToggle(label: PaletteStore.isGlass ? "Tests coming up on Today" : "Upcoming tests on Home", hint: "Countdowns and study progress for exams and quizzes in the next 14 days.", isOn: $showTests)
            }
            .card(padding: 20)
        }
    }

    @ViewBuilder private var classicLooks: some View {
            VStack(alignment: .leading, spacing: 14) {
                CardTitle(text: "Colors", symbol: "paintpalette")
                PillSegmented(selection: $appearance.mode, options: PaletteStore.Mode.allCases.map { ($0, $0.label) })
                FieldLabel("Light palette")
                grid(PaletteStore.lightChoices, selected: $appearance.lightId)
                FieldLabel("Dark palette")
                grid(PaletteStore.darkChoices, selected: $appearance.darkId)
                Text("Palettes you make on the website show up here too, and widgets use the same colors.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            }
            .card(padding: 20)

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Heading font", symbol: "textformat")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(DisplayFont.allCases) { f in
                        choice(appearance.font == f) {
                            appearance.font = f
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.label).font(f.font(20, relativeTo: .title3)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(f.note).font(.caption).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                    }
                }
            }
            .card(padding: 20)
    }

    private func grid(_ list: [Palette], selected: Binding<String>) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(list) { p in
                choice(selected.wrappedValue == p.id) {
                    selected.wrappedValue = p.id
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: -7) {
                            ForEach([p.colors.paper, p.colors.accent, p.colors.bloom, p.colors.ink], id: \.self) { c in
                                Circle().fill(Color(hex: c)).frame(width: 22, height: 22)
                                    .overlay(Circle().strokeBorder(Theme.surface, lineWidth: 2))
                            }
                        }
                        Text(p.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                }
                .accessibilityLabel(p.name)
            }
        }
    }

    private func choice<L: View>(_ active: Bool, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(active ? Theme.accent.opacity(0.1) : Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(active ? Theme.accent : Theme.line, lineWidth: active ? 2 : 1))
                .overlay(alignment: .topTrailing) {
                    if active {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Theme.accentInk)
                            .frame(width: 20, height: 20).background(Theme.accent, in: Circle()).padding(8)
                    }
                }
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: templates

/// Starting points that aren't saved yet (STARTER_TEMPLATES in lib/templates.js).
private let starterTemplates: [(name: String, type: String, lead: Int, steps: [String])] = [
    ("Lab report", "project", 1, ["Read the lab handout", "Collect and organize data", "Draft methods and results", "Write the discussion", "Proofread and submit"]),
    ("Essay", "project", 2, ["Pick a topic and thesis", "Gather sources", "Outline", "Write a first draft", "Revise", "Check citations and submit"]),
    ("Problem set", "homework", 0, ["Read through every problem", "Do the ones you know", "Get help on the hard ones", "Write up and double-check"]),
    ("Presentation", "project", 1, ["Outline the talk", "Build the slides", "Write speaker notes", "Practice out loud twice"]),
    ("Reading response", "reading", 0, ["Do the reading", "Note two quotes", "Write the response"]),
]

private struct TemplatesSettingsPage: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) private var scheme
    @State private var editing: TemplateDraft?

    var body: some View {
        let unused = starterTemplates.filter { s in !store.templates.contains { $0.name.lowercased() == s.name.lowercased() } }
        SettingsPage(title: "Templates") {
            VStack(alignment: .leading, spacing: 12) {
                Blurb("Save a setup you use a lot, like a lab report with its usual steps. Pick it at the top of the new-assignment form.")
                Button { editing = TemplateDraft() } label: { Label("New template", systemImage: "plus") }.buttonStyle(.ghost(fullWidth: true))
                ForEach(store.templates) { t in
                    let kind = AssignmentKind(t.type)
                    Button { editing = TemplateDraft(t) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: kind.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(kind.tint(scheme))
                                .frame(width: 36, height: 36).background(kind.tint(scheme).opacity(0.14), in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(kind.label + ((t.subtasks ?? []).isEmpty ? "" : " · \(t.subtasks!.count) steps"))
                                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.3))
                        }
                        .padding(12).frame(minHeight: 60)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                }
                if !unused.isEmpty {
                    FieldLabel(store.templates.isEmpty ? "Start with one of these" : "More ideas").padding(.top, 4)
                    FlowRow(spacing: 8, lineSpacing: 8) {
                        ForEach(unused, id: \.name) { s in
                            Button {
                                editing = TemplateDraft(name: s.name, type: s.type, lead: s.lead, steps: s.steps)
                            } label: {
                                Label(s.name, systemImage: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7))
                                    .padding(.horizontal, 14).frame(minHeight: 40)
                                    .modifier(IdeaShape())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .card(padding: 20)
        }
        .sheet(item: $editing) { TemplateSheet(draft: $0) }
    }
}

struct TemplateDraft: Identifiable {
    var id = UUID().uuidString
    var templateId: String?
    var name = ""
    var type = "homework"
    var title = ""
    var points = ""
    var dueTime: Date?
    var lead = 0
    var notes = ""
    var steps: [String] = []

    init() {}
    init(name: String, type: String, lead: Int, steps: [String]) {
        self.name = name; self.type = type; self.lead = lead; self.steps = steps
    }
    init(_ t: AssignmentTemplate) {
        templateId = t.id
        name = t.name
        type = t.type ?? "homework"
        title = t.title ?? ""
        points = t.points ?? ""
        lead = t.lead_days ?? 0
        notes = t.description ?? ""
        steps = (t.subtasks ?? []).map(\.title)
        if let s = t.due_time, !s.isEmpty {
            let p = s.split(separator: ":").compactMap { Int($0) }
            dueTime = Calendar.current.date(bySettingHour: p.first ?? 23, minute: p.count > 1 ? p[1] : 59, second: 0, of: Date())
        }
    }
}

private struct TemplateSheet: View {
    @State var draft: TemplateDraft
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var newStep = ""
    @State private var saving = false
    @State private var deleting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    InputField(label: "Template name", text: $draft.name, prompt: "Lab report")
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Type")
                        Picker("Type", selection: $draft.type) {
                            ForEach(AssignmentKind.allCases) { k in Label(k.label, systemImage: k.symbol).tag(k.rawValue) }
                        }
                        .pickerStyle(.menu).tint(Theme.ink)
                    }
                    InputField(label: "Assignment title (optional)", text: $draft.title, prompt: "Leave empty to use the template name")
                    HStack {
                        FieldLabel("Due time")
                        Spacer()
                        if let t = draft.dueTime {
                            DatePicker("Due time", selection: Binding(get: { t }, set: { draft.dueTime = $0 }), displayedComponents: .hourAndMinute)
                                .labelsHidden()
                            Button { draft.dueTime = nil } label: { Image(systemName: "xmark.circle.fill") }
                                .foregroundStyle(Theme.ink.opacity(0.35)).accessibilityLabel("No due time")
                        } else {
                            Button("Set") { draft.dueTime = Calendar.current.date(bySettingHour: 23, minute: 59, second: 0, of: Date()) }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                    }
                    InputField(label: "Points", text: $draft.points, prompt: "100")
                    Stepper(value: $draft.lead, in: 0...60) {
                        VStack(alignment: .leading, spacing: 2) {
                            FieldLabel("Plan to finish")
                            Text(draft.lead == 0 ? "On the due date" : "\(draft.lead) day\(draft.lead == 1 ? "" : "s") early")
                                .font(.subheadline).foregroundStyle(Theme.ink)
                        }
                    }
                    InputField(label: "Notes", text: $draft.notes, prompt: "Rubric reminders, where to submit…", axis: .vertical)
                    steps
                    if draft.templateId != nil {
                        Button { deleting = true } label: { Label("Delete template", systemImage: "trash") }
                            .buttonStyle(.danger(fullWidth: true))
                            .padding(.top, 8)
                    }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle(draft.templateId == nil ? "New template" : "Edit template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(saving || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Delete \(draft.name)?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task {
                        if let id = draft.templateId { await store.deleteTemplate(id) }
                        dismiss()
                    }
                }
            } message: { Text("Assignments made from it keep their steps.") }
        }
        .presentationBackground(Theme.surface)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel("Subtasks")
            Text("The usual steps. Each new assignment made from this template starts with them.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
            ForEach(draft.steps.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    Text("\(i + 1)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.5)).frame(width: 20)
                    TextField("Step", text: Binding(get: { draft.steps.indices.contains(i) ? draft.steps[i] : "" },
                                                    set: { if draft.steps.indices.contains(i) { draft.steps[i] = $0 } }))
                        .font(.subheadline)
                    Button { draft.steps.swapAt(i, i - 1) } label: { Image(systemName: "chevron.up").frame(width: 34, height: 40) }
                        .disabled(i == 0).accessibilityLabel("Move up")
                    Button { draft.steps.swapAt(i, i + 1) } label: { Image(systemName: "chevron.down").frame(width: 34, height: 40) }
                        .disabled(i == draft.steps.count - 1).accessibilityLabel("Move down")
                    Button { draft.steps.remove(at: i) } label: { Image(systemName: "xmark").frame(width: 34, height: 40) }
                        .accessibilityLabel("Remove step \(i + 1)")
                }
                .foregroundStyle(Theme.ink.opacity(0.6))
                .padding(.horizontal, 8)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            }
            HStack(spacing: 8) {
                TextField("", text: $newStep, prompt: Text("Add a step").foregroundStyle(Theme.ink.opacity(0.35)))
                    .font(.subheadline)
                    .submitLabel(.done)
                    .onSubmit(addStep)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                Button(action: addStep) { Image(systemName: "plus").frame(width: 44, height: 44) }
                    .buttonStyle(.ghost).accessibilityLabel("Add step")
                    .disabled(newStep.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addStep() {
        let s = newStep.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        draft.steps.append(s)
        newStep = ""
    }

    private func save() async {
        saving = true
        defer { saving = false }
        let pending = newStep.trimmingCharacters(in: .whitespaces)
        var steps = draft.steps.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !pending.isEmpty { steps.append(pending) }
        var due = ""
        if let t = draft.dueTime {
            let c = Calendar.current.dateComponents([.hour, .minute], from: t)
            due = String(format: "%02d:%02d", c.hour ?? 23, c.minute ?? 59)
        }
        let body: [String: Any] = [
            "name": draft.name.trimmingCharacters(in: .whitespaces), "title": draft.title.trimmingCharacters(in: .whitespaces),
            "type": draft.type, "points": draft.points, "due_time": due, "lead_days": draft.lead,
            "description": draft.notes, "subtasks": steps.map { ["title": $0] },
        ]
        if await store.saveTemplate(id: draft.templateId, body) != nil { dismiss() }
    }
}

// MARK: recording and storage

private struct RecordingSettingsPage: View {
    @AppStorage("startInDarkRoom", store: AppGroup.defaults) private var darkRoom = false
    @AppStorage("allowCellular", store: AppGroup.defaults) private var cellular = true
    @AppStorage("uploadDuringClass", store: AppGroup.defaults) private var duringClass = true
    @State private var rows: [StorageRow]?
    @State private var confirming: StorageRow?
    @State private var msg: (ok: Bool, text: String)?
    @State private var downloading: String?
    @State private var shareFile: SharedFile?

    struct StorageRow: Decodable, Identifiable {
        var term: String
        var bytes: Int64
        var parts: Int
        var deleted_parts: Int?
        var id: String { term }
    }

    var body: some View {
        SettingsPage(title: "Recording") {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(text: "On this \(Device.name)", symbol: "mic")
                SettingToggle(label: "Start in dark-room mode", hint: "The screen goes dark while recording, to save battery.", isOn: $darkRoom)
                Divider().overlay(Theme.line)
                SettingToggle(label: "Upload while recording", hint: nil, isOn: $duringClass)
                Divider().overlay(Theme.line)
                SettingToggle(label: "Use cellular data for uploads", hint: nil, isOn: $cellular)
                Text("Audio is always saved on the \(Device.name) first, so a lecture is never lost to a bad connection. Turning off uploads while recording saves a little battery; it all goes up after you stop. Photos are only sent after class, when you add them.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).padding(.top, 6)
            }
            .card(padding: 20)

            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Recording storage", symbol: "externaldrive")
                let total = (rows ?? []).reduce(Int64(0)) { $0 + $1.bytes }
                Blurb("Audio is kept on your server for the semester. At the end, download a term's audio for your backup, then delete it here. Transcripts and summaries stay." + ((rows ?? []).isEmpty ? "" : " Using \(bytes(total)) in total."))
                if let rows {
                    if rows.isEmpty { Blurb("No recordings yet.") }
                    ForEach(rows) { r in storageRow(r) }
                } else {
                    ProgressView()
                }
                if let msg { Note(msg.text, ok: msg.ok) }
            }
            .card(padding: 20)

            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Action button and Siri", symbol: "button.horizontal.top.press")
                Text("Settings > Action Button, swipe to **Controls**, and pick **CourseLoad: Record lecture**. Press it to start recording the class meeting now; press again while recording to mark an important moment. Stop from the Live Activity or the app.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.75))
                Text("The same control works in Control Center and on the Lock Screen. Siri: \"Record lecture in CourseLoad\", \"Mark important in CourseLoad\", \"What's due in CourseLoad\".")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                Text("Widgets: touch and hold your Home Screen or Lock Screen, tap Edit > Add Widget, and choose **CourseLoad · Due Soon**.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            }
            .card(padding: 20)
        }
        .task { await load() }
        .sheet(item: $shareFile) { ActivitySheet(items: [$0.url]) }
        .confirmationDialog("Delete all \(confirming?.term ?? "") audio?", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { r in
            Button("Delete audio", role: .destructive) { Task { await remove(r) } }
        } message: { _ in Text("This can't be undone. Transcripts and summaries are kept.") }
    }

    private func storageRow(_ r: StorageRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(r.term).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Text("\(bytes(r.bytes)) · \(r.parts) audio file\(r.parts == 1 ? "" : "s")" + ((r.deleted_parts ?? 0) > 0 ? " · \(r.deleted_parts!) already deleted" : ""))
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            HStack(spacing: 8) {
                Button { Task { await download(r) } } label: {
                    HStack(spacing: 6) {
                        if downloading == r.term { ProgressView() } else { Image(systemName: "arrow.down.circle") }
                        Text("Download")
                    }
                    .lineLimit(1)
                }
                .buttonStyle(.ghost(fullWidth: true))
                .disabled(r.parts == 0 || downloading != nil)
                Button { confirming = r } label: { Label("Audio", systemImage: "trash").lineLimit(1) }
                    .accessibilityLabel("Delete audio from \(r.term)")
                    .buttonStyle(.danger(fullWidth: true))
                    .disabled(r.parts == 0)
            }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
    }

    private func load() async {
        rows = (try? await APIClient.shared?.get("/recordings/storage", as: [StorageRow].self)) ?? rows ?? []
    }

    private func download(_ r: StorageRow) async {
        guard let api = APIClient.shared else { return }
        downloading = r.term
        defer { downloading = nil }
        do {
            let res = try await api.ok("GET", "/recordings/storage/audio.zip", query: ["term": r.term])
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(r.term) audio.zip".replacingOccurrences(of: "/", with: "-"))
            try res.data.write(to: url)
            shareFile = SharedFile(url: url)
        } catch { msg = (false, errorText(error)) }
    }

    private func remove(_ r: StorageRow) async {
        guard let api = APIClient.shared else { return }
        do {
            let res = try await api.ok("DELETE", "/recordings/storage/audio", query: ["term": r.term])
            let n = res.dict["deleted"] as? Int ?? 0
            let freed = (res.dict["bytes"] as? NSNumber)?.int64Value ?? 0
            msg = (true, "Deleted \(n) audio file\(n == 1 ? "" : "s") from \(r.term) and freed \(bytes(freed)). Transcripts and summaries are kept.")
            await load()
        } catch { msg = (false, errorText(error)) }
    }
}

// MARK: Claude

private struct ClaudeFullSettings: Decodable {
    var has_key: Bool
    var shared_key_from: String?
    var ownKey: Bool { has_key && (shared_key_from ?? "").isEmpty }
    var key_hint: String
    var summary_instructions: String
    var default_instructions: String
    var credit_warn_below: Double
    var model: String
    var mode: String
}

private struct NewModels: Decodable {
    struct Item: Decodable { var id: String; var name: String }
    var models: [Item]
}

private struct ClaudeUsage: Decodable {
    struct Job: Decodable, Identifiable {
        let id: String
        var recording_title: String?
        var kind: String?
        var model: String?
        var mode: String?
        var status: String
        var created_at: String
        var input_tokens: Int?
        var output_tokens: Int?
        var cost_usd: Double?
    }
    struct TopUp: Decodable, Identifiable { let id: String; var amount_usd: Double; var date: String }
    struct Person: Decodable { var name: String; var spent_usd: Double; var requests: Int }
    var shared_key_from: String?
    var family: [Person]?
    var sharing: Bool { !(shared_key_from ?? "").isEmpty }
    struct Month: Decodable { var month: String; var cost_usd: Double; var summaries: Int }
    var jobs: [Job]
    var topups: [TopUp]
    var spent_usd: Double
    var added_usd: Double
    var remaining_usd: Double?
    var warn_below: Double
    var low: Bool
    var average_cost_usd: Double?
    var input_tokens: Int
    var output_tokens: Int
    var by_month: [Month]
}

private struct ClaudeSettingsPage: View {
    @EnvironmentObject var store: Store
    @State private var s: ClaudeFullSettings?
    @State private var catalog: ClaudeSettings?
    @State private var usage: ClaudeUsage?
    @State private var newModels: [NewModels.Item] = []
    @State private var key = ""
    @State private var instructions = ""
    @State private var msg: (ok: Bool, text: String)?
    @State private var classEditing: ClassInfo?
    @State private var amount = ""
    @State private var topUpDate = Date()
    @State private var warn = ""

    var body: some View {
        SettingsPage(title: "Claude") {
            if let s {
                keyCard(s)
                modelCard(s)
                instructionsCard(s)
                classCard(s)
                if let usage { usageCard(usage) }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            }
        }
        .task { await load() }
        .sheet(item: $classEditing) { c in
            MarkdownEditSheet(title: "\(c.name) instructions", text: c.summary_instructions?.isEmpty == false ? c.summary_instructions! : (s.map { $0.summary_instructions.isEmpty ? $0.default_instructions : $0.summary_instructions } ?? "")) { text in
                var copy = c
                let base = s.map { $0.summary_instructions.isEmpty ? $0.default_instructions : $0.summary_instructions } ?? ""
                copy.summary_instructions = text.trimmingCharacters(in: .whitespacesAndNewlines) == base.trimmingCharacters(in: .whitespacesAndNewlines) ? "" : text
                return await store.updateClass(copy)
            }
        }
    }

    private func keyCard(_ s: ClaudeFullSettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Anthropic API key", symbol: "key")
            if let from = s.shared_key_from, !from.isEmpty {
                Text("You're using \(from)'s key, so your summaries are billed to \(from). There's nothing to set up. To pay for your own instead, save a key here.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            Blurb("\(s.ownKey || !s.has_key ? "Summaries" : "With a key of your own, summaries") and study guides are billed to your own Anthropic account. Make a key at console.anthropic.com. It's stored on your CourseLoad server and never shown again.")
            if s.ownKey {
                Text("Key saved, ending in \(s.key_hint.replacingOccurrences(of: "…", with: "")).").font(.subheadline).foregroundStyle(Theme.ink)
            }
            SecureField("", text: $key, prompt: Text("sk-ant-…").foregroundStyle(Theme.ink.opacity(0.35)))
                .font(.subheadline.monospaced())
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
            HStack(spacing: 8) {
                Button(s.ownKey ? "Replace key" : "Save key") { Task { await put(["api_key": key.trimmingCharacters(in: .whitespaces)], done: "Key saved.") ; key = "" } }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                if s.ownKey {
                    Button("Remove") { Task { await put(["api_key": ""], done: "Key removed.") } }
                        .buttonStyle(.ghost(fullWidth: true))
                }
            }
            if let msg { Note(msg.text, ok: msg.ok) }
            Link(destination: URL(string: "https://console.anthropic.com/settings/keys")!) {
                Label("Open the Anthropic Console", systemImage: "arrow.up.right").font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Theme.accent)
        }
        .card(padding: 20)
    }

    private func modelCard(_ s: ClaudeFullSettings) -> some View {
        let done = (usage?.jobs ?? []).filter { $0.status == "done" && $0.kind == "summary" && ($0.input_tokens ?? 0) > 0 }
        let tin = done.isEmpty ? 28000 : done.reduce(0) { $0 + ($1.input_tokens ?? 0) } / done.count
        let tout = done.isEmpty ? 5000 : done.reduce(0) { $0 + ($1.output_tokens ?? 0) } / done.count
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Model and speed", symbol: "cpu")
            Blurb("The default for the Summarize button. You can still pick another for any one lecture. Batch is half price and usually takes a few minutes; Standard is full price and done in about a minute.")
            if let c = catalog {
                ForEach(c.modes) { md in
                    FieldLabel(md.name)
                    VStack(spacing: 0) {
                        ForEach(Array(c.models.enumerated()), id: \.element.id) { i, m in
                            if i > 0 { Divider().overlay(Theme.line) }
                            let on = s.model == m.id && s.mode == md.id
                            Button { Task { await put(["summary_model": m.id, "summary_mode": md.id], done: nil) } } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: on ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(on ? Theme.accent : Theme.ink.opacity(0.35))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(m.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        if let b = m.blurb { Text(b).font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(2) }
                                    }
                                    Spacer(minLength: 4)
                                    Text(ClaudeSettings.money(ClaudeSettings.cost(m, mode: md.id, tokensIn: tin, tokensOut: tout)))
                                        .font(.subheadline).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.7))
                                }
                                .padding(.horizontal, 12).frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                }
                Text(done.isEmpty ? "Prices per lecture, for a typical 50-minute lecture (about 28k tokens in, 5k out). Longer lectures cost more."
                     : "Prices per lecture, from your average so far (about \(tin / 1000)k tokens in, \(tout / 1000)k out).")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                if !newModels.isEmpty {
                    let it = newModels.count > 1 ? "them" : "it"
                    Text("Anthropic has released \(newModels.map(\.name).joined(separator: " and ")). This version of CourseLoad can't use \(it) yet, so nothing changes until an update adds \(it).")
                        .font(.footnote).foregroundStyle(Theme.ink.opacity(0.8))
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .card(padding: 20)
    }

    private func instructionsCard(_ s: ClaudeFullSettings) -> some View {
        let isDefault = instructions.trimmingCharacters(in: .whitespacesAndNewlines) == s.default_instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Default summary instructions", symbol: "sparkles")
            Blurb("What Claude is asked to write for every lecture, unless the class has its own (below). Times like [12:34] in a summary play the lecture from there.")
            TextEditor(text: $instructions)
                .font(.footnote.monospaced())
                .scrollContentBackground(.hidden)
                .frame(minHeight: 200)
                .padding(8)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            HStack(spacing: 8) {
                Button("Save") { Task { await put(["summary_instructions": instructions], done: "Instructions saved.") } }
                    .buttonStyle(.primary(fullWidth: true))
                if !isDefault {
                    Button("Reset to default") { Task { await put(["summary_instructions": ""], done: "Back to the default.") } }
                        .buttonStyle(.ghost(fullWidth: true))
                }
            }
        }
        .card(padding: 20)
    }

    @ViewBuilder private func classCard(_ s: ClaudeFullSettings) -> some View {
        let classes = store.visibleClasses
        if !classes.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle(text: "Instructions for each class", symbol: "book")
                Blurb("Give a class its own instructions, like \"list every reaction mechanism\" for Chemistry. Classes without their own use your default.")
                VStack(spacing: 0) {
                    ForEach(Array(classes.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Divider().overlay(Theme.line) }
                        let own = !(c.summary_instructions ?? "").isEmpty
                        Button { classEditing = c } label: {
                            HStack(spacing: 10) {
                                Circle().fill(Color(hex: c.color)).frame(width: 12, height: 12)
                                Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(own ? "Own instructions" : "Uses default").font(.caption.weight(own ? .semibold : .regular))
                                    .foregroundStyle(own ? Theme.accent : Theme.ink.opacity(0.45))
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.3))
                            }
                            .padding(.horizontal, 12).frame(minHeight: 50)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            }
            .card(padding: 20)
        }
    }

    private func usageCard(_ u: ClaudeUsage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(text: "Usage and credit", symbol: "creditcard")
            if u.low {
                Label("Credit is below \(ClaudeSettings.money(u.warn_below)). Add more in the Anthropic Console, then record it here.", systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(Theme.danger)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            let left = u.remaining_usd.flatMap { r in u.average_cost_usd.flatMap { $0 > 0 ? Int(r / $0) : nil } }
            if u.sharing { stat("Paid for by", u.shared_key_from ?? "", "With their key") } else {
            stat("Credit left (estimate)", u.remaining_usd.map { ClaudeSettings.money($0) } ?? "—",
                 u.remaining_usd == nil ? "Add your top-ups below" : left.map { "About \($0) more summaries" } ?? "of \(ClaudeSettings.money(u.added_usd)) added")
            }
            if let r = u.remaining_usd, u.added_usd > 0, !u.sharing {
                GeometryReader { g in
                    Capsule().fill(Theme.wash).overlay(alignment: .leading) {
                        Capsule().fill(u.low ? Theme.danger : Theme.accent).frame(width: g.size.width * max(0, min(1, r / u.added_usd)))
                    }
                }
                .frame(height: 10)
                .accessibilityHidden(true)
            }
            stat("Spent", ClaudeSettings.money(u.spent_usd), "\(u.jobs.filter { $0.status == "done" }.count) requests")
            stat("Tokens", tokens(u.input_tokens + u.output_tokens), "\(tokens(u.input_tokens)) in · \(tokens(u.output_tokens)) out")
            if let family = u.family, !family.isEmpty {
                Blurb("Includes " + family.map { "\($0.name): \(ClaudeSettings.money($0.spent_usd)) for \($0.requests) \($0.requests == 1 ? "request" : "requests")" }.joined(separator: ", ") + ".")
            }
            if !u.by_month.isEmpty {
                FieldLabel("Cost by month")
                ForEach(u.by_month, id: \.month) { m in
                    HStack {
                        Text(Day.format(m.month + "-01", "MMMMyyyy")).font(.subheadline).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(m.summaries) · \(ClaudeSettings.money(m.cost_usd))").font(.subheadline).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.7))
                    }
                }
            }
            if !u.jobs.isEmpty {
                FieldLabel("Recent requests")
                ForEach(u.jobs.prefix(10)) { j in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(j.recording_title ?? "Recording").font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1)
                            Text("\(Day.format(String(j.created_at.prefix(10)), "MMMd")) · \(tokens(j.input_tokens ?? 0)) / \(tokens(j.output_tokens ?? 0))"
                                 + (j.status == "done" ? "" : j.status == "queued" ? " · in progress" : " · failed"))
                                .font(.caption).foregroundStyle(j.status == "failed" ? Theme.danger : Theme.ink.opacity(0.5))
                        }
                        Spacer()
                        Text(j.status == "queued" ? "…" : ClaudeSettings.money(j.cost_usd ?? 0)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.ink)
                    }
                }
            }
            if !u.sharing { creditAdded(u) }
        }
        .card(padding: 20)
    }

    private func creditAdded(_ u: ClaudeUsage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider().overlay(Theme.line)
            FieldLabel("Credit you've added")
            ForEach(u.topups) { t in
                HStack {
                    Text("\(ClaudeSettings.money(t.amount_usd)) on \(Day.format(t.date, "MMMd"))").font(.subheadline).foregroundStyle(Theme.ink)
                    Spacer()
                    Button { Task { _ = try? await APIClient.shared?.ok("DELETE", "/claude/topups/\(t.id)"); await load() } } label: {
                        Image(systemName: "trash").frame(width: 44, height: 40)
                    }
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .accessibilityLabel("Remove this top-up")
                }
            }
            HStack(spacing: 8) {
                TextField("", text: $amount, prompt: Text("Amount ($)").foregroundStyle(Theme.ink.opacity(0.35)))
                    .keyboardType(.decimalPad)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                DatePicker("Date", selection: $topUpDate, displayedComponents: .date).labelsHidden()
                Button("Add") { Task { await addTopUp() } }
                    .buttonStyle(.ghost)
                    .disabled((Double(amount) ?? 0) <= 0)
            }
            HStack(spacing: 8) {
                Text("Warn me below $").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.7))
                TextField("", text: $warn).keyboardType(.decimalPad).frame(width: 60)
                    .padding(.horizontal, 10).frame(minHeight: 40)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
                Button("Save") { Task { if let n = Double(warn), n >= 0 { await put(["credit_warn_below": n], done: nil) } } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            Text("Anthropic doesn't share your balance with apps, so this is the top-ups you've entered minus what CourseLoad has spent.")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
        }
    }

    private func stat(_ label: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.caption.weight(.semibold)).tracking(0.4).foregroundStyle(Theme.ink.opacity(0.5))
            Text(value).displayFont(24, relativeTo: .title2).foregroundStyle(Theme.ink)
            Text(sub).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
        }
        .accessibilityElement(children: .combine)
    }

    private func tokens(_ n: Int) -> String {
        n >= 1_000_000 ? String(format: "%.1fM", Double(n) / 1_000_000) : n >= 1000 ? "\(n / 1000)k" : "\(n)"
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        if let r = try? await api.get("/claude/settings", as: ClaudeFullSettings.self) {
            s = r
            instructions = r.summary_instructions.isEmpty ? r.default_instructions : r.summary_instructions
            if warn.isEmpty { warn = String(format: "%g", r.credit_warn_below) }
        }
        catalog = try? await api.get("/claude/settings", as: ClaudeSettings.self)
        usage = try? await api.get("/claude/usage", as: ClaudeUsage.self)
        if s?.has_key == true { newModels = (try? await api.get("/claude/new-models", as: NewModels.self))?.models ?? [] }
    }

    private func put(_ body: [String: Any], done: String?) async {
        guard let api = APIClient.shared else { return }
        do {
            try await api.ok("PUT", "/claude/settings", json: body)
            if let done { msg = (true, done) }
            await load()
        } catch { msg = (false, errorText(error)) }
    }

    private func addTopUp() async {
        guard let n = Double(amount), n > 0, let api = APIClient.shared else { return }
        do {
            try await api.ok("POST", "/claude/topups", json: ["amount_usd": n, "date": Day.string(topUpDate)])
            amount = ""
            await load()
        } catch { msg = (false, errorText(error)) }
    }
}

// MARK: account

private struct AccountSettingsPage: View {
    @EnvironmentObject var model: AppModel
    @State private var current = ""
    @State private var next = ""
    @State private var confirm = ""
    @State private var msg: (ok: Bool, text: String)?
    @State private var busy = false
    @State private var signingOut = false

    var body: some View {
        SettingsPage(title: "Account") {
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "Change password", symbol: "key")
                secure("Current password", $current, .password)
                secure("New password", $next, .newPassword)
                secure("Confirm new password", $confirm, .newPassword)
                if let msg { Note(msg.text, ok: msg.ok) }
                Button(busy ? "Saving…" : "Update password") { Task { await change() } }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(busy || current.isEmpty || next.isEmpty)
            }
            .card(padding: 20)

            Button { signingOut = true } label: { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right") }
                .buttonStyle(.danger(fullWidth: true))
                .confirmationDialog("Sign out of CourseLoad?", isPresented: $signingOut, titleVisibility: .visible) {
                    Button("Sign out", role: .destructive) { model.signOut() }
                } message: {
                    Text("Recordings waiting on this \(Device.name) stay here and upload after you sign in again.")
                }
        }
    }

    private func secure(_ label: String, _ text: Binding<String>, _ type: UITextContentType) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            SecureField(label, text: text)
                .textContentType(type)
                .padding(.horizontal, 14).frame(minHeight: 48)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
        }
    }

    private func change() async {
        msg = nil
        guard next.count >= 8 else { msg = (false, "New password must be at least 8 characters."); return }
        guard next == confirm else { msg = (false, "New passwords don't match."); return }
        guard let api = APIClient.shared else { return }
        busy = true
        defer { busy = false }
        do {
            try await api.ok("POST", "/auth/change-password", json: ["current_password": current, "new_password": next])
            msg = (true, "Password updated.")
            current = ""; next = ""; confirm = ""
        } catch { msg = (false, errorText(error)) }
    }
}

// MARK: server health

private struct ServerHealth: Decodable {
    struct Disk: Decodable {
        struct Part: Decodable { var id: String; var label: String; var bytes: Int64 }
        var total: Int64; var used: Int64; var free: Int64; var percent: Double; var low: Bool; var parts: [Part]
    }
    struct Backup: Decodable { var name: String; var kind: String; var size: Int64; var at: String }
    struct Backups: Decodable { var last: Backup?; var ok: Bool; var recent: [Backup]; var nightly_hour: Int; var keep_nightly: Int }
    struct Tunnel: Decodable { var state: String; var connections: Int?; var via_cloudflare: Bool? }
    struct App: Decodable { var version: String?; var uptime_sec: Double }
    var disk: Disk
    var backups: Backups
    var tunnel: Tunnel
    var app: App
}

private struct ServerHealthPage: View {
    @State private var h: ServerHealth?
    @State private var error: String?
    @State private var ownerOnly = false
    @State private var busy = false

    private static let partColors = ["recordings": "#257de0", "uploads": "#f47230", "database": "#00b894", "backups": "#f2a600", "other": "#a3a3a3"]

    var body: some View {
        SettingsPage(title: "Server health") {
            if ownerOnly {
                Blurb("Only the app's owner can see the server's health.").card(padding: 20)
            } else if let h {
                disk(h.disk)
                backups(h.backups)
                tunnel(h.tunnel)
                Text("CourseLoad \(h.app.version.map { String($0.prefix(7)) } ?? "(local build)") · running for \(uptime(h.app.uptime_sec))")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
            } else if let error {
                Note(error, ok: false)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func status(_ ok: Bool?, _ text: String) -> some View {
        Label(text, systemImage: ok == nil ? "questionmark.circle" : ok! ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ok == nil ? Theme.ink.opacity(0.5) : ok! ? Theme.success : Color(hex: "#C98A00"))
    }

    private func disk(_ d: ServerHealth.Disk) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Disk space", symbol: "internaldrive")
            status(!d.low, "\(bytes(d.free)) free of \(bytes(d.total))")
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(d.parts.filter { $0.bytes > 0 }, id: \.id) { p in
                        Rectangle().fill(Color(hex: Self.partColors[p.id] ?? "#a3a3a3"))
                            .frame(width: max(3, g.size.width * CGFloat(Double(p.bytes) / Double(max(1, d.total)))))
                    }
                    Spacer(minLength: 0)
                }
                .background(Theme.wash)
                .clipShape(Capsule())
            }
            .frame(height: 16)
            .accessibilityElement()
            .accessibilityLabel("\(bytes(d.used)) used of \(bytes(d.total))")
            ForEach(d.parts, id: \.id) { p in legend(Color(hex: Self.partColors[p.id] ?? "#a3a3a3"), p.label, p.bytes) }
            legend(Theme.wash, "Free", d.free)
            if d.low {
                Note("The disk is \(Int(d.percent))% full. Recordings stop uploading when it runs out. Grow the container's root disk in Proxmox, or download and delete last term's audio and photos.", ok: false)
            }
        }
        .card(padding: 20)
    }

    private func legend(_ c: Color, _ label: String, _ n: Int64) -> some View {
        HStack(spacing: 8) {
            Circle().fill(c).frame(width: 10, height: 10).overlay(Circle().strokeBorder(Theme.line))
            Text(label).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.7))
            Spacer()
            Text(bytes(n)).font(.subheadline).monospacedDigit().foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func backups(_ b: ServerHealth.Backups) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Backups", symbol: "externaldrive.badge.timemachine")
            if let last = b.last { status(b.ok, "Last one \(ago(last.at))") } else { status(false, "No backups yet") }
            Blurb((b.nightly_hour >= 0 ? "The database is copied every night after \(b.nightly_hour):00 and the last \(b.keep_nightly) are kept, plus one before each update. " : "Nightly backups are off. ")
                  + "These hold your classes, assignments, notes, transcripts and summaries. Audio and attached files are covered by a Proxmox backup of the whole container.")
            ForEach(b.recent.prefix(4), id: \.name) { r in
                HStack {
                    Text(r.kind).font(.subheadline).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("\(ago(r.at)) · \(bytes(r.size))").font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                }
            }
            Button { Task { await backupNow() } } label: {
                HStack(spacing: 6) { if busy { ProgressView() } else { Image(systemName: "arrow.clockwise.icloud") }; Text("Back up now") }
            }
            .buttonStyle(.ghost(fullWidth: true))
            .disabled(busy)
        }
        .card(padding: 20)
    }

    private func tunnel(_ t: ServerHealth.Tunnel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Cloudflare tunnel", symbol: "cloud")
            switch t.state {
            case "connected":
                status(true, "Connected")
                Blurb("Your web address works: \(t.connections ?? 0) live link\(t.connections == 1 ? "" : "s") to Cloudflare.")
            case "down":
                status(false, "Down")
                Blurb("cloudflared is running but can't reach Cloudflare, so your web address won't load from outside your home network. Check the tunnel in the Cloudflare dashboard.")
            case "off":
                status(nil, "Off")
                Blurb("The tunnel check is turned off.")
            default:
                status(nil, "Can't tell")
                Blurb("The app can't ask the tunnel how it's doing. To turn on this check, run docker compose up -d cloudflared once in the CourseLoad folder on the server.")
            }
        }
        .card(padding: 20)
    }

    private func ago(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter.flexible(iso) else { return "" }
        let mins = Int(Date().timeIntervalSince(d) / 60)
        if mins < 2 { return "just now" }
        if mins < 60 { return "\(mins) minutes ago" }
        let hours = Int((Double(mins) / 60).rounded())
        if hours < 36 { return "\(hours) hour\(hours == 1 ? "" : "s") ago" }
        return "\(Int((Double(hours) / 24).rounded())) days ago"
    }

    private func uptime(_ sec: Double) -> String {
        let s = Int(sec), d = s / 86400, h = (s % 86400) / 3600
        return d > 0 ? "\(d) day\(d == 1 ? "" : "s"), \(h) hr" : h > 0 ? "\(h) hr" : "\(max(1, s / 60)) min"
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        do {
            h = try await api.get("/server/health", as: ServerHealth.self)
            error = nil
        } catch APIError.http(403, _) {
            ownerOnly = true
        } catch {
            self.error = "Couldn't reach the server."
        }
    }

    private func backupNow() async {
        busy = true
        defer { busy = false }
        do {
            try await APIClient.shared?.ok("POST", "/server/backups")
            await load()
        } catch { self.error = errorText(error) }
    }
}

extension ISO8601DateFormatter {
    /// Parses server times with or without fractional seconds or a zone (naive = UTC).
    static func flexible(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        let naive = s.contains("+") || s.hasSuffix("Z") ? s : s + "Z"
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: naive) ?? { f.formatOptions = [.withInternetDateTime]; return f.date(from: naive) }()
    }
}

// MARK: this app

private struct AboutAppPage: View {
    @State private var reminders = InstallExpiry.remindersOn

    var body: some View {
        SettingsPage(title: "This app") {
            AppUpdateCard()
            if let end = InstallExpiry.date {
                VStack(alignment: .leading, spacing: 8) {
                    CardTitle(text: "This install", symbol: "hourglass")
                    HStack {
                        Text("Stops opening").font(.subheadline).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(end.formatted(date: .abbreviated, time: .shortened)).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.7))
                    }
                    SettingToggle(label: "Remind me to reinstall", hint: nil, isOn: Binding(get: { reminders }, set: { on in
                        reminders = on
                        InstallExpiry.remindersOn = on
                        InstallExpiry.schedule()
                    }))
                    Text("Apps installed from Xcode with a free Apple ID stop opening 7 days after Xcode makes their signing files. Pressing Run again doesn't add time by itself. To start another 7 days, run ios/renew-install.sh on the Mac, then plug in and press Run. You'll get a reminder the day before and a couple of hours before. If you use SideStore, which renews by itself, you can turn this off.")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                }
                .card(padding: 20)
            }
            VStack(alignment: .leading, spacing: 10) {
                NavigationLink { DesignGalleryView() } label: { Label("Design gallery", systemImage: "swatchpalette") }
                    .buttonStyle(.ghost(fullWidth: true))
            }
            .card(padding: 20)
            Text("CourseLoad for \(Device.name) \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                .frame(maxWidth: .infinity)
        }
    }
}

/// Shows CourseLoad's own notifications while the app is open, and opens the
/// matching screen in the app when one is tapped (never the website).
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let path = response.notification.request.content.userInfo["path"] as? String ?? "/"
        await MainActor.run {
            if let url = URL(string: path), InAppLinks.open(url) { return }
            AppModel.shared.tab = .home
        }
    }
}

/// Behind a template idea: Classic's dashed pill, or glass.
private struct IdeaShape: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), PaletteStore.isGlass { content.contentShape(Capsule()).glassEffect(.regular.interactive(), in: Capsule()) }
        else { content.overlay(Capsule().strokeBorder(Theme.ink.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))) }
    }
}
