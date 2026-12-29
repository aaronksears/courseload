import SwiftUI

/// Signing in without the website. One sign-in covers both designs.
struct SignIn: View {
    @ObservedObject private var app = AppModel.shared
    @State private var asking = false
    /// Whether this server makes accounts right away, or its owner approves them.
    @State private var open = false
    @State private var user = ""
    @State private var name = ""
    @State private var word = ""
    @State private var again = ""
    @State private var busy = false
    @State private var sent = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(sent ? "Request sent" : !asking ? "Sign in to CourseLoad" : open ? "Create an account" : "Ask for an account").font(.system(size: 24, weight: .bold)).tracking(-0.3).foregroundStyle(Ink.ink).accessibilityAddTraits(.isHeader)
            if sent { Text("Once the server's owner says yes, sign in with the username and password you just chose.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) } else {
                if asking, !open { Text("The server's owner gets a notification and approves it.").foregroundStyle(Ink.quiet) }
                VStack(spacing: 9) {
                    if asking { line("Name") { FormField(hint: "What to call you", text: $name, starts: true).textContentType(.name) } }
                    line("Username") { FormField(hint: "", text: $user, submit: go, starts: !asking).textContentType(.username) }
                    line("Password") { SecretField(hint: asking ? "At least 8 characters" : "", text: $word, submit: go).textContentType(asking ? .newPassword : .password) }
                    if asking { line("Again") { SecretField(hint: "The same password", text: $again, submit: go).textContentType(.newPassword) } }
                }.id(asking)
            }
            if let problem { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button(sent || asking ? "Back to Sign In" : open ? "Create an Account" : "Ask for an Account") { asking = !sent && !asking; sent = false; problem = nil; word = ""; again = "" }
                Spacer()
                if !sent { Button(action: go) { MainLabel(busy ? "One Moment..." : !asking ? "Sign In" : open ? "Create Account" : "Send Request") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(busy || user.isEmpty || word.isEmpty) }
            }.padding(.top, 2)
            Divider()
            HStack {
                Text(app.serverURL?.host() ?? "No server yet").font(.callout).foregroundStyle(Ink.quiet).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Change Server...") { NSApp.sendAction(#selector(AppDelegate.changeServer(_:)), to: nil, from: nil) }
            }
        }
        .buttonStyle(ClearGlass()).tint(Ink.accent).padding(28).frame(width: 440).background(Ink.sheet, in: .rect(cornerRadius: 26)).overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(Ink.line) }
        .task(id: app.serverURL) { open = (try? await APIClient.shared?.ok("GET", "/auth/registration").dict["open"] as? Bool) ?? false }
    }
    private func line<C: View>(_ n: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack(spacing: 12) { Text(n).foregroundStyle(Ink.quiet).frame(width: 72, alignment: .leading).accessibilityHidden(true); c().accessibilityLabel(n) }
    }
    private func go() {
        guard !busy, !user.isEmpty, !word.isEmpty else { return }
        guard let api = APIClient.shared else { problem = "Set your server's address first."; return }
        if asking {
            if name.trimmingCharacters(in: .whitespaces).isEmpty { problem = "Tell them your name."; return }
            if word.count < 8 { problem = "Use at least 8 characters for the password."; return }
            if word != again { problem = "The two passwords don't match."; return }
        }
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do {
                if asking {
                    try await api.ok("POST", open ? "/auth/register" : "/auth/request", json: ["username": user, "name": name, "password": word])
                    if !open { sent = true; word = ""; again = ""; return }
                }
                let t = try await APIClient.signIn(server: api.base, username: user, password: word)
                word = ""; again = ""
                await Session.shared.signIn(t.token)
                if !Session.shared.signedIn { problem = "The sign-in didn't stick. Try again." }
            } catch { problem = error.localizedDescription }
        }
    }
}
