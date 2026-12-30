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
            Text(nav.recordOnto == nil ? "New recording" : "Record another part").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            VStack(spacing: 9) {
                if let r = nav.recordOnto { FormLine(name: "Adds to") { Text(r.title.isEmpty ? "Untitled recording" : r.title).fontWeight(.medium).foregroundStyle(Ink.ink).lineLimit(1).padding(.leading, 14) } } else {
                    FormLine(name: "Class") { FormMenu(name: "Class", items: FormMenu.classes(store.visibleClasses, none: "No class"), choice: klass, wide: true) { klass = $0 } }
                    FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.recordings, choice: kind, wide: true) { kind = $0 } }
                    FormLine(name: "Title") { FormField(hint: named, text: $title, submit: start) }
                }
                FormLine(name: "Mic") { FormMenu(name: "Microphone", items: [("", "Mac's default", "mic")] + mics.map { ($0.id, $0.name, "mic") }, choice: mic, wide: true) { mic = $0 } }
                let again = nav.recordOnto == nil ? today.filter { ($0.class_id ?? "") == klass && !["transcribing"].contains($0.status) } : []
                if !again.isEmpty { FormLine(name: "Add to") { FormMenu(name: "Add to", items: [("", "A new recording", "plus")] + again.map { ($0.id, $0.title, "waveform") }, choice: onto, wide: true) { onto = $0 } } }
            }
            if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button("Cancel") { nav.recording = false }.controlSize(.large).keyboardShortcut(.cancelAction)
                Button { start() } label: { MainLabel(busy ? "Starting" : "Start Recording") }.buttonStyle(.glassProminent).controlSize(.large).keyboardShortcut(.defaultAction).disabled(busy)
            }
        }
        .padding(22).frame(width: 380).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .onChange(of: klass) { onto = "" }.onDisappear { nav.recordOnto = nil }
        .task {
            mics = Recorder.devices().map { ($0.uniqueID, $0.localizedName) }
            if !mics.contains(where: { $0.id == mic }) { mic = "" }
            klass = nav.recordClass ?? guess; nav.recordClass = nil
            today = (try? await APIClient.shared?.get("/recordings", query: ["date_from": Day.today, "date_to": Day.today], as: [ClassRecording].self)) ?? []
        }
    }
    /// The class on now, or starting within 15 minutes; else the one whose page this is.
    private var guess: String {
        if case .klass(let id) = nav.page { return id }
        return ClassTime.at(Date()) ?? ""
    }

    private func start() {
        guard !busy else { return }
        busy = true; problem = nil
        Task {
            defer { busy = false }
            var made: String?
            do {
                guard let api = APIClient.shared else { return }
                var id = nav.recordOnto?.id ?? onto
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

/// Which class meets at a moment, counting the 15 minutes before it starts.
enum ClassTime {
    @MainActor static func at(_ d: Date) -> String? {
        let store = Store.shared, day = Day.string(d), c = Calendar.current.dateComponents([.hour, .minute], from: d), now = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let p = DayPlan(day, today: day, classes: store.visibleClasses, terms: store.terms, events: [], blocks: [], work: [])
        return p.slots.first { $0.start - 15 <= now && now < $0.end }.map { String($0.id.dropFirst(6)) }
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
                Button("Stop") { let id = recorder.recordingId; recorder.stop(); if let id { Store.shared.say("Saved. The transcript comes next.", action: "Open") { nav.go(.lecture(id)) } } }.fontWeight(.semibold).buttonStyle(InPill(width: 58))
            }
            .buttonStyle(InPill()).foregroundStyle(Ink.ink).padding(.leading, 22).padding(.trailing, 8).frame(height: 46)
            .background(Ink.under, in: .capsule).glassEffect(.regular, in: .capsule)
            .padding(.bottom, 22).transition(.move(edge: .bottom).combined(with: .opacity)).accessibilityElement(children: .contain).accessibilityLabel("Recording")
        }
    }
}
