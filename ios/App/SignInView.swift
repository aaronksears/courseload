import SwiftUI

struct SignInView: View {
    @EnvironmentObject var model: AppModel
    @State private var server = SharedStore.serverURL?.absoluteString ?? ""
    @State private var username = ""
    @State private var password = ""
    @State private var accessId = SharedStore.accessClientId
    @State private var accessSecret = SharedStore.accessClientSecret
    @State private var showAccess = !SharedStore.accessClientId.isEmpty
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        AppMark(size: 56).padding(.bottom, 6)
                        Text("CourseLoad").font(.system(.largeTitle, design: .serif, weight: .bold)).foregroundStyle(Theme.ink)
                        Text("Sign in with the same account you use on the web.").foregroundStyle(Theme.muted)
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Your CourseLoad address") {
                    TextField("homework.example.com", text: $server)
                        .keyboardType(.URL).textContentType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                }
                .listRowBackground(Theme.surface)
                Section("Account") {
                    TextField("Username", text: $username)
                        .textContentType(.username).autocorrectionDisabled().textInputAutocapitalization(.never)
                    SecureField("Password", text: $password).textContentType(.password)
                }
                .listRowBackground(Theme.surface)
                Section {
                    DisclosureGroup("Cloudflare Access (only if you set it up)", isExpanded: $showAccess) {
                        TextField("Client ID", text: $accessId).autocorrectionDisabled().textInputAutocapitalization(.never)
                        SecureField("Client secret", text: $accessSecret)
                        Text("If your site asks for a Cloudflare sign-in before CourseLoad's, create a service token in Zero Trust > Access > Service credentials, allow it in your app's policy, and paste it here.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Theme.surface)
                if let error {
                    Section { Text(error).foregroundStyle(Theme.danger) }.listRowBackground(Theme.surface)
                }
                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("Sign in").bold() }
                            Spacer()
                        }
                    }
                    .disabled(busy || server.isEmpty || username.isEmpty || password.isEmpty)
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.paper)
        }
    }

    private func signIn() async {
        busy = true
        error = nil
        SharedStore.accessClientId = accessId.trimmingCharacters(in: .whitespaces)
        SharedStore.accessClientSecret = accessSecret.trimmingCharacters(in: .whitespaces)
        do {
            try await model.signIn(server: server, username: username, password: password)
            password = ""
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}
