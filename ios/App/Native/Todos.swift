import SwiftUI

// The to-do list, for things outside school (the web's components/Todos.jsx and lib/todos.js).
// Private to each person: shared schedules never include it.

struct Todo: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    /// The day it shows on in Week and Day; nil = any time.
    var date: String?
    var status: String

    var workStatus: WorkStatus { WorkStatus(rawValue: status) ?? .notStarted }
    var isDone: Bool { status == "done" }
    var isLate: Bool { !isDone && date.map { $0 < Day.today } == true }

    /// Same order as lib/todos.js: by day, undated last, and otherwise as they were added.
    static func open(_ list: [Todo]) -> [Todo] { sorted(list.filter { !$0.isDone }) { ($0.date ?? "9999") < ($1.date ?? "9999") } }
    static func done(_ list: [Todo]) -> [Todo] { sorted(list.filter(\.isDone)) { ($0.date ?? "") > ($1.date ?? "") } }
    static func on(_ day: String, _ list: [Todo]) -> [Todo] {
        let mine = list.filter { $0.date == day }
        return mine.filter { !$0.isDone } + mine.filter(\.isDone)
    }
    /// Unfinished ones that aren't on the days shown: other weeks, and any time.
    static func other(_ list: [Todo], days: [String]) -> [Todo] { open(list).filter { t in t.date.map { !days.contains($0) } ?? true } }
    /// Assignments and to-dos drag side by side in Week, so a to-do's drag id is marked.
    var dragId: String { "todo:\(id)" }
    private static func sorted(_ list: [Todo], _ before: (Todo, Todo) -> Bool) -> [Todo] {
        list.enumerated().sorted { a, b in
            before(a.element, b.element) || (!before(b.element, a.element) && a.offset < b.offset)
        }.map(\.element)
    }
}

/// Tap the ring to mark progress, or the title to change it.
private struct TodoRow: View {
    var todo: Todo
    var showDate = false
    var onEdit: () -> Void
    @EnvironmentObject var store: Store

    var body: some View {
        HStack(spacing: 2) {
            StatusRing(status: todo.workStatus, size: 22) { s in Task { await store.updateTodo(todo.id, ["status": s.rawValue]) } }
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(todo.title).font(.subheadline.weight(.semibold))
                        .strikethrough(todo.isDone)
                        .foregroundStyle(Theme.ink.opacity(todo.isDone ? 0.5 : 1))
                        .multilineTextAlignment(.leading)
                    if showDate, let d = todo.date {
                        Text(Day.pretty(d)).font(.caption.weight(todo.isLate ? .semibold : .regular))
                            .foregroundStyle(todo.isLate ? Theme.danger : Theme.ink.opacity(0.6))
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Double-tap to change")
        }
        .padding(.trailing, 10)
        .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// To-dos as rows, with the sheet that changes one.
struct TodoRows: View {
    var list: [Todo]
    var showDate = false
    /// Set in Week: hold a row and drag it onto a day. Told when a drag starts and ends.
    var onDrag: ((Bool) -> Void)?
    /// A finger is swiping between days, so lifting it on a row doesn't open the row.
    var swiping = false
    @State private var editing: Todo?

    var body: some View {
        VStack(spacing: 6) {
            ForEach(list) { t in
                let row = TodoRow(todo: t, showDate: showDate) { if !swiping { editing = t } }
                if let onDrag {
                    row.draggable(t.dragId) {
                        Text(t.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .frame(width: 200, alignment: .leading)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onAppear { onDrag(true) }
                            .onDisappear { onDrag(false) }
                    }
                } else {
                    row
                }
            }
        }
        .sheet(item: $editing) { TodoSheet(todo: $0) }
    }
}

private struct AddTodoField: View {
    /// The day it goes on; nil offers a day to pick.
    var day: String?
    var onClose: (() -> Void)?
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var picked: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    private var ready: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty && !saving }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                TextField("New to-do", text: $title, prompt: Text("Add a to-do").foregroundStyle(Theme.ink.opacity(0.45)))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(add)
                    .modifier(InputFieldStyle(focused: focused))
                if day == nil {
                    RoundIconButton(symbol: picked == nil ? "calendar.badge.plus" : "calendar.badge.minus",
                                    label: picked == nil ? "Pick a day" : "No day") {
                        withAnimation(.snappy) { picked = picked == nil ? Day.today : nil }
                    }
                }
                RoundIconButton(symbol: "plus", label: "Add to-do", filled: ready, action: add).disabled(!ready)
            }
            if let picked {
                DatePicker("Day", selection: Binding(get: { Day.date(picked) ?? Date() }, set: { self.picked = Day.string($0) }),
                           displayedComponents: .date)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            }
        }
        .onAppear { if onClose != nil { focused = true } }
        .onChange(of: focused) { if !focused && title.isEmpty && !saving { onClose?() } }
    }

    private func add() {
        guard ready else { return }
        saving = true
        Task {
            if await store.createTodo(title, date: day ?? picked) { title = ""; picked = nil }
            saving = false
        }
    }
}

/// Week and Day: one day's to-dos, with a small button to add another.
struct DayTodos: View {
    var day: String
    var onDrag: ((Bool) -> Void)?
    var swiping = false
    @EnvironmentObject var store: Store
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TodoRows(list: Todo.on(day, store.todos), onDrag: onDrag, swiping: swiping)
            if adding {
                AddTodoField(day: day) { adding = false }
            } else {
                Button { adding = true } label: {
                    Label("To-do", systemImage: "plus").font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.ink.opacity(0.6))
                        .padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add a to-do")
            }
        }
    }
}

/// Home: the whole list.
struct TodoCard: View {
    @EnvironmentObject var store: Store
    @State private var showDone = false

    var body: some View {
        let done = Todo.done(store.todos)
        VStack(alignment: .leading, spacing: Space.heading) {
            SectionTitle("To-do")
            AddTodoField()
            VStack(spacing: 6) {
                TodoRows(list: Todo.open(store.todos), showDate: true)
                if !done.isEmpty {
                    Button { withAnimation(.snappy) { showDone.toggle() } } label: {
                        Text(showDone ? "Hide done" : "Show \(done.count) done")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showDone { TodoRows(list: done, showDate: true) }
                }
            }
        }
    }
}

private struct TodoSheet: View {
    @State var todo: Todo
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    InputField(label: "To-do", text: $todo.title, axis: .vertical)
                    Toggle("On a day", isOn: Binding(get: { todo.date != nil }, set: { todo.date = $0 ? Day.today : nil }).animation(.snappy))
                        .tint(Theme.accent)
                    if let d = todo.date {
                        DatePicker("Day", selection: Binding(get: { Day.date(d) ?? Date() }, set: { todo.date = Day.string($0) }),
                                   displayedComponents: .date)
                    }
                    Button { run { await store.deleteTodo(todo.id) } } label: { Label("Delete", systemImage: "trash") }
                        .buttonStyle(.danger(fullWidth: true))
                }
                .font(.body).foregroundStyle(Theme.ink)
                .padding(20)
            }
            .background(Theme.surface)
            .navigationTitle("To-do")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { run { await store.updateTodo(todo.id, ["title": todo.title, "date": todo.date]) } }
                        .disabled(saving || todo.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.surface)
    }

    private func run(_ change: @escaping () async -> Bool) {
        saving = true
        Task {
            if await change() { dismiss() }
            saving = false
        }
    }
}
