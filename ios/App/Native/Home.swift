import SwiftUI

/// Home tab (TouchDashboard.jsx). Step 4 fills this in; for now, what's coming up.
struct HomeScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(eyebrow: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()), title: "Hi, \(model.userName.split(separator: " ").first.map(String.init) ?? "there")")
                let soon = store.visibleAssignments.filter { !$0.isDone }.sorted { ($0.due_date, $0.due_time ?? "") < ($1.due_date, $1.due_time ?? "") }.prefix(8)
                if soon.isEmpty {
                    EmptyStateView(symbol: "checkmark.seal", title: "All caught up", message: "Nothing left to do. Enjoy it.").card()
                } else {
                    ForEach(Array(soon)) { a in
                        AssignmentRow(data: store.row(a), onStatus: { s in Task { await store.setStatus(a.id, s) } })
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .refreshable { await store.load() }
        .paperBackground()
    }
}
