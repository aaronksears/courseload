import SwiftUI

/// Every assignment in one place: how heavy the next weeks are, then a list or a month.
struct AssignmentsPage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @AppStorage("b.assignments.class") private var only = ""
    @FocusState private var focused: Bool

    var body: some View {
        let klass = store.visibleClasses.contains { $0.id == only } ? only : "", work = store.visibleAssignments.filter { klass.isEmpty || $0.class_id == klass }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom, spacing: 10) {
                    PageHead(title: "Assignments", line: Workload.line(work, today: Day.today))
                    Spacer()
                    AssignmentTools()
                    GlassMenu(label: store.klass(klass)?.name ?? "All classes", size: 13, weight: .medium, items: [.init(id: "", title: "All classes", symbol: "square.stack", on: klass.isEmpty)] + store.visibleClasses.map { .init(id: $0.id, title: $0.name, symbol: "book.closed", on: klass == $0.id) }, height: 36) { only = $0 }
                }
                if !work.isEmpty { WorkloadChart(work: work) }
                AssignmentParts(classId: klass.isEmpty ? nil : klass)
            }
            .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24)
        }
        .scrollIndicators(.never).modifier(EdgeFade())
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
    }
}

/// List or month, and how the list is sorted. The same choice everywhere.
struct AssignmentTools: View {
    @AppStorage("b.assignments.view") private var view = "list"
    @AppStorage("b.assignments.sort") private var sort = "due"
    @AppStorage("b.assignments.down") private var down = false
    var body: some View {
        Segments(items: [("list", "List"), ("month", "Month")], choice: view, name: "View") { view = $0 }.frame(width: 170)
        if view == "list" {
            RoundMenu(name: "Sort") {
                Picker("Sort by", selection: $sort) { ForEach(WorkSort.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) } }.pickerStyle(.inline)
                Divider()
                Toggle("Reverse Order", isOn: $down)
            }
        }
    }
}
/// The same controls on a class's page, with a way to add one.
struct AssignmentBar: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    var classId: String
    var body: some View {
        HStack(spacing: 10) {
            AssignmentTools()
            Text(Workload.line(store.assignments.filter { $0.class_id == classId }, today: Day.today)).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1).padding(.leading, 4)
            Spacer()
            Button("New Assignment…") { nav.adding = true }
        }
    }
}

struct AssignmentParts: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var folds = Folds.shared
    @AppStorage("b.assignments.view") private var view = "list"
    @AppStorage("b.assignments.sort") private var sort = "due"
    @AppStorage("b.assignments.down") private var down = false
    /// One class's, or everything in the semester on screen.
    var classId: String?

    var body: some View {
        let work = classId.map { c in store.assignments.filter { $0.class_id == c } } ?? store.visibleAssignments
        if work.isEmpty {
            Panel(title: "No assignments yet") {
                Text("Add one here, or import a list from a class's page.").foregroundStyle(Ink.quiet).padding(.leading, 4)
                Button("New Assignment…") { nav.adding = true }.controlSize(.large)
            }
        } else if view == "month" { MonthPanel(work: work) } else {
            let by = WorkSort(rawValue: sort) ?? .due, groups = WorkSort.groups(work, by: by, down: down, today: Day.today), keys = groups.map { "work:" + $0.name }
            VStack(spacing: 14) {
                ForEach(groups, id: \.name) { g in
                    // Finished ones start folded: they're here to look up, not to do.
                    let key = "work:" + g.name, shut = folds.shut.contains(key) != (g.name == "Done")
                    VStack(alignment: .leading, spacing: 10) {
                        FoldHead(key: key, all: keys, count: g.work.count, shut: shut) { Text(g.name).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink) }.padding(.horizontal, 4)
                        if !shut { LazyVStack(spacing: 10) { ForEach(g.work) { WideRow(a: $0, inClass: classId != nil, dated: true) } } }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .topLeading).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
                }
            }
        }
    }
}

