import SwiftUI

/// The first screen: your CourseLoad address, username and password. A centered
/// column in the app's own card and field styles, the same on iPhone and iPad.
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
    @FocusState private var focus: Field?

    private enum Field: Hashable { case server, username, password, accessId, accessSecret }

    private var ready: Bool {
        !busy && !server.trimmingCharacters(in: .whitespaces).isEmpty && !username.isEmpty && !password.isEmpty
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.section) {
                    header
                    VStack(alignment: .leading, spacing: 16) {
                        field("Your CourseLoad address", .server) {
                            TextField("", text: $server, prompt: prompt("homework.example.com"))
                                .keyboardType(.URL).textContentType(.URL)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                                .submitLabel(.next)
                        }
                        field("Username", .username) {
                            TextField("", text: $username, prompt: prompt("Your username"))
                                .textContentType(.username)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                                .submitLabel(.next)
                        }
                        field("Password", .password) {
                            SecureField("", text: $password, prompt: prompt("Your password"))
                                .textContentType(.password)
                                .submitLabel(.go)
                        }
                        if let error {
                            Label(error, systemImage: "exclamationmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(Theme.danger)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .transition(.opacity.combined(with: .move(edge: .top)))
                                .accessibilityLabel("Couldn't sign in. \(error)")
                        }
                        Button { Task { await signIn() } } label: {
                            HStack(spacing: 8) {
                                if busy { ProgressView().tint(Theme.accentInk) }
                                Text(busy ? "Signing in…" : "Sign in")
                            }
                        }
                        .buttonStyle(.primary(fullWidth: true))
                        .disabled(!ready)
                        .padding(.top, 4)
                    }
                    .card(padding: 20)
                    accessCard
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, Space.sheetSide)
                .padding(.vertical, 32)
                // Centered on the screen when there's room (an iPad, or a phone with
                // the keyboard down); scrolls when there isn't.
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.paper.ignoresSafeArea())
        .onSubmit(next)
        .animation(.snappy(duration: 0.2), value: error)
        .animation(.snappy(duration: 0.2), value: showAccess)
        .dynamicTypeSize(...Space.controlTextCap)
    }

    private var header: some View {
        VStack(spacing: 10) {
            AppMark(size: 64)
            Text("CourseLoad")
                .displayFont(38, relativeTo: .largeTitle)
                .foregroundStyle(Theme.ink)
            Text("Sign in with the same account you use on the web.")
                .font(.subheadline)
                .foregroundStyle(Theme.ink.opacity(0.6))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Cloudflare Access is only for people who put their site behind it, so it
    /// stays folded away unless it's already filled in.
    private var accessCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button { showAccess.toggle() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield").foregroundStyle(Theme.ink.opacity(0.6))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cloudflare Access").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text("Only if your site uses it").font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.ink.opacity(0.5))
                        .rotationEffect(.degrees(showAccess ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(showAccess ? "Shown" : "Hidden")
            if showAccess {
                field("Client ID", .accessId) {
                    TextField("", text: $accessId, prompt: prompt("Client ID"))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .submitLabel(.next)
                }
                field("Client secret", .accessSecret) {
                    SecureField("", text: $accessSecret, prompt: prompt("Client secret"))
                        .submitLabel(.done)
                }
                Text("If your site asks for a Cloudflare sign-in before CourseLoad's, create a service token in Zero Trust > Access > Service credentials, allow it in your app's policy, and paste it here.")
                    .font(.footnote).foregroundStyle(Theme.ink.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card(padding: 16)
    }

    private func prompt(_ s: String) -> Text { Text(s).foregroundStyle(Theme.ink.opacity(0.35)) }

    private func field(_ label: String, _ f: Field, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            input()
                .focused($focus, equals: f)
                .modifier(InputFieldStyle(focused: focus == f))
                .animation(.easeOut(duration: 0.15), value: focus)
                .accessibilityLabel(label)
        }
    }

    /// Return moves to the next field; on the password it signs in.
    private func next() {
        switch focus {
        case .server: focus = .username
        case .username: focus = .password
        case .password: if ready { Task { await signIn() } }
        case .accessId: focus = .accessSecret
        case .accessSecret, nil: focus = nil
        }
    }

    private func signIn() async {
        guard ready else { return }
        focus = nil
        busy = true
        error = nil
        SharedStore.accessClientId = accessId.trimmingCharacters(in: .whitespaces)
        SharedStore.accessClientSecret = accessSecret.trimmingCharacters(in: .whitespaces)
        do {
            try await model.signIn(server: server, username: username, password: password)
            password = ""
        } catch APIError.offline {
            error = "Can't reach that address. Check it, and your internet connection."
        } catch APIError.http(403, let detail) where detail.isEmpty {
            error = "The server refused the sign-in. If your site is behind Cloudflare Access, add a service token below."
            showAccess = true
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}
