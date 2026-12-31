import SwiftUI

/// One assignment: when it's due, how far you are, its steps, words and files, and the lectures that cover it.
@available(iOS 26.0, *)
struct GlassWorkPage: View {
    var id: String
    @Environment(\.pad) private var pad
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if let a = store.assignment(id) {
            GlassPage(klass: store.klass(a.class_id)) {
                WorkHead(a: a)
                if pad {
                    GlassSides(side: 380) {
                        WorkProgress(a: a)
                        if a.kind == .exam || a.kind == .quiz { StudyPlanCard(exam: a); StudyGuideCard(exam: a) }
                        WorkParts(a: a)
                    } right: { WorkFacts(a: a); LectureLinksCard(assignment: a) }
                } else {
                    WorkFacts(a: a)
                    WorkProgress(a: a)
                    if a.kind == .exam || a.kind == .quiz { StudyPlanCard(exam: a); StudyGuideCard(exam: a) }
                    WorkParts(a: a)
                    LectureLinksCard(assignment: a)
                }
            }
            .navigationBarTitleDisplayMode(.inline).scrollDismissesKeyboard(.interactively).refreshable { await store.load() }
            .modifier(WorkMenu(a: a) { dismiss() })
        } else { GlassPage { GlassHead(title: "Not found", line: "This assignment was deleted.") } }
    }
}

/// The same assignment in a sheet over the page you were on. Pull it up for the rest.
@available(iOS 26.0, *)
struct GlassWorkSheet: View {
    var id: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Group {
                if let a = store.assignment(id) {
                    ScrollView { VStack(alignment: .leading, spacing: 18) { WorkHead(a: a, leave: { dismiss() }); WorkProgress(a: a); WorkFacts(a: a, leave: { dismiss() }); WorkParts(a: a) }.padding(.horizontal, 16).padding(.bottom, 28) }
                        .scrollDismissesKeyboard(.interactively).modifier(WorkMenu(a: a) { dismiss() })
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Full page", systemImage: "arrow.up.left.and.arrow.down.right") { full(a) } } }
                } else { GlassEmpty("This assignment was deleted.").padding(16).frame(maxHeight: .infinity, alignment: .top) }
            }
            .navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .tint(Ink.accent).presentationDetents(Device.isPad ? [.large] : [.medium, .large])
    }
    private func full(_ a: Assignment) {
        router.push(NativeRoute.assignment(a.id))
        // Opened over search: close that too, to show the page.
        if router.sheet != nil { router.sheet = nil } else { dismiss() }
    }
}

@available(iOS 26.0, *)
private struct WorkHead: View {
    var a: Assignment
    /// In a sheet: closes it before going to the class.
    var leave: (() -> Void)?
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    var body: some View {
        let k = store.klass(a.class_id)
        HStack(alignment: .top, spacing: 14) {
            if let k { GlassTile(klass: k, size: 52) }
            VStack(alignment: .leading, spacing: 3) {
                Text(a.title).font(.title2.weight(.bold)).tracking(-0.3).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Button { if let k { leave?(); router.push(NativeRoute.klass(k.id)) } } label: {
                    HStack(spacing: 6) { Text([k?.name, a.kind.label].compactMap { $0 }.joined(separator: ", ")).multilineTextAlignment(.leading); if k != nil { Image(systemName: "chevron.right").font(.caption.weight(.bold)) } }
                        .font(.subheadline).foregroundStyle(Look.shared.backdrop.strong ? Ink.ink : Ink.quiet).frame(minHeight: 28).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityHint("Opens the class")
            }
            Spacer(minLength: 0)
        }
    }
}

/// How far along it is: the filling circle, its three states, and the slider (or the bar its steps fill).
@available(iOS 26.0, *)
private struct WorkProgress: View {
    var a: Assignment
    @EnvironmentObject private var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                GlassRing(a: a, color: Ink.tint(store.klass(a.class_id)?.color), size: 38).padding(.leading, -8)
                StatusPicker(status: Binding(get: { store.assignment(a.id)?.workStatus ?? a.workStatus }, set: { s in Task { await store.setStatus(a.id, s) } }))
            }
            ProgressControl(assignment: a)
        }.padding(16).background(Ink.row, in: .rect(cornerRadius: 20))
    }
}

