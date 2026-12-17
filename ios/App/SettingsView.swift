import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("startInDarkRoom", store: AppGroup.defaults) private var darkRoom = false
    @AppStorage("allowCellular", store: AppGroup.defaults) private var cellular = true
    @AppStorage("uploadDuringClass", store: AppGroup.defaults) private var duringClass = true
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    LabeledContent("Signed in as", value: model.userName)
                    LabeledContent("Server", value: SharedStore.serverURL?.host ?? "")
                    if let e = model.loadError { Text(e).font(.footnote).foregroundStyle(Theme.danger) }
                }
                Section {
                    Toggle("Start in dark-room mode", isOn: $darkRoom)
                    Toggle("Upload while recording", isOn: $duringClass)
                    Toggle("Use cellular data for uploads", isOn: $cellular)
                } header: {
                    Text("Recording")
                } footer: {
                    Text("Audio is always saved on the phone first, so a lecture is never lost to a bad connection. Turning off uploads while recording saves a little battery; it all goes up after you stop. Photos are only sent after class, when you add them.")
                }
                Section("Action button") {
                    Text("Settings > Action Button, swipe to **Controls**, and pick **CourseLoad: Record lecture**. Press it to start recording the class meeting now; press again while recording to mark an important moment. Stop from the Live Activity or the app.")
                        .font(.footnote)
                    Text("The same control works in Control Center and on the Lock Screen. Siri: \"Record lecture in CourseLoad\", \"Mark important in CourseLoad\", \"What's due in CourseLoad\".")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Widgets") {
                    Text("Touch and hold your Home Screen or Lock Screen, tap Edit > Add Widget, and choose **CourseLoad · Due Soon**.")
                        .font(.footnote)
                }
                Section {
                    Button("Sign out", role: .destructive) { confirmSignOut = true }
                        .confirmationDialog("Sign out of CourseLoad?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                            Button("Sign out", role: .destructive) { model.signOut() }
                        } message: {
                            Text("Recordings waiting on this phone stay here and upload after you sign in again.")
                        }
                } footer: {
                    Text("CourseLoad for iPhone \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                }
            }
            .navigationTitle("Settings")
        }
    }
}
