import AppKit
import SwiftUI

/// Design B's panel under the menu bar icon: what's next, what's due, a quick way to add work, and the recorder.
@MainActor
final class MenuPanel: NSObject, NSPopoverDelegate {
    static let shared = MenuPanel()
    private let pop = NSPopover()
    private var closed = Date.distantPast

    func toggle(from button: NSView) {
        if pop.isShown { pop.performClose(nil); return }
        // A click on the icon while it's open closes it first; that same click shouldn't open it again.
        guard Date().timeIntervalSince(closed) > 0.25 else { return }
        let host = NSHostingController(rootView: MenuPanelView { [weak self] in self?.pop.performClose(nil) })
        host.sizingOptions = [.preferredContentSize]
        pop.contentViewController = host; pop.behavior = .transient; pop.delegate = self
        pop.appearance = LookStore.shared.appearance ?? NSApp.effectiveAppearance // the app's look, not the menu bar's, which follows the wallpaper
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        pop.contentViewController?.view.window?.makeKey() // so you can type in it straight away
        if Store.shared.loadedAt.map({ Date().timeIntervalSince($0) > 60 }) ?? true { Task { await Store.shared.load() } }
        Task { await Schedules.shared.loadEvents(from: Day.today, to: Day.today); await Store.shared.loadBlocks(from: Day.today, to: Day.today) }
    }
    func close() { if pop.isShown { pop.performClose(nil) } }
    func popoverDidClose(_ n: Notification) { closed = Date(); pop.contentViewController = nil }
}

