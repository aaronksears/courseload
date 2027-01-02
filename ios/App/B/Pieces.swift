import SwiftUI

// What the Liquid Glass pages on iPhone are built from. Colors and backgrounds are shared with the Mac (ios/Glass).

/// A page: its background, and one column that scrolls over it.
@available(iOS 26.0, *)
struct GlassPage<C: View>: View {
    var klass: ClassInfo?
    @ViewBuilder var content: C
    @Environment(\.pad) private var pad
    @Environment(\.bare) private var bare
    @Environment(\.stage) private var stage
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) { content }.frame(maxWidth: pad && !bare ? 1180 : .infinity, alignment: .leading).padding(.horizontal, pad && !bare ? 28 : 16).frame(maxWidth: .infinity).padding(.top, pad || bare ? 4 : 14).padding(.bottom, 28) }
            .scrollIndicators(.hidden)
            .background { if let stage { EffectSky(stage: stage).ignoresSafeArea() } }
            .background { GlassBack(klass: klass) }
    }
}
struct GlassBack: View {
    var klass: ClassInfo?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.bare) private var bare
    var body: some View { if !bare { back } }
    private var back: some View {
        let dark = scheme == .dark, look = Look.shared
        return TimelineView(.everyMinute) { t in
            InkBackground(inks: .make(dark: dark, time: TimeOfDay(hour: Calendar.current.component(.hour, from: t.date)), classColor: klass?.color, palette: look.palette), scene: look.backdrop, tune: look.tune(dark: dark))
        }
        .overlay(alignment: .top) {
            // Titles sit right on the background, so the strong ones start calm as well.
            if look.backdrop.strong {
                // The seasonal ones are calm already, and their lights are up here.
                let paper = Color(0xF6F1F0, Ink.dim(0x0D0C10)), k = look.backdrop.sky == nil ? 1 : 0.3
                LinearGradient(colors: [paper.opacity(0.72 * k), paper.opacity(0.5 * k), paper.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: 300)
            }
        }
        .overlay(alignment: .bottom) {
            // Over the strong backgrounds the last stretch calms down, so the words on the tab bar stay readable.
            if look.backdrop.strong {
                let paper = Color(0xF6F1F0, Ink.dim(0x0D0C10))
                LinearGradient(stops: [.init(color: paper.opacity(0), location: 0), .init(color: paper.opacity(0.62), location: 0.5), .init(color: paper.opacity(0.8), location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 260)
            }
        }
        .ignoresSafeArea()
    }
}

/// Two columns where there's room, one under the other where there isn't.
struct GlassSides<L: View, R: View>: View {
    var side: CGFloat = 360
    @ViewBuilder var left: L
    @ViewBuilder var right: R
    @Environment(\.pad) private var pad
    @State private var wide = true
    var body: some View {
        if pad {
            (wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 22)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))) {
                VStack(alignment: .leading, spacing: 20) { left }.frame(maxWidth: .infinity, alignment: .leading)
                // A side of 0 means there's nothing for it.
                if side > 0 { VStack(alignment: .leading, spacing: 20) { right }.frame(maxWidth: wide ? side : .infinity, alignment: .leading) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: Bool.self) { $0.size.width >= 720 } action: { wide = $0 }
        } else { left; right }
    }
}

struct GlassHead: View {
    var title: String, line: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(.largeTitle, weight: .bold)).tracking(-0.5).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text(line).foregroundStyle(Look.shared.backdrop.strong ? Ink.ink : Ink.quiet).contentTransition(.numericText())
        }
    }
}

/// A heading and what's under it. Over the strong backgrounds the heading moves inside the panel, where it always reads.
struct GlassPart<C: View, E: View>: View {
    var title: String
    /// Set on a part that folds away: its heading opens and closes it.
    var open: Binding<Bool>?
    @ViewBuilder var end: E
    @ViewBuilder var content: C
    init(_ t: String, open: Binding<Bool>? = nil, @ViewBuilder end: () -> E = { EmptyView() }, @ViewBuilder content: () -> C) { title = t; self.open = open; self.end = end(); self.content = content() }
    @Environment(\.stage) private var stage
    var body: some View {
        // Snow needs a whole panel to land on, or it would cover the heading.
        let film = Look.shared.backdrop.strong || stage != nil && Look.shared.effect != .none
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) { heading; Spacer(minLength: 8); end }.padding(.horizontal, film ? 6 : 4).padding(.top, film ? 4 : 0)
            if open?.wrappedValue ?? true { content }
        }
        .padding(film ? 8 : 0).background { if film { RoundedRectangle(cornerRadius: 26).fill(Ink.sheet) } }.modifier(Perch(title))
    }
    @ViewBuilder private var heading: some View {
        let words = Text(title).font(.title3.weight(.bold)).foregroundStyle(Ink.ink)
        if let open {
            Button { withAnimation(.snappy(duration: 0.28)) { open.wrappedValue.toggle() } } label: {
                HStack(spacing: 8) { words; Image(systemName: "chevron.right").font(.subheadline.weight(.bold)).foregroundStyle(Ink.quiet).rotationEffect(.degrees(open.wrappedValue ? 90 : 0)) }.frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(.isHeader).accessibilityValue(open.wrappedValue ? "Open" : "Closed")
        } else { words.accessibilityAddTraits(.isHeader) }
    }
}

