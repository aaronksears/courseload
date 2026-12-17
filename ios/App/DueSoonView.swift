import SwiftUI

struct DueSoonView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL

    private var groups: [(String, [DueItem])] {
        let items = model.due?.items ?? []
        let cal = Calendar.current
        var out: [(String, [DueItem])] = []
        let overdue = items.filter { $0.overdue && !cal.isDateInToday($0.due) }
        if !overdue.isEmpty { out.append(("Overdue", overdue)) }
        let rest = items.filter { !($0.overdue && !cal.isDateInToday($0.due)) }
        for item in rest {
            let key = cal.isDateInToday(item.due) ? "Today" : cal.isDateInTomorrow(item.due) ? "Tomorrow"
                : item.due.formatted(.dateTime.weekday(.wide).month().day())
            if let i = out.firstIndex(where: { $0.0 == key }) { out[i].1.append(item) } else { out.append((key, [item])) }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            List {
                if (model.due?.items ?? []).isEmpty {
                    Text(model.due == nil ? "Pull down to load what's due." : "Nothing due in the next week.")
                        .foregroundStyle(.secondary)
                }
                ForEach(groups, id: \.0) { title, items in
                    Section(title) {
                        ForEach(items) { item in
                            Button { open(item) } label: { DueRow(item: item) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                if let at = model.due?.fetchedAt {
                    Section {
                        Text("Updated \(at.formatted(.relative(presentation: .named))). Add the Due Soon widget to your Home Screen or Lock Screen to see this at a glance.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Due soon")
            .refreshable { await model.refreshDue() }
            .task { await model.refreshDue() }
        }
    }

    private func open(_ item: DueItem) {
        guard let base = SharedStore.serverURL else { return }
        openURL(base.appendingPathComponent("assignments/\(item.id)"))
    }
}

struct DueRow: View {
    let item: DueItem

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: item.colorHex)).frame(width: 4, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(2)
                Text("\(item.className) · \(DueSoon.label(item))")
                    .font(.caption).foregroundStyle(item.overdue ? Theme.danger : .secondary)
            }
            Spacer()
            if item.progress > 0 {
                Text("\(item.progress)%").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }
}
