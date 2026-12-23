import SwiftUI
import UIKit

/// New builds of this app, published to your CourseLoad server with
/// `bash ios/build-ipa.sh --publish`. The app compares the server's newest build
/// with its own and offers it; SideStore installs it from the server in one tap.
@MainActor
final class AppUpdates: ObservableObject {
    static let shared = AppUpdates()

    struct Latest: Decodable, Equatable {
        var build: Int?
        var version: String?
        var notes: String?
        var size: Int?
        var uploaded_at: String?
        var ipa_url: String?
        var source_url: String?
    }

    @Published private(set) var latest: Latest?
    @Published private(set) var checking = false
    @Published var message: String?
    private var checkedAt: Date?

    /// This app's build number (build-ipa.sh sets it from the git history).
    var installed: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0 }

    var available: Bool {
        guard let b = latest?.build else { return false }
        return b > installed
    }

    /// The Home banner hides once you dismiss it, until a newer build arrives.
    @AppStorage("updates.dismissedBuild") private var dismissedBuild = 0
    /// Builds run from Xcode are always build 1; they're yours to replace from
    /// Xcode, so Home doesn't nag about them (Settings still shows the server's).
    var isXcodeBuild: Bool { installed <= 1 }
    var showBanner: Bool { available && !isXcodeBuild && (latest?.build ?? 0) > dismissedBuild }
    func dismissBanner() {
        dismissedBuild = latest?.build ?? 0
        objectWillChange.send()
    }

    /// Asks the server, at most every few hours unless `force`.
    func check(force: Bool = false) async {
        if !force, let t = checkedAt, Date().timeIntervalSince(t) < 4 * 3600 { return }
        guard let api = APIClient.shared else { return }
        checking = true
        defer { checking = false }
        do {
            latest = try await api.get("/ios/latest", as: Latest.self)
            checkedAt = Date()
            message = nil
        } catch {
            if force { message = errorText(error) }
        }
    }

    /// Opens SideStore to install the newest build from your server.
    func install() {
        guard let ipa = latest?.ipa_url else { return }
        openSideStore("install", ipa, failure: "SideStore isn't on this \(Device.name). Install the new build from Xcode, or set up SideStore (see the iPhone guide).")
    }

    /// Adds your server's source to SideStore, so it lists CourseLoad's updates itself.
    func addSource() {
        guard let src = latest?.source_url else { return }
        openSideStore("source", src, failure: "SideStore isn't on this \(Device.name).")
    }

    private func openSideStore(_ action: String, _ target: String, failure: String) {
        var comps = URLComponents()
        comps.scheme = "sidestore"
        comps.host = action
        comps.queryItems = [URLQueryItem(name: "url", value: target)]
        guard let url = comps.url else { return }
        UIApplication.shared.open(url) { ok in
            if !ok { Task { @MainActor in self.message = failure } }
        }
    }
}

/// The update section in Settings > This app.
struct AppUpdateCard: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Space.heading) {
            CardTitle(text: "Updates", symbol: "arrow.down.app")
            HStack {
                Text("This \(Device.name)").font(.subheadline).foregroundStyle(Theme.ink)
                Spacer()
                Text(updates.isXcodeBuild ? "Built in Xcode" : "Build \(updates.installed)")
                    .font(.subheadline).foregroundStyle(Theme.muted)
            }
            HStack {
                Text("On your server").font(.subheadline).foregroundStyle(Theme.ink)
                Spacer()
                if updates.checking {
                    ProgressView().controlSize(.small)
                } else {
                    Text(updates.latest?.build.map { "Build \($0)" } ?? "None yet")
                        .font(.subheadline).foregroundStyle(Theme.muted)
                }
            }
            if updates.available, let l = updates.latest {
                if let notes = l.notes, !notes.isEmpty {
                    Text(notes).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
                }
                Button { updates.install() } label: {
                    Label("Install build \(l.build ?? 0) with SideStore", systemImage: "arrow.down.circle")
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .buttonStyle(.primary(fullWidth: true))
            } else if updates.latest?.build != nil {
                Note("You have the newest build.")
            }
            HStack(spacing: 10) {
                Button { Task { await updates.check(force: true) } } label: {
                    Label("Check now", systemImage: "arrow.clockwise").lineLimit(1)
                }
                .buttonStyle(.ghost(fullWidth: true))
                if updates.latest?.source_url != nil {
                    Button { updates.addSource() } label: {
                        Label("Add source", systemImage: "plus.app").lineLimit(1)
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                }
            }
            if let m = updates.message {
                Note(m, ok: false)
            }
            Blurb("To publish a new build, run build-ipa.sh with --publish on your Mac (see the iPhone guide). Add source puts your server in SideStore once, so SideStore lists each new build too.")
        }
        .card(padding: 20)
        .task { await updates.check() }
    }
}

/// A small card at the top of Home when a newer build is on your server.
struct AppUpdateBanner: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        if updates.showBanner, let l = updates.latest {
            VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.app.fill").font(.title2).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Build \(l.build ?? 0) is ready").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(l.notes?.isEmpty == false ? l.notes! : "A new version of CourseLoad for iPhone and iPad.")
                        .font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Spacer(minLength: 8)
                Button("Install") { updates.install() }
                    .buttonStyle(.primary)
                Button { withAnimation { updates.dismissBanner() } } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Theme.muted)
                }
                .accessibilityLabel("Not now")
            }
            if let m = updates.message {
                Text(m).font(.footnote).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
            }
            }
            .card(padding: Space.card)
        }
    }
}
