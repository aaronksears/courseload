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
    @StateObject private var style = Style.shared
    @StateObject private var looks = LookStore.shared
    @Environment(\.scenePhase) private var phase

    init() {
        // Intents can launch the app in the background (Action button, Live Activity),
        // so the handlers are installed before anything else.
        AppModel.shared.installIntentHandlers()
        DisplayFont.registerBundled()
        if #available(iOS 26.0, *) { HandInk.start() }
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
                .tint(style.glass ? Ink.accent : Theme.accent)
                // A new palette or font redraws every screen with it.
                .id(appearance.version)
                .preferredColorScheme(style.glass ? looks.scheme : appearance.colorScheme)
                .onOpenURL { url in
                    switch url.host {
                    case "gallery": model.galleryOpen = true
                    case "record-now":
                        // From the Start recording widget: open on Record and start (or mark).
                        model.tab = .record
                        Task { _ = try? await IntentBridge.recordOrMark?() }
                    case nil, "", "record": model.tab = .record
                    // Everything else (due, week, day, lectures, assignments/ID, classes/ID…)
                    // opens its screen in the app.
                    default: InAppLinks.open(url)
                    }
                }
        }
        .commands { PadCommands() }
        .onChange(of: phase) { _, now in
            if now == .background { NoteStore.shared.flushInBackground(); if #available(iOS 26.0, *) { HandStore.shared.flushInBackground() } }
            if now == .active {
                uploader.kick()
                if model.signedIn {
                    Task { await NoteStore.shared.refresh() }
                    if Device.isPad { Task { await HandStore.shared.refresh() } }
                }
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
    @ObservedObject private var style = Style.shared

    var body: some View {
        Group {
            if model.signedIn {
                if #available(iOS 26.0, *), style.glass { GlassHome() } else { NativeShell() }
            } else {
                SignInView()
            }
        }
        .fullScreenCover(isPresented: Binding(get: { model.darkRoom && recorder.isActive && !style.glass }, set: { model.darkRoom = $0 })) {
            DarkRoomView()
        }
        .sheet(isPresented: $model.galleryOpen) {
            NavigationStack { DesignGalleryView() }
        }
    }
}
