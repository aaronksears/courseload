import SwiftUI

struct AccountTab: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var family = Schedules.shared
    @State private var me: Me?
    @State private var info: Family?
    @State private var asked: [Ask]?
    @State private var join: Set<String> = []
    @State private var invite = ""
    @State private var removing: Family.Member?
    @State private var leaving: Family.Membership?
    @State private var password = false
    @State private var out = false
    @State private var busy = false

    struct Me: Decodable { var name: String, username: String }
    struct Ask: Decodable, Identifiable { let id: String; var name: String, username: String, created_at: String, taken: Bool, repeated: Bool }
    struct Family: Decodable {
        struct Member: Decodable, Identifiable { let id: String; var name: String, username: String, status: String, spent_usd: Double }
        struct Membership: Decodable { var id: String, owner_name: String, status: String }
        var can_invite: Bool, members: [Member], membership: Membership?
    }

    var body: some View {
        Panel(title: "Your account") {
            SetRow(title: me?.name ?? " ", hint: me.map { "Signed in as \($0.username)" } ?? " ") { Button("Change Password...") { password = true }; Button("Sign Out") { out = true } }
        }
        .task { me = try? await APIClient.shared?.get("/auth/me", as: Me.self); await load() }
        .sheet(isPresented: $password) { PasswordSheet() }
        .confirmationDialog("Sign out of CourseLoad?", isPresented: $out) { Button("Sign Out") { Task { await Session.shared.signOut() } } } message: { Text("Recordings still waiting to upload stay on this Mac and go up after you sign in again.") }
        if let asked, !asked.isEmpty {
            Panel(title: "Asking for an account") {
                Say("Approve only people you know. They can't see anything until you do.")
                ForEach(asked) { r in
                    VStack(alignment: .leading, spacing: 9) {
                        SetRow(title: r.name, hint: "\(r.username), asked \(Settle.ago(Settle.date(r.created_at)))") {
                            Button("Decline") { act("DELETE", "/auth/requests/\(r.id)") }
                            if !r.taken { Button { act("POST", "/auth/requests/\(r.id)/approve", ["family": join.contains(r.id)]) } label: { MainLabel("Approve") }.modifier(MainButton()) }
                        }
                        if r.taken { Say("That username is already in use. Decline this and ask them to pick another.", bad: true) } else {
                            if r.repeated { Say("More than one request has this username. Check with them which is theirs.", bad: true) }
                            SetSwitch("Add \(r.name) to my family", "They'd use your Claude key, and your Mac would transcribe their recordings.", on: Binding(get: { join.contains(r.id) }, set: { if $0 { join.insert(r.id) } else { join.remove(r.id) } }))
                        }
                    }
                }
            }.disabled(busy)
        }
        if let info { familyPart(info); sharing } else { ProgressView().controlSize(.small) }
    }

    private func familyPart(_ f: Family) -> some View {
        Panel(title: "Family") {
            if f.can_invite { Say("People here use your Claude key, which they never see, and your Mac transcribes their recordings. Everything else stays private, except the schedules you each choose to share.") }
            else if f.membership == nil { Say("You're not in a family. The owner of this CourseLoad can invite you to share their Claude key and Mac.") }
            if let m = f.membership {
                if m.status == "joined" {
                    SetRow(title: "\(m.owner_name)'s family", hint: "\(m.owner_name) pays for what you ask Claude, and their Mac transcribes your recordings.") { Button("Leave...") { leaving = m } }
                } else {
                    SetRow(title: "\(m.owner_name) invited you", hint: "You'd use their Claude key, and their Mac would download and transcribe your recordings. They'd see their titles and what your requests cost.") {
                        Button("Decline") { act("DELETE", "/family/members/\(m.id)") }
                        Button { act("POST", "/family/accept") } label: { MainLabel("Join") }.modifier(MainButton())
                    }
                }
            }
            ForEach(f.members) { m in
                SetRow(title: m.name, hint: "\(m.username), " + (m.status == "invited" ? "invited, hasn't joined yet" : "\(ClaudeSettings.money(m.spent_usd)) spent with your key")) { Button(m.status == "invited" ? "Cancel" : "Remove...") { removing = m } }
            }
            if f.can_invite {
                SetRow(title: "Invite someone", hint: "They need an account here first.") {
                    FormField(hint: "Their username", text: $invite, submit: send).frame(width: 170)
                    Button("Invite", action: send).disabled(invite.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .disabled(busy)
        .confirmationDialog(removing?.status == "invited" ? "Cancel the invitation to \(removing?.name ?? "")?" : "Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { m in
            Button(m.status == "invited" ? "Cancel Invitation" : "Remove", role: .destructive) { act("DELETE", "/family/members/\(m.id)") }
            Button("Keep", role: .cancel) {}
        } message: { m in if m.status != "invited" { Text("They keep their account, but stop using your Claude key and Mac.") } }
        .confirmationDialog("Leave \(leaving?.owner_name ?? "")'s family?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving) { m in
            Button("Leave", role: .destructive) { act("DELETE", "/family/members/\(m.id)") }
        } message: { _ in Text("You'll need your own Claude key and Mac for new recordings.") }
    }
    @ViewBuilder private var sharing: some View {
        let others = family.people.filter { !$0.me }.map(\.name)
        if let me = family.people.first(where: \.me), !others.isEmpty {
            Panel(title: "Share your schedule") {
                Say("\(others.formatted(.list(type: .and))) can look but not change anything. Notes, points, files and recordings are never shared.")
                share("Class schedule", "Your classes with their days, times and rooms.", "classes", me.classes)
                share("Week", "Classes, calendar events, and the names of work planned or due each day.", "week", me.week)
                share("Day", "The same for one day, with your planned times. Also shows when you're both free.", "day", me.day)
            }
        }
    }
    private func share(_ t: String, _ h: String, _ k: String, _ on: Bool) -> some View {
        SetSwitch(t, h, on: Binding(get: { on }, set: { v in Task { await Settle.run { try await $0.ok("PUT", "/schedule/sharing", json: [k: v]) }; await family.loadPeople() } }))
    }
    private func send() { let u = invite.trimmingCharacters(in: .whitespaces); guard !u.isEmpty else { return }; act("POST", "/family/invite", ["username": u]) { invite = "" } }
    private func load() async {
        await Settle.run { api in
            let f = try await api.get("/family", as: Family.self), a = f.can_invite ? try await api.get("/auth/requests", as: [Ask].self) : nil
            (info, asked) = (f, a)
        }
        await family.loadPeople()
    }
    private func act(_ m: String, _ p: String, _ body: [String: Any]? = nil, then: @escaping () -> Void = {}) {
        busy = true
        Task { if await Settle.run({ try await $0.ok(m, p, json: body) }) { then() }; await load(); await MacOwner.refresh(); busy = false }
    }
}

private struct PasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var now = ""
    @State private var new = ""
    @State private var again = ""
    @State private var problem: String?
    @State private var busy = false
    var body: some View {
        SetSheet(title: "Change your password", width: 420) {
            VStack(spacing: 9) {
                FormLine(name: "Current") { SecretField(hint: "Current password", text: $now) }
                FormLine(name: "New") { SecretField(hint: "At least 8 characters", text: $new) }
                FormLine(name: "Again") { SecretField(hint: "The same one", text: $again) }
            }
            if let problem { Say(problem, bad: true) }
        } buttons: {
            Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button { save() } label: { MainLabel("Change Password") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(busy || now.isEmpty || new.isEmpty)
        }
    }
    private func save() {
        problem = new.count < 8 ? "The new password needs at least 8 characters." : new != again ? "The new passwords don't match." : nil
        guard problem == nil, let api = APIClient.shared else { return }
        busy = true
        Task { do { try await api.ok("POST", "/auth/change-password", json: ["current_password": now, "new_password": new]); Store.shared.say("Password changed."); dismiss() } catch { problem = error.localizedDescription }; busy = false }
    }
}
