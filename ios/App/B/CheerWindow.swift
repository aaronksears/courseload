import SwiftUI

/// Shows celebrations over everything, open sheets included, in a window that touches pass through.
@available(iOS 26.0, *)
struct Cheers: ViewModifier {
    @Environment(\.pad) private var pad
    @State private var window: UIWindow?
    private static let finished = Store.shared.$finished.dropFirst()
    func body(content: Content) -> some View {
        content
            .onReceive(Self.finished) { if let a = $0 { Cheer.shared.finished(a) } else { Cheer.shared.stop() } }
            .onChange(of: Cheer.shared.party?.id) { _, id in if id != nil { show() } }
    }
    private func show() {
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
        let w = UIWindow(windowScene: scene), host = UIHostingController(rootView: CheerView(foot: pad ? 60 : 150))
        host.view.backgroundColor = .clear; w.rootViewController = host; w.backgroundColor = .clear; w.isUserInteractionEnabled = false; w.windowLevel = .normal + 1
        w.overrideUserInterfaceStyle = scene.keyWindow?.rootViewController?.traitCollection.userInterfaceStyle ?? .unspecified
        w.isHidden = false; window = w
        Task {
            while Cheer.shared.party != nil { try? await Task.sleep(for: .milliseconds(400)) }
            try? await Task.sleep(for: .milliseconds(400)); if Cheer.shared.party == nil { w.isHidden = true; window = nil }
        }
    }
}