/// Rows in one rounded sheet, with a hairline between them.
struct GlassRows<D: RandomAccessCollection, R: View>: View where D.Element: Identifiable {
    var items: D, inset: CGFloat = 54
    @ViewBuilder var row: (D.Element) -> R
    var body: some View {
        VStack(spacing: 0) {
            ForEach(items) { i in
                if i.id != items.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, inset) }
                row(i)
            }
        }
        .background(Ink.row, in: .rect(cornerRadius: 20))
    }
}
struct GlassEmpty: View {
    var text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).padding(.horizontal, 16).background(Ink.row, in: .rect(cornerRadius: 20)) }
}

/// The circle on every assignment: empty until you start, then ink that rises as you get further, and a check when it's done.
/// Tap it to go from not started to in progress to done.
struct GlassRing: View {
    var a: Assignment, color: Color
    var size: CGFloat = 26
    /// How much room it takes, all of it tappable.
    var room: CGFloat = 54
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var slosh = 0.0
    @State private var pop = false
    @State private var at = CGPoint.zero
    var body: some View {
        let done = a.isDone, started = !done && (a.workStatus == .inProgress || a.effectiveProgress > 0)
        let level = done ? 1 : started ? 0.36 + 0.64 * Double(a.effectiveProgress) / 100 : 0
        Button { step() } label: {
            ZStack {
                Circle().fill(color.opacity(started ? 0.2 : 0.04))
                Pour(level: level, slosh: slosh).fill(color).clipShape(Circle()).padding(done ? 0 : 4.6)
                Circle().strokeBorder(color, lineWidth: 2.6)
                if done { Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 1).transition(.scale(scale: 0.3).combined(with: .opacity)) }
            }
            .frame(width: size, height: size).scaleEffect(pop ? 1.22 : 1).animation(.smooth(duration: 0.45), value: level)
            .frame(width: room, height: room).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGPoint.self) { let f = $0.frame(in: .global); return CGPoint(x: f.midX, y: f.midY) } action: { at = $0 }
        .onChange(of: level) {
            guard !still else { return }
            slosh = 1; pop = true
            withAnimation(.easeOut(duration: 1.1)) { slosh = 0 }
            withAnimation(.spring(duration: 0.45, bounce: 0.5)) { pop = false }
        }
        .sensoryFeedback(.success, trigger: done) { _, new in new }
        .accessibilityLabel("Progress on \(a.title)").accessibilityValue(done ? "Done" : "\(a.workStatus.label), \(a.effectiveProgress) percent")
    }
    private func step() {
        let next = a.workStatus.next, hex = Store.shared.klass(a.class_id)?.color, from = at
        Cheer.shared.touched = (from, .now)
        Task {
            if next == .done { NotificationCenter.default.post(name: .inkDrop, object: Shade.number(hex ?? "#4353C4"), userInfo: ["at": from]) }
            await Store.shared.setStatus(a.id, next)
        }
    }
}

/// One assignment on a line. Tap it to open it, hold it for more, or hold and drag it to another day.
struct GlassWork<E: View>: View {
    var a: Assignment
    /// Shows the day it's due instead of only the time.
    var dated = false
    var tap = true
    /// On its own class's page, where the class goes without saying.
    var inClass = false
    /// Says which day it's planned for, when that isn't the day it's due.
    var planned = false
    @ViewBuilder var end: E
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @Environment(\.dynamicTypeSize) private var type
    init(_ a: Assignment, dated: Bool = false, tap: Bool = true, inClass: Bool = false, planned: Bool = false, @ViewBuilder end: () -> E = { EmptyView() }) { self.a = a; self.planned = planned; self.dated = dated; self.tap = tap; self.inClass = inClass; self.end = end() }