@available(iOS 26.0, *)
private struct WorkFacts: View {
    var a: Assignment
    var leave: (() -> Void)?
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @Environment(\.openURL) private var openURL
    @State private var moving = false
    @Environment(\.dynamicTypeSize) private var type
    private static let source = ["canvas": "Canvas", "learning_suite": "Learning Suite"]
    var body: some View {
        let late = !a.isDone && a.due_date < Day.today, k = store.klass(a.class_id)
        let series = a.series_id.map { s in store.assignments.filter { $0.series_id == s }.sorted { $0.due_date < $1.due_date } } ?? []
        VStack(spacing: 0) {
            row("calendar", a.kind == .exam || a.kind == .quiz ? "Closes" : "Due", [Day.pretty(a.due_date), Day.time(a.due_time)].compactMap { $0 }.joined(separator: ", "), color: late ? Ink.late : Ink.ink)
            line; Button { moving = true } label: { row("calendar.badge.clock", a.kind == .exam || a.kind == .quiz ? "Taking it" : "Do it on", a.plannedDate == a.due_date ? "The day it's due" : Day.pretty(a.plannedDate), go: true) }.buttonStyle(.plain).accessibilityHint("Picks another day")
            if let p = a.points, !p.isEmpty { line; row("rosette", "Points", p) }
            if let m = a.estimated_minutes, m > 0 { line; row("timer", "Takes", "\(m) min") }
            if series.count > 1, let i = series.firstIndex(where: { $0.id == a.id }) { line; row("repeat", "Series", "\(i + 1) of \(series.count)") }
            if let s = a.study_for_id.flatMap({ store.assignment($0) }) { line; Button { leave?(); router.push(NativeRoute.assignment(s.id)) } label: { row("graduationcap", "Study plan for", s.title, go: true) }.buttonStyle(.plain) }
            if let u = siteHref(a.external_url) { line; Button { openURL(u) } label: { row("arrow.up.right", "Open in", Self.source[a.external_source ?? ""] ?? "its website", go: true) }.buttonStyle(.plain) }
            else if let u = siteHref(k?.site_url) { line; Button { openURL(u) } label: { row("globe", "Open", "Course site", go: true) }.buttonStyle(.plain) }
        }
        .background(Ink.row, in: .rect(cornerRadius: 20))
        .sheet(isPresented: $moving) { MoveSheet(assignmentId: a.id).tint(Ink.accent).presentationDetents(Device.isPad ? [.large] : [.medium, .large]) }
    }
    private var line: some View { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 52) }
    private func row(_ symbol: String, _ name: String, _ value: String, color: Color = Ink.ink, go: Bool = false) -> some View {
        HStack(spacing: 0) {
            Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Ink.accent).frame(width: 52).accessibilityHidden(true)
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) { Text(name).foregroundStyle(Ink.quiet); Text(value).fontWeight(.medium).foregroundStyle(color) }; Spacer(minLength: 0)
            } else {
                Text(name).foregroundStyle(Ink.quiet); Spacer(minLength: 14)
                Text(value).fontWeight(.medium).foregroundStyle(color).multilineTextAlignment(.trailing)
            }
            if go { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 8) }
        }.padding(.trailing, 16).padding(.vertical, 8).frame(minHeight: 50).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

@available(iOS 26.0, *)
private struct WorkParts: View {
    var a: Assignment
    var body: some View {
        GlassPart("Checklist") { ChecklistView(assignment: a).modifier(Sheeted()) }
        GlassPart("Description") { DescriptionView(assignment: a).modifier(Sheeted()) }
        GlassPart("Files") { FilesView(assignmentId: a.id).modifier(Sheeted()) }
    }
    private struct Sheeted: ViewModifier { func body(content: Content) -> some View { content.frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Ink.row, in: .rect(cornerRadius: 20)) } }
}

/// Edit and delete, at the top right.
@available(iOS 26.0, *)
private struct WorkMenu: ViewModifier {
    var a: Assignment, gone: () -> Void
    @State private var editing = false
    @State private var deleting = false
    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Edit", systemImage: "pencil") { editing = true }
                    Menu("More", systemImage: "ellipsis") { Button("Delete", systemImage: "trash", role: .destructive) { deleting = true } }
                }
            }
            .sheet(isPresented: $editing) { AssignmentFormSheet(initial: a, onDelete: { editing = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { deleting = true } }).tint(Ink.accent) }
            .deleteAssignmentDialog(a, isPresented: $deleting, onDone: gone)
    }
}
