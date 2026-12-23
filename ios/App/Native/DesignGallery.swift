import SwiftUI

/// Every design-system piece on one screen, to check them against the web app's
/// touch layout in each palette. Open it with courseload://gallery or from
/// Settings > Design gallery.
struct DesignGalleryView: View {
    @EnvironmentObject var appearance: Appearance
    @EnvironmentObject var store: Store
    @State private var segment = "week"
    @State private var status: WorkStatus = .inProgress
    @State private var rows = DesignGalleryView.sampleRows
    @State private var name = "Winter 2027"
    @State private var notes = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(eyebrow: "Design system", title: "Gallery") {
                    RoundIconButton(symbol: "plus", label: "Add", filled: true) {}
                }

                palettes

                data

                VStack(alignment: .leading, spacing: 12) {
                    Eyebrow("This term")
                    HStack(alignment: .firstTextBaseline) {
                        Text("Winter 2027").displayFont(22).foregroundStyle(Theme.ink)
                        Spacer()
                        Text("Week 3 of 15").displayFont(18).foregroundStyle(Theme.ink)
                    }
                    GeometryReader { g in
                        Capsule().fill(Theme.wash)
                            .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: g.size.width * 0.22) }
                            .overlay(alignment: .leading) {
                                Rectangle().fill(Theme.bloom.opacity(0.7)).frame(width: 6).offset(x: g.size.width * 0.48)
                            }
                    }
                    .frame(height: 10)
                    FlowRow {
                        Chip(text: "Next day off: MLK Day, Jan 18 (in 5 days)")
                        Chip(text: "Finals Apr 20 to Apr 24")
                    }
                }
                .card()

                PillSegmented(selection: $segment, options: [("day", "Day"), ("week", "Week"), ("month", "Month")])

                VStack(alignment: .leading, spacing: 10) {
                    CardTitle(text: "This week", symbol: "calendar")
                    ForEach($rows) { $row in
                        AssignmentRow(data: row, onStatus: { row.status = $0 })
                    }
                    AssignmentRow(data: rows[0], onStatus: { rows[0].status = $0 }) {
                        RoundIconButton(symbol: "arrow.right.circle", label: "Move") {}
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "Status", symbol: "circle.lefthalf.filled")
                    HStack(spacing: 4) {
                        ForEach(WorkStatus.allCases) { s in StatusRing(status: s) }
                        StatusRing(status: status, size: 30) { status = $0 }
                    }
                    StatusPicker(status: $status)
                }
                .card()

                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: "Buttons", symbol: "hand.tap")
                    FlowRow(spacing: 10, lineSpacing: 10) {
                        Button { } label: { Label("Save", systemImage: "checkmark") }.buttonStyle(.primary)
                        Button("Cancel") { }.buttonStyle(.ghost)
                        Button { } label: { Label("Delete", systemImage: "trash") }.buttonStyle(.danger)
                        Button("Disabled") { }.buttonStyle(.primary).disabled(true)
                    }
                    Button { } label: { Label("Set up a semester", systemImage: "sparkles") }.buttonStyle(.primary(fullWidth: true))
                    HStack {
                        RoundIconButton(symbol: "magnifyingglass", label: "Search") {}
                        RoundIconButton(symbol: "waveform", label: "Recordings") {}
                        RoundIconButton(symbol: "gearshape", label: "Settings") {}
                        RoundIconButton(symbol: "plus", label: "Add", filled: true) {}
                    }
                }
                .card()

                VStack(alignment: .leading, spacing: 14) {
                    CardTitle(text: "Fields", symbol: "character.cursor.ibeam")
                    InputField(label: "Term name", text: $name, prompt: "Winter 2027")
                    InputField(label: "Notes", text: $notes, prompt: "Anything to remember", axis: .vertical)
                    FlowRow {
                        Chip(text: "Homework", symbol: "pencil.line", tint: AssignmentKind.homework.color)
                        Chip(text: "Exam", symbol: "graduationcap", tint: AssignmentKind.exam.color)
                        Chip(text: "Archived")
                        CountdownPill(countdown: .init(short: "4d", tone: .calm))
                        CountdownPill(countdown: .init(short: "2d", tone: .soon))
                        CountdownPill(countdown: .init(short: "Today", tone: .urgent))
                    }
                }
                .card()

                EmptyStateView(symbol: "checkmark.seal", title: "All caught up", message: "Nothing due this week. Enjoy it.")
                    .card()

                Text("Type sizes").font(.caption).foregroundStyle(Theme.muted)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Display 32").displayFont(32)
                    Text("Display 22").displayFont(22)
                    Text("Body text, 17 points, in the system font.").font(.body)
                    Text("Secondary text in the muted ink.").font(.subheadline).foregroundStyle(Theme.muted)
                }
                .foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .paperBackground()
        .navigationTitle("Design gallery")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The data layer, live: what's loaded and a few real rows to tap.
    private var data: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Your data", symbol: "externaldrive")
            Text("\(store.classes.count) classes · \(store.assignments.count) assignments · \(store.terms.count) terms · \(store.templates.count) templates")
                .font(.subheadline).foregroundStyle(Theme.ink)
            Text(store.offline ? "Offline: showing the copy saved on this \(Device.name)"
                 : store.loadedAt.map { "Loaded \($0.formatted(date: .omitted, time: .shortened))" } ?? "Not loaded yet")
                .font(.caption).foregroundStyle(store.offline ? Theme.danger : Theme.muted)
            ForEach(store.visibleAssignments.filter { !$0.isDone }.sorted { $0.due_date < $1.due_date }.prefix(3)) { a in
                AssignmentRow(data: store.row(a), onStatus: { s in Task { await store.setStatus(a.id, s) } })
            }
            Button { Task { await store.load() } } label: { Label("Reload", systemImage: "arrow.clockwise") }
                .buttonStyle(.ghost)
        }
        .card()
    }

    private var palettes: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Palette", symbol: "paintpalette")
            Picker("Appearance", selection: $appearance.mode) {
                ForEach(PaletteStore.Mode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            FieldLabel("Light")
            swatches(PaletteStore.lightChoices, selected: $appearance.lightId)
            FieldLabel("Dark")
            swatches(PaletteStore.darkChoices, selected: $appearance.darkId)
            FieldLabel("Titles")
            Picker("Display font", selection: $appearance.font) {
                ForEach(DisplayFont.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        .card()
    }

    private func swatches(_ list: [Palette], selected: Binding<String>) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(list) { p in
                    Button { selected.wrappedValue = p.id } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: 0) {
                                ForEach([p.colors.paper, p.colors.surface, p.colors.accent, p.colors.bloom, p.colors.ink], id: \.self) {
                                    Color(hex: $0)
                                }
                            }
                            .frame(width: 84, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(selected.wrappedValue == p.id ? Theme.accent : Theme.line, lineWidth: selected.wrappedValue == p.id ? 2.5 : 1))
                            Text(p.name).font(.caption2.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(1)
                        }
                        .frame(width: 88)
                    }
                    .buttonStyle(PressableStyle(scale: 0.95))
                }
            }
            .padding(.vertical, 2)
        }
    }

    static let sampleRows: [AssignmentRowData] = [
        .init(id: "1", title: "Problem set 4: eigenvalues and diagonalization", kind: .homework, status: .inProgress,
              className: "Linear Algebra", classColor: "#2D6E6A", dateText: "Thu, Jan 14", timeText: "11:59 PM",
              subtasksDone: 2, subtasksTotal: 5, files: 1, progress: 40),
        .init(id: "2", title: "Midterm 1", kind: .exam, status: .notStarted, className: "Organic Chemistry", classColor: "#B5603E",
              dateText: "Mon, Jan 18", timeText: "9:00 AM", countdown: .init(short: "4d", tone: .calm)),
        .init(id: "3", title: "Read chapter 6", kind: .reading, status: .done, className: "Western Civ", classColor: "#85608F",
              dateText: "Tue, Jan 12"),
    ]
}
