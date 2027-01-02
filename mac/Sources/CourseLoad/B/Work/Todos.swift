import SwiftUI

/// One to-do: tick it, click its words to change them, click its day to move it, drag it to reorder.
struct TodoLine: View {
    @ObservedObject private var store = Store.shared
    var todo: Todo
    /// Has room for its day at the end of the line.
    var showDay = false
    /// The week lifts and moves its lines itself. Told when the words are being changed, so they can be selected.
    var lifts = false
    var renaming: (Bool) -> Void = { _ in }
    @State private var hover = false
    @State private var over = false
    @State private var dating = false
    @State private var editing = false
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button { Task { await store.updateTodo(todo.id, ["status": todo.isDone ? "not_started" : "done"]) } } label: {
                Image(systemName: todo.isDone ? "checkmark.square.fill" : "square").font(.system(size: 14)).foregroundStyle(todo.isDone ? Ink.accent : Ink.quiet).contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain).accessibilityLabel(todo.title).accessibilityValue(todo.isDone ? "Done" : "Not done")
            if editing {
                TextField("To-do", text: $text, axis: .vertical).textFieldStyle(.plain).foregroundStyle(Ink.ink).focused($typing)
                    .onSubmit(save).onExitCommand { editing = false }.onChange(of: typing) { if !$1 { save() } }.onAppear { typing = true }
                    // Now and then the field isn't ready to take the cursor yet, so it asks again.
                    .task { for _ in 0..<6 where !typing { typing = true; try? await Task.sleep(for: .milliseconds(50)) } }
            } else {
                Text(todo.title).strikethrough(todo.isDone).foregroundStyle(todo.isDone ? Ink.quiet : Ink.ink).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect).pointerStyle(.horizontalText).onTapGesture(perform: rename).help("Click to edit")
            }
            if showDay, !editing {
                if let d = todo.date {
                    Button { dating = true } label: { Text(Day.pretty(d)).font(.callout.monospacedDigit()).foregroundStyle(todo.isLate ? Ink.late : Ink.quiet).padding(.horizontal, 6).background(Ink.ink.opacity(hover ? 0.08 : 0), in: .capsule).contentShape(.capsule) }.buttonStyle(.plain).help("Change the day").padding(.trailing, -6)
                } else {
                    Button { dating = true } label: { Image(systemName: "calendar").font(.system(size: 12)).foregroundStyle(Ink.quiet).padding(.horizontal, 6).padding(.vertical, 2).background(Ink.ink.opacity(0.08), in: .capsule).contentShape(.capsule) }.buttonStyle(.plain).help("Give it a day").padding(.trailing, -6).opacity(hover || dating ? 1 : 0).accessibilityLabel("Give it a day")
                }
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(Ink.ink.opacity(hover && !editing ? 0.05 : 0), in: .rect(cornerRadius: 8)).background(editing ? Ink.row : .clear, in: .rect(cornerRadius: 8))
        .overlay { if editing { RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.accent, lineWidth: 2) } }
        .overlay(alignment: .top) { if over { Capsule().fill(Ink.accent).frame(height: 3).offset(y: -3) } }
        .contentShape(.rect).onHover { hover = $0 }
        .popover(isPresented: $dating, arrowEdge: .trailing) { MonthGrid(chosen: todo.date ?? "") { dating = false; day($0) }.buttonStyle(ClearGlass()) }
        .modifier(Drags(id: todo.dragId, title: todo.title, on: !editing && !lifts)).onChange(of: editing) { renaming($1) }
        .dropDestination(for: String.self) { s, _ in Self.dropped(s, before: todo.id) } isTargeted: { over = $0 }
        .contextMenu {
            Button("Rename", action: rename)
            Divider()
            Button("Today") { day(Day.today) }
            Button("Tomorrow") { day(Day.add(1, to: Day.today)) }
            Button("Choose a Day…") { dating = true }
            Button("Any Day") { day(nil) }.disabled(todo.date == nil)
            Divider()
            Button("Delete", role: .destructive) { Task { await store.removeTodo(todo) } }
        }
        .accessibilityAction(named: "Rename", rename).accessibilityAction(named: "Delete") { Task { await store.removeTodo(todo) } }
    }
    private func rename() { text = todo.title; editing = true }
    private func save() {
        guard editing else { return }
        editing = false
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty, t != todo.title { Task { await store.updateTodo(todo.id, ["title": t]) } }
    }
    private func day(_ d: String?) { Task { await store.updateTodo(todo.id, ["date": d]) } }

    /// A to-do dropped on another goes in front of it. Anything else dropped here isn't ours.
    static func dropped(_ s: [String], before other: String?, day: String? = nil) -> Bool {
        guard let id = s.first?.split(separator: ":", maxSplits: 1), id.count == 2, id[0] == "todo", Store.shared.todos.contains(where: { $0.id == id[1] }) else { return false }
        let me = String(id[1])
        Task { await Store.shared.moveTodo(me, before: other, day: day) }
        return true
    }
    private struct Drags: ViewModifier {
        var id: String, title: String, on: Bool
        func body(content: Content) -> some View {
            if on { content.draggable(id) { Text(title).foregroundStyle(Ink.ink).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 6).background(Ink.row, in: .capsule) } } else { content }
        }
    }
}