    var body: some View {
        let k = store.klass(a.class_id), late = !a.isDone && a.due_date < Day.today, has = E.self != EmptyView.self
        HStack(spacing: 0) {
            // The button at the end stays outside: glass inside a lifted row blanks the rest of it.
            HStack(spacing: 0) {
            GlassRing(a: a, color: Ink.tint(k?.color))
            Button { if tap { router.openAssignment(a.id) } } label: {
                // With very large text, when it's due goes under the name.
                (type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.title).font(.body.weight(.semibold)).strikethrough(a.isDone).foregroundStyle(a.isDone ? Ink.quiet : Ink.ink).lineLimit(2).multilineTextAlignment(.leading)
                        Text(has ? (planned && a.plannedDate != a.due_date && a.plannedDate >= Day.today ? "Planned \(Day.format(a.plannedDate, "EEE")), due \(Day.format(a.due_date, "MMMd"))" : "Due " + Day.inline(a.due_date)) : inClass ? a.kind.label : k?.name ?? "").font(.subheadline).foregroundStyle(has && late ? Ink.late : Ink.quiet).lineLimit(1)
                    }
                    if !type.isAccessibilitySize { Spacer(minLength: 4) }
                    if !has {
                        VStack(alignment: type.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                            Text(when(late)).foregroundStyle(late ? Ink.late : Ink.quiet)
                            if !a.isDone, a.effectiveProgress > 0 { Text("\(a.effectiveProgress)%").foregroundStyle(Ink.quiet) } else if !a.isDone, a.workStatus == .inProgress { Text("Started").foregroundStyle(Ink.quiet) }
                        }
                        .font(.subheadline.monospacedDigit()).lineLimit(1).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 9).frame(minHeight: 62).contentShape(.rect)
            }
            .buttonStyle(.plain).hoverEffect(.highlight)
            }
        .contentShape(.dragPreview, .rect(cornerRadius: 18))
        .carried(a.id, a.title, Ink.tint(k?.color))
        .modifier(Menued(a: a))
            end
        }
        .padding(.trailing, 14)
    }
    private func when(_ late: Bool) -> String {
        if late { return Day.pretty(a.due_date) }
        if dated { return Day.pretty(a.due_date) }
        if a.due_date != a.plannedDate { return "Due " + Day.inline(a.due_date) }
        return Day.time(a.due_time) ?? "Any time"
    }
}
/// The menu you get by holding a row, except where holding picks it up.
private struct Menued: ViewModifier {
    var a: Assignment
    @Environment(\.lifts) private var lifts
    func body(content: Content) -> some View { if lifts { content } else { content.contextMenu { GlassWorkMenu(a: a) } } }
}
struct GlassWorkMenu: View {
    var a: Assignment
    var body: some View {
        Button("Open", systemImage: "arrow.up.forward.square") { Router.shared.openAssignment(a.id) }
        Picker("Progress", selection: Binding(get: { a.workStatus }, set: { s in Task { await Store.shared.setStatus(a.id, s) } })) { ForEach(WorkStatus.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.menu)
        Menu("Do It On", systemImage: "calendar") {
            ForEach(0..<7, id: \.self) { n in let d = Day.add(n, to: Day.today); Button(n < 2 ? Day.pretty(d) : Day.format(d, "EEEEMMMd")) { plan(d) } }
            if a.scheduled_date != nil { Divider(); Button("The Day It's Due") { plan(nil) } }
        }
    }
    private func plan(_ d: String?) { if let p = WeekPlan.move(a, to: d) { Task { await Store.shared.update(a.id, p) } } }
}

/// To-dos with a line to add one.
struct GlassTodos: View {
    var list: [Todo], day: String?
    var dated = false
    @EnvironmentObject private var store: Store
    @State private var text = ""
    @State private var editing: Todo?
    @FocusState private var typing: Bool
    var body: some View {
        VStack(spacing: 0) {
            ForEach(list) { t in
                HStack(spacing: 0) {
                    Button { Task { await store.updateTodo(t.id, ["status": t.isDone ? "not_started" : "done"]) } } label: {
                        RoundedRectangle(cornerRadius: 7).strokeBorder(t.isDone ? Ink.accent : Ink.quiet, lineWidth: 2).background { if t.isDone { RoundedRectangle(cornerRadius: 7).fill(Ink.accent) } }
                            .overlay { if t.isDone { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Ink.onAccent) } }.frame(width: 23, height: 23).frame(width: 54, height: 52).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityLabel(t.title).accessibilityValue(t.isDone ? "Done" : "Not done")
                    Button { editing = t } label: {
                        HStack { Text(t.title).strikethrough(t.isDone).foregroundStyle(t.isDone ? Ink.quiet : Ink.ink).multilineTextAlignment(.leading); Spacer(minLength: 6); if dated, let d = t.date { Text(Day.pretty(d)).font(.subheadline).foregroundStyle(t.isLate ? Ink.late : Ink.quiet) } }.frame(minHeight: 52).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityHint("Changes it")
                }
                .padding(.trailing, 14).carried(t.dragId, t.title)
                Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 54)
            }
            HStack(spacing: 0) {
                Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Ink.accent).frame(width: 54)
                TextField("Add a to-do", text: $text, prompt: Text("Add a to-do").foregroundStyle(Ink.quiet)).foregroundStyle(Ink.ink).focused($typing).submitLabel(.done).onSubmit(add)
            }.frame(minHeight: 52).padding(.trailing, 14).contentShape(.rect).onTapGesture { typing = true }
        }
        .background(Ink.row, in: .rect(cornerRadius: 20))
        .sheet(item: $editing) { TodoSheet(todo: $0) }
    }
    private func add() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        text = ""
        Task { if await !store.createTodo(t, date: day) { text = t } else { typing = true } }
    }
}

