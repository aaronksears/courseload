import SwiftUI

/// The microphone button's panel: what you're recording, then Start.
struct RecordPanel: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @State private var klass = ""
    @State private var kind = "lecture"
    @State private var title = ""
    @State private var mic = UserDefaults.standard.string(forKey: "lastDevice") ?? ""
    @State private var mics: [(id: String, name: String)] = []
    @State private var today: [ClassRecording] = []
    @State private var onto = ""
    @State private var busy = false
    @State private var problem: String?

    private var named: String { let k = store.klass(klass); return recordingTitle(k, store.terms.first { $0.name == k?.term }, date: Day.today, kind: kind) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("New recording").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow { label("Class"); Picker("", selection: $klass) { Text("No class").tag(""); ForEach(store.visibleClasses) { Text($0.name).tag($0.id) } }.labelsHidden().fixedSize() }
                GridRow { label("Type"); Picker("", selection: $kind) { ForEach(FullRecording.kinds, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize() }
                GridRow { label("Title"); TextField("", text: $title, prompt: Text("")).textFieldStyle(.roundedBorder).overlay(alignment: .leading) { if title.isEmpty { Text(named).foregroundStyle(Ink.quiet).padding(.leading, 7).allowsHitTesting(false) } } }
                GridRow { label("Mic"); Picker("", selection: $mic) { Text("Mac's default").tag(""); ForEach(mics, id: \.id) { Text($0.name).tag($0.id) } }.labelsHidden().frame(maxWidth: 230) }
                let again = today.filter { ($0.class_id ?? "") == klass && !["transcribing"].contains($0.status) }
                if !again.isEmpty { GridRow { label("Add to"); Picker("", selection: $onto) { Text("A new recording").tag(""); ForEach(again) { Text("Today's \($0.title)").tag($0.id) } }.labelsHidden().fixedSize() } }
            }
            if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { nav.recording = false }.controlSize(.large).keyboardShortcut(.cancelAction)
                Button { start() } label: { Text(busy ? "Starting" : "Start Recording").foregroundStyle(Ink.onAccent) }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .padding(22).frame(width: 380).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .onChange(of: klass) { onto = "" }
        .task {
            mics = Recorder.devices().map { ($0.uniqueID, $0.localizedName) }
            if !mics.contains(where: { $0.id == mic }) { mic = "" }
            klass = nav.recordClass ?? guess; nav.recordClass = nil
            today = (try? await APIClient.shared?.get("/recordings", query: ["date_from": Day.today, "date_to": Day.today], as: [ClassRecording].self)) ?? []
        }
    }
    private func label(_ t: String) -> some View { Text(t).foregroundStyle(Ink.quiet) }
    /// The class on now, or starting within 15 minutes; else the one whose page this is.
    private var guess: String {
        if case .klass(let id) = nav.page { return id }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date()), now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let p = DayPlan(Day.today, today: Day.today, classes: store.visibleClasses, terms: store.terms, events: [], blocks: [], work: [])
        return p.slots.first { $0.start - 15 <= now && now < $0.end }.map { String($0.id.dropFirst(6)) } ?? ""
    }

    private func start() {
        busy = true; problem = nil
        Task {
            defer { busy = false }
            var made: String?
            do {
                guard let api = APIClient.shared else { return }
                var id = onto
                if id.isEmpty {
                    struct Made: Decodable { var id: String }
                    let t = title.trimmingCharacters(in: .whitespaces)
                    id = try await api.ok("POST", "/recordings", json: ["class_id": klass.isEmpty ? NSNull() as Any : klass, "title": t.isEmpty ? named : t, "kind": kind, "date": Day.today]).decode(Made.self).id
                    made = id
                }
                try await AppModel.shared.recorder.start(recordingId: id, deviceId: mic.isEmpty ? nil : mic)
                if mic.isEmpty { UserDefaults.standard.removeObject(forKey: "lastDevice") } else { UserDefaults.standard.set(mic, forKey: "lastDevice") }
                nav.recording = false
            } catch {
                problem = error.localizedDescription
                // Nothing was recorded, so don't leave an empty one behind.
                if let made, AppModel.shared.recorder.state == .idle { _ = try? await APIClient.shared?.ok("DELETE", "/recordings/\(made)") }
            }
        }
    }
}

/// While recording: the time, sound level and controls, in every window.
struct RecordingBar: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var recorder = AppModel.shared.recorder
    @State private var marked = 0
    var body: some View {
        if recorder.state != .idle {
            HStack(spacing: 14) {
                Circle().fill(Ink.late).frame(width: 11, height: 11).scaleEffect(recorder.state == .paused ? 0.8 : 1 + CGFloat(min(1, recorder.level)) * 0.7).opacity(recorder.state == .paused ? 0.4 : 1).animation(.easeOut(duration: 0.12), value: recorder.level)
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in Text(timestamp(recorder.elapsed)).font(.headline.monospacedDigit()).foregroundStyle(Ink.ink) }
                Text(recorder.state == .paused ? "Paused" : recorder.deviceName).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1).frame(maxWidth: 180)
                Button(recorder.state == .paused ? "Resume" : "Pause", systemImage: recorder.state == .paused ? "play.fill" : "pause.fill") { if recorder.state == .paused { recorder.resume() } else { recorder.pause() } }.labelStyle(.iconOnly).help(recorder.state == .paused ? "Resume" : "Pause")
                Button("Mark This Moment", systemImage: "star") { Task { if await recorder.mark() != nil { marked += 1 } } }.labelStyle(.iconOnly).symbolEffect(.bounce, value: marked).help("Mark this moment")
                Button("Stop") { let id = recorder.recordingId; recorder.stop(); if let id { Store.shared.say("Saved. The transcript comes next.", action: "Open") { nav.go(.lecture(id)) } } }.fontWeight(.semibold)
            }
            .buttonStyle(.plain).foregroundStyle(Ink.ink).padding(.horizontal, 22).frame(height: 46)
            .background(Color(0xFFFFFF, 0x1F2130).opacity(0.6), in: .capsule).glassEffect(.regular, in: .capsule)
            .padding(.bottom, 22).transition(.move(edge: .bottom).combined(with: .opacity)).accessibilityElement(children: .contain).accessibilityLabel("Recording")
        }
    }
}