/// Things to do outside school. With a day, only that day's; without, everything, the finished ones folded away.
struct TodoPanel: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var folds = Folds.shared
    var day: String?
    @State private var text = ""
    @State private var when: String?
    @State private var dating = false
    @State private var over = false
    private static let finished = "todo:finished"

    var body: some View {
        let open = day.map { Todo.on($0, store.todos) } ?? Todo.open(store.todos), done = day == nil ? Todo.done(store.todos) : [], shut = !folds.shut.contains(Self.finished) // folded until you open it
        Panel(title: "To do") {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(open) { TodoLine(todo: $0, showDay: day == nil) }
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.quiet).frame(width: 15)
                    TextField("Add a to-do", text: $text, prompt: Text("")).textFieldStyle(.plain).foregroundStyle(Ink.ink).modifier(Hint(text: "Add a to-do", empty: text.isEmpty)).onSubmit(add)
                    if day == nil, when != nil || !text.isEmpty {
                        Button { dating = true } label: { HStack(spacing: 4) { Image(systemName: "calendar"); if let when { Text(Day.pretty(when)) } }.font(.callout).foregroundStyle(when == nil ? Ink.quiet : Ink.accent).padding(.horizontal, 7).padding(.vertical, 2).background(Ink.ink.opacity(0.08), in: .capsule) }
                            .buttonStyle(.plain).help("Pick its day").accessibilityLabel("Day").accessibilityValue(when.map(Day.pretty) ?? "Any day")
                            .popover(isPresented: $dating, arrowEdge: .trailing) { MonthGrid(chosen: when ?? "") { dating = false; when = $0 }.buttonStyle(ClearGlass()) }
                    }
                }
                .padding(.horizontal, 6).padding(.vertical, 5).contentShape(.rect)
                .overlay(alignment: .top) { if over { Capsule().fill(Ink.accent).frame(height: 3).offset(y: -2) } }
                .dropDestination(for: String.self) { s, _ in TodoLine.dropped(s, before: nil, day: day) } isTargeted: { over = $0 }
                if !done.isEmpty {
                    FoldHead(key: Self.finished, all: [Self.finished], count: done.count, shut: shut) { Text("Finished").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet) }.padding(.horizontal, 6).padding(.top, 14).padding(.bottom, 5)
                    if !shut { ForEach(done.prefix(30)) { TodoLine(todo: $0, showDay: true) } }
                }
            }
            // The boxes line up under the heading; the highlight reaches a little past it.
            .padding(.horizontal, -3)
        }
    }
    private func add() {
        let t = text.trimmingCharacters(in: .whitespaces), d = day ?? when
        text = ""; when = nil
        if !t.isEmpty { Task { if await !store.createTodo(t, date: d) { text = t; when = d } } }
    }
}
