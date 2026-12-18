import SwiftUI
import UserNotifications

@main
struct CourseLoadApp: App {
    @StateObject private var model = AppModel.shared
    @StateObject private var recorder = Recorder.shared
    @StateObject private var uploader = Uploader.shared
    @StateObject private var photos = PhotoUploader.shared
    @StateObject private var appearance = Appearance.shared
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase

    init() {
        // Intents can launch the app in the background (Action button, Live Activity),
        // so the handlers are installed before anything else.
        AppModel.shared.installIntentHandlers()
        DisplayFont.registerBundled()
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        Uploader.shared.recover(activeId: nil)
        if !Recorder.shared.isActive { LiveActivityController().endAll() }
        Uploader.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(recorder)
                .environmentObject(uploader)
                .environmentObject(photos)
                .environmentObject(appearance)
                .environmentObject(store)
                .tint(Theme.accent)
                // A new palette or font redraws every screen with it.
                .id(appearance.version)
                .preferredColorScheme(appearance.colorScheme)
                .onOpenURL { url in
                    switch url.host {
                    case "due", "home": model.tab = .home
                    case "week": model.tab = .week
                    case "day": model.tab = .day
                    case "lectures": Router.shared.sheet = .recordings
                    case "web": Router.shared.sheet = .website
                    case "settings": Router.shared.sheet = .settings
                    case "gallery": model.galleryOpen = true
                    case "record-now":
                        // From the Start recording widget: open on Record and start (or mark).
                        model.tab = .record
                        Task { _ = try? await IntentBridge.recordOrMark?() }
                    default: model.tab = .record
                    }
                }
        }
        .onChange(of: phase) { _, now in
            if now == .active {
                uploader.kick()
                Task {
                    await model.refresh()
                    await appearance.syncCustomPalettes()
                }
                if model.signedIn { InstallExpiry.schedule() }
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var recorder: Recorder

    var body: some View {
        Group {
            if model.signedIn {
                NativeShell()
            } else {
                SignInView()
            }
        }
        .fullScreenCover(isPresented: Binding(get: { model.darkRoom && recorder.isActive }, set: { model.darkRoom = $0 })) {
            DarkRoomView()
        }
        .sheet(isPresented: $model.galleryOpen) {
            NavigationStack { DesignGalleryView() }
        }
    }
}
