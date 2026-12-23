import SwiftUI

/// Whose Mac transcribes this account's recordings: the family owner's, or your own.
/// Kept on the phone so the wording is right offline too.
enum MacOwner {
    static var name: String {
        get { AppGroup.defaults.string(forKey: "macOwner") ?? "" }
        set { AppGroup.defaults.set(newValue, forKey: "macOwner") }
    }
    static var mac: String { name.isEmpty ? "your Mac" : "\(name)'s Mac" }

    private struct Me: Decodable { var mac_owner: String? }
    static func refresh() async {
        guard let me = try? await APIClient.shared?.get("/auth/me", as: Me.self) else { return }
        name = me.mac_owner ?? ""
    }
}

private struct AccountRequest: Decodable, Identifiable {
    let id: String
    var name: String
    var username: String
    var created_at: String
    var taken: Bool
    var repeated: Bool

    /// The server's times are UTC without saying so.
    var asked: String {
        guard let d = try? Date(String(created_at.prefix(19)) + "Z", strategy: .iso8601) else { return "recently" }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}

private struct FamilyInfo: Decodable {
    struct Member: Decodable, Identifiable { let id: String; var name: String; var username: String; var status: String; var spent_usd: Double }
    struct Membership: Decodable { var id: String; var owner_name: String; var status: String }
    var can_invite: Bool
    var members: [Member]
    var membership: Membership?
}

/// Settings: people asking for an account (the server's owner only) and the family group.
struct PeopleSettingsPage: View {
    @State private var requests: [AccountRequest]?
    @State private var family: FamilyInfo?
    @State private var addToFamily: Set<String> = []
    @State private var username = ""
    @State private var error: String?
    @State private var busy = false
    @State private var removing: FamilyInfo.Member?
    @State private var leaving = false

