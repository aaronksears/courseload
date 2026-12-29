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
    @State private var hover = false
    func body(content: Content) -> some View {
        let on = nav.picked == a.id
        content
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(on ? Ink.accent : hover ? Ink.accent.opacity(0.45) : .clear, lineWidth: on ? 2 : 1) }
            .contentShape(.rect).onHover { hover = $0 }
            .onTapGesture { nav.picked = a.id; nav.open = a.id }
            .popover(isPresented: Binding(get: { nav.open == a.id }, set: { if !$0, nav.open == a.id { nav.open = nil } }), arrowEdge: edge) {
                WorkDetail(id: a.id).environment(nav).padding(22).frame(width: 360).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
            }
            .contextMenu { WorkMenu(a: a, undo: nav.undo) }
            .accessibilityElement(children: .contain).accessibilityAction(named: "Open") { nav.open = a.id }
    }
}

/// An assignment on one wide line.
struct WideRow: View {
    var a: Assignment
    var body: some View {
        let k = Store.shared.klass(a.class_id), late = !a.isDone && a.due_date < Day.today
        HStack(spacing: 11) {
            ProgressRing(assignment: a, color: Color(hex: k?.color), size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title).fontWeight(.semibold).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink).lineLimit(2)
                Text(k?.name ?? "").font(.callout).foregroundStyle(Ink.quiet).lineLimit(1)
            }
            Spacer(minLength: 8)
            if a.effectiveProgress > 0, !a.isDone { Text("\(a.effectiveProgress)%").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).fixedSize() }
            Text(late ? "Due " + Day.inline(a.due_date) : a.isDone ? "Done" : a.due_date != a.plannedDate ? "Due " + Day.inline(a.due_date) : Day.time(a.due_time) ?? "Any time")
                .font(.callout.monospacedDigit()).foregroundStyle(late ? Ink.late : Ink.quiet).frame(minWidth: 92, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 9).background(Ink.row, in: .rect(cornerRadius: 11))
        .modifier(OpensWork(a: a))
    }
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