/// A class's icon on its own soft color.
struct GlassTile: View {
    var klass: ClassInfo, size: CGFloat = 52
    @Environment(\.colorScheme) private var scheme
    static func shades(_ k: ClassInfo, dark: Bool) -> (back: UInt32, mark: UInt32) { if let own = k.icon_color, !own.isEmpty { Shade.tile(own: own) } else { Shade.tile(k.color, dark: dark) } }
    var body: some View {
        let t = Self.shades(klass, dark: scheme == .dark)
        Image(systemName: ClassIcon.of(klass).symbol).font(.system(size: size * 0.42, weight: .medium)).foregroundStyle(Color(t.mark, t.mark)).frame(width: size, height: size).background(Color(t.back, t.back), in: .rect(cornerRadius: size * 0.28)).accessibilityHidden(true)
    }
}

/// Whose schedule Week and Day show, once someone in your family shares theirs.
struct WhoseSchedule: View {
    @ObservedObject private var calendars = Schedules.shared
    var body: some View {
        if !calendars.others.isEmpty {
            Picker("Whose schedule", selection: Binding(get: { calendars.who }, set: { calendars.chosen = $0 })) {
                Text("Me").tag("me"); ForEach(calendars.others) { Text(ScheduleMath.first($0.name)).tag($0.id) }; Text(calendars.others.count > 1 ? "Everyone" : "Both").tag("all")
            }.pickerStyle(.segmented)
        }
    }
    static var line: String? {
        let c = Schedules.shared
        return c.who == "me" ? nil : c.who == "all" ? "Everyone's schedule together" : c.others.first { $0.id == c.who }.map { ScheduleMath.first($0.name) + "'s schedule" } ?? "Their schedule"
    }
}

/// Moves an assignment or a to-do that was dropped on a day.
@MainActor
enum Planning {
    static func move(_ id: String, to d: String) -> Bool {
        let store = Store.shared
        if let t = store.todos.first(where: { $0.dragId == id }) { guard t.date != d else { return false }; Task { await store.updateTodo(t.id, ["date": d]) }; return true }
        guard let a = store.assignment(id), let p = WeekPlan.move(a, to: d) else { return false }
        Task {
            guard await store.update(id, p) else { return }
            if a.due_date < d { store.say("Moved to \(Day.format(d, "EEEE")). That's after it's due, \(Day.inline(a.due_date)).", action: "Undo") { Task { await store.update(id, WeekPlan.undo(p, on: a)) } } }
            else { store.say("Moved to \(d == Day.today ? "today" : Day.format(d, "EEEE")).", action: "Undo") { Task { await store.update(id, WeekPlan.undo(p, on: a)) } } }
        }
        return true
    }
    /// Takes it off the day it was planned for, back to the day it's due.
    static func putBack(_ id: String, from d: String) -> Bool {
        let store = Store.shared
        guard let a = store.assignment(id), a.plannedDate == d, a.due_date != d, let p = WeekPlan.move(a, to: nil) else { return false }
        Task { if await store.update(id, p) { store.say("Moved back to the day it's due.", action: "Undo") { Task { await store.update(id, WeekPlan.undo(p, on: a)) } } } }
        return true
    }
    /// Unfinished work that isn't planned for a day, soonest first.
    static func others(_ d: String) -> [Assignment] {
        Store.shared.visibleAssignments.filter { $0.plannedDate != d && !$0.isDone }.sorted { ($0.plannedDate, $0.title) < ($1.plannedDate, $1.title) }
    }
}