struct MenuPanelView: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var session = Session.shared
    @ObservedObject private var calendars = Schedules.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    /// The rows' progress circles need a window's helpers; this one belongs to the panel.
    @State private var nav = Navigator()
    var close: () -> Void
    @State private var text = ""
    @State private var said: (text: String, bad: Bool)?
    @State private var busy = false
    @State private var missing = false
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if recorder.state != .idle { RecordingPart(close: close) } else {
                HStack {
                    Text(Day.format(Day.today, "EEEEMMMd")).font(.system(size: 19, weight: .bold)).foregroundStyle(Ink.ink)
                    Spacer()
                    Button { close(); let n = DesignSwitch.roomy().nav; n.recording = true } label: { Label("Record", systemImage: "mic.fill").modifier(OnFill()) }.buttonStyle(.glassProminent).buttonBorderShape(.capsule).disabled(!session.signedIn)
                }
            }
            if session.signedIn { add; next; todo } else { Text("Open CourseLoad to sign in.").foregroundStyle(Ink.quiet) }
            status
            HStack {
                Button("Open CourseLoad") { close(); DesignSwitch.show() }
                Spacer()
                Button("Search", systemImage: "magnifyingglass") { close(); DesignSwitch.roomy().nav.jumping = true }.labelStyle(.iconOnly).help("Search")
            }
        }
        .environment(nav).tint(Ink.accent).modifier(PopUp(width: 330))
    }

    private var add: some View {
        let p = QuickAddParser.parse(text, classes: store.visibleClasses.map { .init(id: $0.id, name: $0.name, classNumber: $0.class_number, nicknames: $0.nicknames, meetingDays: $0.meeting_days) }), k = store.klass(p.classId)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                TextField("Add an assignment", text: $text, prompt: Text("")).textFieldStyle(.plain).foregroundStyle(Ink.ink).focused($typing).modifier(Hint(text: "like Bio lab report Thu 11:59", empty: text.isEmpty)).onSubmit { save(p, k) }
                Button("Add", systemImage: "plus") { save(p, k) }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.quiet).disabled(busy)
            }
            .padding(.horizontal, 14).frame(height: 36).background(Color(0xFFFFFF, 0x0F111B).opacity(0.55), in: .capsule).overlay { Capsule().strokeBorder(typing ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: typing ? 2 : 1) }
            // What it understood, before you press Return.
            if !text.isEmpty { Text([p.title.isEmpty ? AssignmentKind(p.type).label : p.title, k?.name ?? "which class?", p.dueDate.isEmpty ? "due when?" : "due " + Day.inline(p.dueDate) + (Day.time(p.dueTime).map { " at " + $0 } ?? "")].joined(separator: ", ")).font(.callout).foregroundStyle(missing ? Ink.late : Ink.quiet).padding(.leading, 14).fixedSize(horizontal: false, vertical: true) }
            else if let said { Text(said.text).font(.callout).foregroundStyle(said.bad ? Ink.late : Ink.quiet).padding(.leading, 14).fixedSize(horizontal: false, vertical: true) }
        }
        .onChange(of: text) { missing = false; if !$1.isEmpty { said = nil } }
    }
    private func save(_ p: QuickAddResult, _ k: ClassInfo?) {
        guard !text.isEmpty, !busy else { return }
        guard let k, !p.dueDate.isEmpty else { missing = true; return }
        busy = true
        let title = p.title.isEmpty ? AssignmentKind(p.type).label : p.title
        Task {
            defer { busy = false }
            if let a = await store.create(classId: k.id, ["title": title, "due_date": p.dueDate, "due_time": p.dueTime, "type": p.type, "points": p.points]) { text = ""; said = ("Added \(a.title), due \(Day.inline(a.due_date)).", false) }
            else { said = (store.notice?.text ?? "Couldn't add that.", true); store.notice = nil }
        }
    }

    @ViewBuilder private var next: some View {
        TimelineView(.everyMinute) { t in
            let c = Calendar.current.dateComponents([.hour, .minute], from: t.date), now = (c.hour ?? 0) * 60 + (c.minute ?? 0), today = Day.today
            let slots = DayPlan(today, today: today, classes: store.visibleClasses, terms: store.terms, events: calendars.events[today] ?? [], blocks: store.blocks(on: today), work: store.visibleAssignments).slots.filter { $0.end > now }.prefix(3)
            if !slots.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    head("Next")
                    ForEach(Array(slots)) { s in
                        Button { close(); let n = DesignSwitch.roomy().nav; n.day = today; n.go(.day) } label: {
                            HStack(spacing: 10) {
                                Text(s.start <= now ? "Now" : BlockTime.clock(s.start)).font(.callout.monospacedDigit()).foregroundStyle(s.start <= now ? Ink.accent : Ink.quiet).frame(width: 60, alignment: .leading)
                                Circle().fill(s.hex.map { Ink.tint($0) } ?? Ink.quiet).frame(width: 9, height: 9)
                                Text(s.title).font(.body.weight(.medium)).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 0)
                            }.contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
    private var todo: some View {
        let list = store.visibleAssignments.filter { !$0.isDone && $0.plannedDate <= Day.add(7, to: Day.today) }.sorted { ($0.due_date, $0.due_time ?? "~", $0.title) < ($1.due_date, $1.due_time ?? "~", $1.title) }
        let own = Todo.open(store.todos).filter { ($0.date ?? "9") <= Day.today }
        return VStack(alignment: .leading, spacing: 9) {
            head("To do")
            if list.isEmpty, own.isEmpty { Text("Nothing due this week.").foregroundStyle(Ink.quiet) }
            ForEach(list.prefix(5)) { a in
                HStack(spacing: 10) {
                    ProgressRing(assignment: a, color: Ink.tint(store.klass(a.class_id)?.color), size: 18)
                    Button { close(); DesignSwitch.roomy().nav.show(a) } label: { HStack { Text(a.title).font(.body.weight(.medium)).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 6); Text(due(a)).font(.callout).foregroundStyle(a.due_date < Day.today ? Ink.late : Ink.quiet).fixedSize() }.contentShape(.rect) }.buttonStyle(.plain).help(store.klass(a.class_id)?.name ?? "")
                }
            }
            if !own.isEmpty { VStack(alignment: .leading, spacing: 1) { ForEach(own.prefix(4)) { TodoLine(todo: $0, showDay: $0.isLate) } }.padding(.horizontal, -6) }
            if list.count > 5 { Button("\(list.count - 5) more this week") { close(); DesignSwitch.roomy().nav.go(.assignments) }.buttonStyle(.plain).font(.callout).foregroundStyle(Ink.quiet) }
        }
    }
    private func due(_ a: Assignment) -> String { let n = Day.between(Day.today, a.due_date); return n < 0 ? "Overdue" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : n < 7 ? Day.format(a.due_date, "EEE") : Day.format(a.due_date, "MMMd") }
    private func head(_ t: String) -> some View { Text(t).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).accessibilityAddTraits(.isHeader) }

    /// Transcripts and uploads, only while something is going on.
    private var status: some View {
        TimelineView(.periodic(from: .now, by: 3)) { _ in
            let e = AppModel.shared.engine, up = AppModel.shared.uploader.pendingBytes
            VStack(alignment: .leading, spacing: 6) {
                if let line = MenuBar.engineLine(e, quiet: true) { Text(line).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                if e.status == .paused { Button("Transcribe Now Anyway") { e.processNow() } }
                if up > 0 { Text("Uploading \(ByteCountFormatter.string(fromByteCount: up, countStyle: .file)).").font(.callout).foregroundStyle(Ink.quiet) }
            }
        }
    }
}

/// The recorder's part of the panel: the class, the time, how loud it is, and the controls.
private struct RecordingPart: View {
    @ObservedObject private var recorder = AppModel.shared.recorder
    var close: () -> Void
    @State private var levels = [CGFloat](repeating: 0, count: 44)
    @State private var marked = 0
    @State private var name = ""
    var body: some View {
        let paused = recorder.state == .paused
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Circle().fill(Ink.late).frame(width: 10, height: 10).opacity(paused ? 0.4 : 1)
                Text(paused ? "Paused" : name.isEmpty ? "Recording" : name).font(.system(size: 16, weight: .bold)).foregroundStyle(Ink.ink).lineLimit(1)
                Spacer()
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in Text(timestamp(recorder.elapsed)).font(.system(size: 16, weight: .semibold).monospacedDigit()).foregroundStyle(Ink.ink) }
            }
            HStack(spacing: 3) { ForEach(Array(levels.enumerated()), id: \.offset) { Capsule().fill(Ink.accent.opacity(paused ? 0.35 : 0.8)).frame(width: 3.4, height: 4 + $0.element * 30) } }.frame(maxWidth: .infinity, minHeight: 34).accessibilityElement().accessibilityLabel("Sound level")
            HStack {
                Button(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill") { paused ? recorder.resume() : recorder.pause() }
                Button("Mark", systemImage: "star") { Task { if await recorder.mark() != nil { marked += 1 } } }.symbolEffect(.bounce, value: marked).help("Mark this moment")
                Spacer()
                Button("Stop", systemImage: "stop.fill") { let id = recorder.recordingId; recorder.stop(); if let id { Store.shared.say("Saved. The transcript comes next.", action: "Open") { DesignSwitch.roomy().nav.go(.lecture(id)) } } }
            }
        }
        .task(id: recorder.recordingId) { if let id = recorder.recordingId, let r = try? await APIClient.shared?.get("/recordings/\(id)", as: FullRecording.self) { name = Store.shared.klass(r.class_id)?.name ?? r.title } }
        .task(id: paused) {
            while !Task.isCancelled, !paused { levels.removeFirst(); levels.append(CGFloat(min(1, max(0, recorder.level)))); try? await Task.sleep(for: .milliseconds(90)) }
        }
    }
}
