import SwiftUI

/// A page's big title and the line under it.
struct PageHead: View {
    var title: String, line: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 40, weight: .bold)).tracking(-0.6).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text(line).font(.title3).foregroundStyle(Ink.quiet).contentTransition(.numericText())
        }
    }
}

struct Panel<C: View>: View {
    var title: String
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink).padding(.leading, 4).accessibilityAddTraits(.isHeader)
            content
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .topLeading).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }
}

/// Click to open an assignment's pop-up beside it, with the same outline and menu everywhere.
struct OpensWork: ViewModifier {
    @Environment(Navigator.self) private var nav
    var a: Assignment, edge: Edge = .trailing
    /// Its own name, where the same assignment is on the page twice.
    var key: String?
    var give: (() -> Void)?
    func body(content: Content) -> some View {
        let id = key ?? a.id
        content
            .modifier(Outline(on: nav.picked == id)).contentShape(.rect)
            .onTapGesture { nav.look(a.id, key: id) }
            .modifier(WorkPopover(a: a, key: id, edge: edge))
            .contextMenu {
                if let give { Button("Give It a Time", action: give); Divider() }
                WorkMenu(a: a, nav: nav, key: id)
            }
            .accessibilityElement(children: .contain).accessibilityAction(named: "Open") { nav.look(a.id, key: id) }
    }
}

/// The see-through pop-up beside an assignment.
struct WorkPopover: ViewModifier {
    @Environment(Navigator.self) private var nav
    var a: Assignment, key: String, edge: Edge
    func body(content: Content) -> some View {
        content.popover(isPresented: Binding(get: { nav.open == key }, set: { if !$0, nav.open == key { nav.open = nil } }), arrowEdge: edge) {
            WorkDetail(id: a.id).environment(nav).buttonStyle(ClearGlass()).padding(22).frame(width: 360).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        }
    }
}

/// An assignment on one wide line.
struct WideRow: View {
    var a: Assignment
    /// On a class's own page: its type instead of the class's name.
    var inClass = false
    /// In a list of many days: the day it's due, whatever day it's planned for.
    var dated = false
    var key: String?
    var body: some View {
        let k = Store.shared.klass(a.class_id), late = !a.isDone && a.due_date < Day.today
        HStack(spacing: 11) {
            ProgressRing(assignment: a, color: Ink.tint(k?.color), size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).fontWeight(.semibold).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink).lineLimit(2)
                Text(inClass ? a.kind.label : k?.name ?? "").font(.callout).foregroundStyle(Ink.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            if a.effectiveProgress > 0 || a.workStatus == .inProgress, !a.isDone { Text(a.effectiveProgress > 0 ? "\(a.effectiveProgress)%" : "Started").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).fixedSize() }
            Text(late ? "Due " + Day.inline(a.due_date) : dated ? Day.pretty(a.due_date) + (Day.time(a.due_time).map { ", " + $0 } ?? "") : a.isDone ? "Done" : a.due_date != a.plannedDate ? "Due " + Day.inline(a.due_date) : Day.time(a.due_time) ?? "Any time")
                .font(.callout.monospacedDigit()).foregroundStyle(late ? Ink.late : Ink.quiet).frame(minWidth: 92, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 9).background(Ink.row, in: .rect(cornerRadius: 11))
        .modifier(OpensWork(a: a, key: key))
    }
}

/// A round glass button with an icon.
struct RoundButton: View {
    var name: String, symbol: String, help: String?, act: () -> Void
    init(_ name: String, _ symbol: String, help: String? = nil, act: @escaping () -> Void) { self.name = name; self.symbol = symbol; self.help = help; self.act = act }
    var body: some View {
        Button(name, systemImage: symbol, action: act).labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.ink).frame(width: 36, height: 36).contentShape(.circle).modifier(Lift(.circle)).help(help ?? name)
    }
}
/// The three-dot button and its menu.
struct RoundMenu<C: View>: View {
    var name: String
    @ViewBuilder var items: C
    var body: some View {
        Menu { items } label: { Image(systemName: "ellipsis").foregroundStyle(Ink.ink).frame(width: 36, height: 36) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).modifier(Lift(.circle)).accessibilityLabel(name).help(name)
    }
}
/// A line in a panel that opens something: an icon, a name, a detail, and something at the end.
struct OpenRow: View {
    var symbol: String, title: String, detail = "", end = "", quiet = false, on = false, act: () -> Void
    var body: some View {
        Button(action: act) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(quiet ? Ink.quiet : Ink.accent).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(quiet ? Ink.quiet : Ink.ink).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1) }
                }
                Spacer(minLength: 8)
                Text(end).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).fixedSize()
            }
            .padding(.horizontal, 12).padding(.vertical, 9).background(Ink.row, in: .rect(cornerRadius: 11)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline(on: on))
    }
}
/// How many days until a test, in its class's color.
struct DayCount: View {
    var days: Int, color: String?, size: CGFloat = 46
    var body: some View {
        ZStack { Circle().fill(Ink.tint(color).opacity(0.24)); Text("\(max(0, days))").font(.system(size: size * 0.44, weight: .bold).monospacedDigit()).foregroundStyle(Ink.ink) }.frame(width: size, height: size).accessibilityHidden(true)
    }
    static func words(_ n: Int) -> String { n < 0 ? "\(-n) day\(n == -1 ? "" : "s") ago" : n == 0 ? "Today" : n == 1 ? "Tomorrow" : "In \(n) days" }
}

struct TodoLine: View {
    @ObservedObject private var store = Store.shared
    var todo: Todo
    var showDay = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { Task { await store.updateTodo(todo.id, ["status": todo.isDone ? "not_started" : "done"]) } } label: {
                Image(systemName: todo.isDone ? "checkmark.square.fill" : "square").font(.system(size: 14)).foregroundStyle(todo.isDone ? Ink.accent : Ink.quiet)
            }
            .buttonStyle(.plain).accessibilityLabel(todo.isDone ? "Done" : "Not done")
            Text(todo.title).strikethrough(todo.isDone).foregroundStyle(todo.isDone ? Ink.quiet : Ink.ink)
            Spacer(minLength: 0)
            if showDay, let d = todo.date { Text(Day.pretty(d)).font(.callout).foregroundStyle(todo.isLate ? Ink.late : Ink.quiet) }
        }
        .padding(.horizontal, 6).padding(.vertical, 3).contentShape(.rect)
        .contextMenu {
            Button("Today") { Task { await store.updateTodo(todo.id, ["date": Day.today]) } }
            Button("Tomorrow") { Task { await store.updateTodo(todo.id, ["date": Day.add(1, to: Day.today)]) } }
            Button("Any Day") { Task { await store.updateTodo(todo.id, ["date": nil]) } }
            Divider()
            Button("Delete", role: .destructive) { Task { await store.deleteTodo(todo.id) } }
        }
    }
}

/// Things to do outside school. With a day, only that day's; without, everything open.
struct TodoPanel: View {
    @ObservedObject private var store = Store.shared
    var day: String?
    @State private var text = ""
    var body: some View {
        Panel(title: "To do") {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(day.map { Todo.on($0, store.todos) } ?? Todo.open(store.todos)) { TodoLine(todo: $0, showDay: day == nil) }
                TextField("Add a to-do", text: $text, prompt: Text("")).textFieldStyle(.plain).foregroundStyle(Ink.ink).modifier(Hint(text: "Add a to-do", empty: text.isEmpty))
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .onSubmit { let t = text.trimmingCharacters(in: .whitespaces); text = ""; if !t.isEmpty { Task { if await !store.createTodo(t, date: day) { text = t } } } }
            }
        }
    }
}