    var body: some View {
        SettingsPage(title: "Family") {
            if let error { Note(error, ok: false) }
            if let requests { requestsCard(requests) }
            if let family { familyCard(family); SharingSwitches() } else if error == nil { ProgressView().frame(maxWidth: .infinity).padding(40) }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func requestsCard(_ list: [AccountRequest]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Account requests", symbol: "person.badge.plus")
            Blurb(list.isEmpty ? "Nobody is waiting. Anyone can ask from the website's sign-in page, and they show up here for you to approve."
                  : "Approve only people you know. They can't see anything until you do.")
            ForEach(list) { r in
                Divider().overlay(Theme.line)
                VStack(alignment: .leading, spacing: 8) {
                    Text(r.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("@\(r.username) · asked \(r.asked)")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    if r.taken {
                        Note("That username is already in use. Decline this and ask them to pick another.", ok: false)
                    } else {
                        if r.repeated {
                            Note("More than one request has this username. Check with them which is theirs.", ok: false)
                        }
                        SettingToggle(label: "Add to my family", hint: "They use your Claude key, and your Mac transcribes their recordings",
                                      isOn: Binding(get: { addToFamily.contains(r.id) },
                                                    set: { on in if on { addToFamily.insert(r.id) } else { addToFamily.remove(r.id) } }))
                    }
                    HStack(spacing: 8) {
                        if !r.taken {
                            Button("Approve") {
                                Task { await act("POST", "/auth/requests/\(r.id)/approve", ["family": addToFamily.contains(r.id)]) }
                            }
                            .buttonStyle(.primary(fullWidth: true))
                        }
                        Button("Decline") { Task { await act("DELETE", "/auth/requests/\(r.id)") } }
                            .buttonStyle(.ghost(fullWidth: true))
                    }
                    .disabled(busy)
                }
            }
        }
        .card(padding: 20)
    }

    private func familyCard(_ f: FamilyInfo) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Family", symbol: "person.2")
            if f.can_invite {
                Blurb("People here use your Claude key, which they never see, and your Mac transcribes their recordings. Everything else stays private to each of you, except the schedules you choose to share. You see the titles of recordings your Mac is working on.")
            } else if f.membership == nil {
                Blurb("You're not in a family. The owner of this CourseLoad can invite you to share their Claude key and Mac.")
            }
            if let m = f.membership { membership(m) }
            ForEach(f.members) { m in
                Divider().overlay(Theme.line)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text("@\(m.username) · " + (m.status == "invited" ? "invited, hasn't joined yet"
                                                    : "\(ClaudeSettings.money(m.spent_usd)) spent with your key"))
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                    Spacer(minLength: 4)
                    Button(m.status == "invited" ? "Cancel" : "Remove") { removing = m }.buttonStyle(.ghost)
                }
            }
            if f.can_invite {
                Divider().overlay(Theme.line)
                FieldLabel("Invite someone who has an account")
                HStack(spacing: 8) {
                    TextField("", text: $username, prompt: Text("Their username").foregroundStyle(Theme.ink.opacity(0.35)))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(.horizontal, 14).frame(minHeight: 48)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
                    Button("Invite") { Task { if await act("POST", "/family/invite", ["username": username]) { username = "" } } }
                        .buttonStyle(.primary)
                        .disabled(busy || username.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .card(padding: 20)
        .confirmationDialog(removing?.status == "invited" ? "Cancel the invitation to \(removing?.name ?? "")?" : "Remove \(removing?.name ?? "")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { m in
            Button(m.status == "invited" ? "Cancel invitation" : "Remove", role: .destructive) {
                Task { await act("DELETE", "/family/members/\(m.id)") }
            }
            Button("Keep", role: .cancel) {}
        } message: { m in
            if m.status != "invited" { Text("They keep their account, but stop using your Claude key and Mac.") }
        }
    }

    @ViewBuilder private func membership(_ m: FamilyInfo.Membership) -> some View {
        if m.status == "joined" {
            Blurb("You're in \(m.owner_name)'s family. Your Claude requests are billed to \(m.owner_name), and \(m.owner_name)'s Mac transcribes your recordings: it downloads the audio, sends back the transcript and deletes its copy. \(m.owner_name) sees the titles in line and what your requests cost, but can't open your recordings here.")
            Button("Leave family") { leaving = true }
                .buttonStyle(.ghost(fullWidth: true))
                .confirmationDialog("Leave \(m.owner_name)'s family?", isPresented: $leaving, titleVisibility: .visible) {
                    Button("Leave", role: .destructive) { Task { await act("DELETE", "/family/members/\(m.id)") } }
                } message: {
                    Text("You'll need your own Claude key and Mac for new recordings.")
                }
        } else {
            Blurb("\(m.owner_name) invited you to their family. You'd use their Claude key, and their Mac would download and transcribe your recordings. They'd see the titles in line and what your requests cost, but couldn't open your recordings here.")
            HStack(spacing: 8) {
                Button("Join") { Task { await act("POST", "/family/accept") } }.buttonStyle(.primary(fullWidth: true))
                Button("Decline") { Task { await act("DELETE", "/family/members/\(m.id)") } }.buttonStyle(.ghost(fullWidth: true))
            }
            .disabled(busy)
        }
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        do {
            let f = try await api.get("/family", as: FamilyInfo.self)
            // Both before showing either, so the page never settles on half of it.
            let waiting = f.can_invite ? try await api.get("/auth/requests", as: [AccountRequest].self) : nil
            (family, requests) = (f, waiting)
            await Schedules.shared.loadPeople()
        } catch APIError.http(let status, "") where status == 403 || status == 404 { // an older server answers with a web page
            error = "Your server needs an update first. Press Update now in Settings > Server on the website."
        } catch { self.error = errorText(error) }
    }

    @discardableResult
    private func act(_ method: String, _ path: String, _ body: [String: Any]? = nil) async -> Bool {
        guard let api = APIClient.shared else { return false }
        busy = true
        defer { busy = false }
        error = nil
        do {
            try await api.ok(method, path, json: body)
        } catch {
            self.error = errorText(error)
            return false
        }
        await load()
        await MacOwner.refresh()
        return true
    }
}