/// Four weeks from this Sunday, a block for each unfinished assignment on the day it's due.
private struct WorkloadChart: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    var work: [Assignment]
    private static let most = 5

    var body: some View {
        let today = Day.today, start = Day.weekStart(today), days = Workload.days(work, from: start, count: 28), used = Set(days.flatMap { $0.map(\.class_id) })
        Panel(title: "Next four weeks") {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<28, id: \.self) { i in
                    let day = Day.add(i, to: start), list = days[i]
                    DayStack(day: day, list: list, most: Self.most, today: today) { nav.week = Day.weekStart(day); nav.go(.week) }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 14) { ForEach(store.visibleClasses.filter { used.contains($0.id) }) { k in HStack(spacing: 5) { Circle().fill(Ink.tint(k.color)).frame(width: 8, height: 8); Text(k.name).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1) } } }
                .padding(.top, 17).padding(.trailing, 18).padding(.leading, 200)
        }
    }
}
private struct DayStack: View {
    var day: String, list: [Assignment], most: Int, today: String, open: () -> Void
    @State private var hover = false
    var body: some View {
        let shown = list.count > most ? most - 1 : list.count
        Button(action: open) {
            VStack(spacing: 5) {
                VStack(spacing: 2) {
                    if list.count > most { Text("+\(list.count - shown)").font(.system(size: 10, weight: .semibold).monospacedDigit()).foregroundStyle(Ink.quiet).frame(height: 13) }
                    ForEach(list.prefix(shown)) { a in RoundedRectangle(cornerRadius: 4).fill(Ink.tint(Store.shared.klass(a.class_id)?.color)).frame(height: 13) }
                }
                .frame(height: 74, alignment: .bottom)
                Text(Day.format(day, "d")).font(.caption.monospacedDigit()).fontWeight(day == today ? .bold : .regular).foregroundStyle(day == today ? Ink.accent : Ink.quiet).fixedSize()
            }
            .frame(maxWidth: .infinity).opacity(day < today ? 0.55 : 1).padding(.top, 3).background(hover ? Ink.ink.opacity(0.06) : .clear, in: .rect(cornerRadius: 7)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .help(([Day.format(day, "EEEEMMMMd")] + (list.isEmpty ? ["Nothing due"] : list.map(\.title))).joined(separator: "\n"))
        .accessibilityLabel("\(Day.format(day, "EEEEMMMMd")), \(list.isEmpty ? "nothing" : "\(list.count)") due").accessibilityHint("Opens that week")
    }
}

/// A month of due dates.
private struct MonthPanel: View {
    @Environment(Navigator.self) private var nav
    var work: [Assignment]
    @State private var month = String(Day.today.prefix(7)) + "-01"
    @State private var turn = 1

    var body: some View {
        let byDay = Dictionary(grouping: work, by: \.due_date), start = Day.weekStart(month), next = Workload.month(month, 1), weeks = (Day.between(start, next) + 6) / 7
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(Day.format(month, "MMMMyyyy")).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 4).contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                Spacer()
                if month.prefix(7) != Day.today.prefix(7) { Button("This Month") { go(String(Day.today.prefix(7)) + "-01") } }
                RoundButton("Earlier Month", "chevron.left") { go(Workload.month(month, -1)) }
                RoundButton("Later Month", "chevron.right") { go(next) }
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow { ForEach(0..<7, id: \.self) { Text(Day.format(Day.add($0, to: start), "EEE")).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 9) } }
                ForEach(0..<weeks, id: \.self) { w in
                    GridRow { ForEach(0..<7, id: \.self) { d in let day = Day.add(w * 7 + d, to: start); MonthCell(day: day, list: (byDay[day] ?? []).sorted(by: WeekPlan.order), inside: day.prefix(7) == month.prefix(7)) } }
                }
            }
            .id(month).transition(.opacity)
        }
        .animation(.easeOut(duration: 0.18), value: month)
        .padding(14).frame(maxWidth: .infinity, alignment: .topLeading).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }
    private func go(_ m: String) { nav.open = nil; month = m }
}
private struct MonthCell: View {
    @Environment(Navigator.self) private var nav
    var day: String, list: [Assignment], inside: Bool
    var body: some View {
        let shown = list.count > 3 ? 2 : list.count, today = day == Day.today
        VStack(alignment: .leading, spacing: 2) {
            Text(Day.format(day, "d")).font(.callout.monospacedDigit().weight(.semibold)).foregroundStyle(today ? Ink.onAccent : inside ? Ink.ink : Ink.quiet)
                .frame(minWidth: 22, minHeight: 20).background { if today { Capsule().fill(Ink.accent) } }.padding(.leading, today ? 3 : 0)
            ForEach(list.prefix(shown)) { a in
                HStack(spacing: 5) {
                    Circle().fill(Ink.tint(Store.shared.klass(a.class_id)?.color)).frame(width: 7, height: 7)
                    Text(a.title).font(.system(size: 11.5, weight: .medium)).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 5).frame(height: 19).modifier(OpensWork(a: a, key: "month:" + a.id)).help(a.title)
            }
            if list.count > shown {
                Button("\(list.count - shown) more") { nav.day = day; nav.week = Day.weekStart(day); nav.go(.week) }.buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet).padding(.leading, 5).pointerStyle(.link).help(list.dropFirst(shown).map(\.title).joined(separator: "\n"))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4).padding(.vertical, 5).frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity, alignment: .topLeading)
        .background(Ink.row.opacity(inside ? 1 : 0.45), in: .rect(cornerRadius: 11))
        .accessibilityElement(children: .contain).accessibilityLabel(Day.format(day, "EEEEMMMMd"))
    }
}
