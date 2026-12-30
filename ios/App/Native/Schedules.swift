import CryptoKit
import SwiftUI

// Calendar events and shared family schedules (the web's lib/schedule.js, SharedDay.jsx,
// SharedWeek.jsx, DayEvents.jsx, SharingSwitches.jsx and CalendarsCard.jsx).
// The server decides what each person shares; nothing in a shared view can be changed.

// MARK: what the server sends

// MARK: lib/schedule.js

// MARK: loading

// MARK: pieces

/// "Me / Emma / Both" above the planners. Hidden until someone in the family shares something.
struct PersonPicker: View {
    @ObservedObject var schedules: Schedules
    var body: some View {
        let others = schedules.others
        if !others.isEmpty {
            PillSegmented(selection: Binding(get: { schedules.who }, set: { schedules.chosen = $0 }),
                          options: [("me", "Me")] + others.map { ($0.id, ScheduleMath.first($0.name)) } + [("all", others.count > 1 ? "Everyone" : "Both")])
        }
    }
}

/// Calendar events as a short list: a color bar, the title, the time and place.
struct EventList: View {
    var events: [CalEvent]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(events) { e in
                HStack(spacing: 8) {
                    Capsule().fill(Color(hex: e.color)).frame(width: 4)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(e.time + (e.place.isEmpty ? "" : " · \(e.place)")).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(e.title), \(e.time)\(e.place.isEmpty ? "" : ", \(e.place)"), calendar event")
            }
        }
    }
}

/// Home: what's on your calendar today.
struct TodayEventsCard: View {
    var events: [CalEvent]
    var body: some View {
        VStack(alignment: .leading, spacing: Space.heading) {
            SectionTitle("On your calendar today")
            EventList(events: events)
        }
    }
}

/// One thing on a timeline: classes dashed, events outlined, planned work with a solid edge.
struct TimelineItem: View {
    var item: ScheduleMath.Item
    var height: CGFloat
    var body: some View {
        let c = Color(hex: item.color)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if item.kind == .event { Image(systemName: "calendar").font(.system(size: 10, weight: .semibold)).foregroundStyle(c) }
                Text(item.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(height > 70 ? 2 : 1)
            }
            if height > 38 { Text(BlockTime.range(item.start, item.end - item.start)).font(.system(size: 11)).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1) }
            if height > 56, !item.sub.isEmpty { Text(item.sub).font(.system(size: 11)).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1) }
        }
        .padding(.leading, item.kind == .block ? 10 : 8).padding(.trailing, 6).padding(.vertical, height < 34 ? 1 : 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height, alignment: height < 34 ? .leading : .topLeading)
        .background(c.mix(with: Theme.surface, by: item.kind == .block ? 0.84 : 0.91), in: shape)
        .overlay(alignment: .leading) { if item.kind == .block { Rectangle().fill(c).frame(width: 4) } }
        .clipShape(shape)
        .overlay(shape.strokeBorder(c.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: item.kind == .klass ? [4, 3] : [])))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title), \(BlockTime.range(item.start, item.end - item.start))\(item.sub.isEmpty ? "" : ", \(item.sub)")")
    }
}

private struct WorkLines: View {
    var items: [DaySchedule.Work]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, w in
                HStack(spacing: 10) {
                    Capsule().fill(Color(hex: w.color)).frame(width: 4)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(w.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(detail(w)).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
    }
    private func detail(_ w: DaySchedule.Work) -> String {
        if !w.due { return "\(w.klass) · planned, due \(Day.format(w.due_date, "MMMd"))" }
        let time = BlockTime.minutes(w.due_time?.isEmpty == false ? w.due_time : nil).map { " \(BlockTime.clock($0))" } ?? ""
        return "\(w.klass) · due\(time)"
    }
}

/// Loads schedules for the people on screen and shows them, or why it couldn't.
private struct ScheduleLoader<Content: View>: View {
    var ids: [String]
    var view: String
    var start: String
    var end: String
    @ViewBuilder var content: ([PersonSchedule]) -> Content
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var schedules = Schedules.shared
    @State private var data: [PersonSchedule]?
    @State private var shown = ""
    @State private var failed = false

    private var key: String { ids.joined(separator: ",") + "|\(view)|\(start)|\(end)" }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.section) {
            if failed { Note("Couldn't load this schedule. Check your connection.", ok: false) }
            if let data, shown == key { content(data) } else if !failed { ProgressView().frame(maxWidth: .infinity).padding(48) }
        }
        // Again when you come back to the app: theirs may have changed.
        .task(id: "\(key)|\(phase == .active)|\(schedules.version)") { if phase == .active { await load() } }
    }

    private func load() async {
        let want = key
        do {
            var out: [PersonSchedule] = []
            for id in ids { out.append(try await Schedules.fetch(id, view: view, from: start, to: end)) }
            guard !Task.isCancelled else { return }
            (data, shown, failed) = (out, want, false)
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            if case APIError.http(404, _) = error { await Schedules.shared.loadPeople() } // they left the family
        }
    }
}

private struct LimitedNote: View {
    var s: PersonSchedule
    var what: String
    var extra = ""
    var body: some View {
        Blurb((s.shares.classes ? "\(s.first) shares only class times for this view." : "\(s.first) doesn't share their \(what).") + extra)
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.wash.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: a shared day

struct SharedDayView: View {
    var ids: [String]
    var day: String
    var body: some View {
        ScheduleLoader(ids: ids, view: "day", start: day, end: day) { SharedDayContent(data: $0, day: day) }
    }
}

private struct SharedDayContent: View {
    var data: [PersonSchedule]
    var day: String

    private var now: Int? {
        guard day == Day.today else { return nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        let days = data.compactMap(\.days.first)
        let many = data.count > 1
        let limited = data.filter { !$0.shares.day }
        // Only when everyone shares their whole day: hidden plans would look like free time.
        let free = many && limited.isEmpty ? ScheduleMath.free(days).filter { now == nil || $0.end > now! } : []
        ForEach(limited, id: \.person.id) { LimitedNote(s: $0, what: "day", extra: many ? " Times you're both free can't be shown." : "") }
        if many && limited.isEmpty { freeCard(free) }
        timeline(days, free: free, many: many)
        ForEach(Array(data.enumerated()), id: \.element.person.id) { i, s in
            if s.shares.day {
                VStack(alignment: .leading, spacing: 12) {
                    CardTitle(text: many && i == 0 ? "Your work" : "\(s.first)'s work", symbol: "checklist")
                    if days[i].work.isEmpty { Blurb("Nothing left to do for this day.") } else { WorkLines(items: days[i].work) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 18)
            }
        }
    }

    private func freeCard(_ free: [ScheduleMath.Gap]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: data.count > 2 ? "Everyone's free" : "Both free", symbol: "clock")
            if free.isEmpty {
                Blurb(now == nil ? "No shared free time of 30 minutes or more between 8 AM and 10 PM." : "No more shared free time today between 8 AM and 10 PM.")
            } else {
                FlowRow(spacing: 6, lineSpacing: 6) {
                    ForEach(free, id: \.self) { f in
                        Text(BlockTime.range(f.start, f.end - f.start)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 12).padding(.vertical, 7).background(Theme.success.opacity(0.16), in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    private func timeline(_ days: [DaySchedule], free: [ScheduleMath.Gap], many: Bool) -> some View {
        let (together, columns) = ScheduleMath.split(days)
        let all = together + columns.flatMap { $0 }
        // All-day events everyone has go across the top once.
        let allDay = ScheduleMath.splitEvents(days.map { var d = $0; d.events.removeAll { !$0.all_day }; return d })
        let start = min(8 * 60, all.map { $0.start / 60 * 60 }.min() ?? 8 * 60)
        let end = min(24 * 60, max(22 * 60, all.map { ($0.end + 59) / 60 * 60 }.max() ?? 0))
        let pm: CGFloat = 1
        let label: CGFloat = 50
        return VStack(alignment: .leading, spacing: 10) {
            if many || days.contains(where: { $0.events.contains(where: \.all_day) }) {
                if !allDay.together.isEmpty { EventList(events: allDay.together).padding(.leading, label) }
                HStack(alignment: .top, spacing: 6) {
                    ForEach(Array(data.enumerated()), id: \.element.person.id) { i, s in
                        VStack(spacing: 8) {
                            if many { Text(i == 0 ? "You" : s.first).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader) }
                            EventList(events: allDay.days[i].events)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.leading, label)
            }
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(stride(from: start / 60, to: end / 60, by: 1)), id: \.self) { h in
                        Text(BlockTime.clock(h * 60)).font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.ink.opacity(0.5))
                            .frame(width: label - 8, height: 60 * pm, alignment: .topTrailing)
                            .padding(.trailing, 8).offset(y: -8)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.large)
                .accessibilityHidden(true)
                GeometryReader { g in
                    let col = g.size.width / CGFloat(columns.count)
                    ZStack(alignment: .topLeading) {
                        Canvas { ctx, size in
                            for y in stride(from: CGFloat(0), to: size.height, by: 60 * pm) {
                                ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(Theme.line.opacity(0.8)))
                            }
                            for i in 1..<max(1, columns.count) + 1 where i < columns.count {
                                ctx.stroke(Path { $0.move(to: CGPoint(x: col * CGFloat(i), y: 0)); $0.addLine(to: CGPoint(x: col * CGFloat(i), y: size.height)) }, with: .color(Theme.line))
                            }
                        }
                        .accessibilityHidden(true)
                        ForEach(free, id: \.self) { f in
                            Rectangle().fill(Theme.success.opacity(0.12)).frame(height: CGFloat(f.end - f.start) * pm).offset(y: CGFloat(f.start - start) * pm)
                                .accessibilityHidden(true)
                        }
                        if let now, now >= start, now <= end {
                            Rectangle().fill(Theme.bloom).frame(height: 2).offset(y: CGFloat(now - start) * pm).accessibilityHidden(true)
                        }
                        ForEach(columns.indices, id: \.self) { i in
                            let items = columns[i]
                            let lanes = BlockTime.lanes(items.map { ($0.start, $0.end) })
                            ForEach(items.indices, id: \.self) { j in
                                let w = col / CGFloat(lanes[j].lanes)
                                place(items[j], width: w, x: col * CGFloat(i) + w * CGFloat(lanes[j].lane), start: start, pm: pm)
                            }
                        }
                        ForEach(together) { place($0, width: g.size.width, x: 0, start: start, pm: pm) }
                    }
                }
                .frame(height: CGFloat(end - start) * pm)
                .background(Theme.surface.opacity(0.6))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            }
            .padding(.top, 8)
        }
        .padding(12)
        .card(padding: 0)
    }

    private func place(_ x: ScheduleMath.Item, width: CGFloat, x left: CGFloat, start: Int, pm: CGFloat) -> some View {
        TimelineItem(item: x, height: max(20, CGFloat(x.end - x.start) * pm - 2))
            .frame(width: max(0, width - 4))
            .offset(x: left + 2, y: CGFloat(x.start - start) * pm)
    }
}

// MARK: a shared week

struct SharedWeekView: View {
    var ids: [String]
    var days: [String]
    var body: some View {
        ScheduleLoader(ids: ids, view: "week", start: days.first!, end: days.last!) { data in
            let many = data.count > 1
            ForEach(data.filter { !$0.shares.week }, id: \.person.id) { LimitedNote(s: $0, what: "week") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(days.indices, id: \.self) { d in dayCard(data, d, many: many) }
            }
            ForEach(Array(data.enumerated()), id: \.element.person.id) { i, s in
                if (!many || i > 0) && !s.classes.isEmpty { classesCard(s) }
            }
        }
    }

    private func dayCard(_ data: [PersonSchedule], _ d: Int, many: Bool) -> some View {
        let iso = days[d], today = iso == Day.today
        let (together, split) = ScheduleMath.splitEvents(data.map { $0.days[d] })
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text((today ? "Today" : Day.format(iso, "EEEE")).uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.1)
                    .foregroundStyle(today ? Theme.accent : Theme.ink.opacity(0.6))
                Spacer()
                Text(Day.format(iso, "MMMd")).displayFont(20).foregroundStyle(Theme.ink)
            }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            if !together.isEmpty {
                VStack(alignment: .leading, spacing: 6) { name(data.count > 2 ? "Everyone" : "Both"); EventList(events: together) }
            }
            ForEach(split.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 6) {
                    if many { name(i == 0 ? "You" : data[i].first) }
                    personDay(split[i])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(today ? Theme.accent : Theme.line))
    }

    private func name(_ s: String) -> some View { Text(s).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.7)) }

    @ViewBuilder private func personDay(_ day: DaySchedule) -> some View {
        if day.meetings.isEmpty && day.events.isEmpty && day.work.isEmpty {
            Text("Nothing on").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
        }
        ForEach(day.meetings, id: \.self) { m in
            VStack(alignment: .leading, spacing: 1) {
                Text(m.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(Self.range(m.start, m.end) + (m.place.isEmpty ? "" : " · \(m.place)")).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if PaletteStore.isGlass { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(hex: m.color).opacity(0.16)) } }
            .overlay { if !PaletteStore.isGlass { RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(hex: m.color).opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) } }
            .accessibilityElement(children: .combine)
        }
        if !day.events.isEmpty { EventList(events: day.events) }
        if !day.work.isEmpty { WorkLines(items: day.work).padding(.top, 2) }
    }

    private func classesCard(_ s: PersonSchedule) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "\(s.first)'s classes", symbol: "book")
            ForEach(s.classes, id: \.self) { c in
                HStack(spacing: 12) {
                    Capsule().fill(Color(hex: c.color)).frame(width: 6, height: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(c.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(Self.meets(c)).font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 18)
    }

    private static func range(_ a: String, _ b: String) -> String {
        guard let s = BlockTime.minutes(a), let e = BlockTime.minutes(b) else { return "" }
        return BlockTime.range(s, e - s)
    }
    private static func meets(_ c: PersonSchedule.Klass) -> String {
        let bits = [c.days.split(separator: ",").joined(separator: " "), range(c.start, c.end), c.place].filter { !$0.isEmpty }
        return bits.isEmpty ? "No meeting time" : bits.joined(separator: " · ")
    }
}

// MARK: Settings > Family

/// What the others in the family see of your schedule.
struct SharingSwitches: View {
    @ObservedObject private var schedules = Schedules.shared
    @State private var error: String?

    var body: some View {
        let others = schedules.people.filter { !$0.me }.map(\.name)
        if let me = schedules.people.first(where: \.me), !others.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle(text: "Share your schedule", symbol: "calendar.badge.clock")
                Blurb("\(others.joined(separator: " and ")) can look but not change anything. Notes, points, files and recordings are never shared.")
                toggle("classes", "Class schedule", "Your classes with their days, times and rooms", me.classes)
                toggle("week", "Week", "Classes, calendar events, and the names of work planned or due each day", me.week)
                toggle("day", "Day", "Classes, calendar events, planned times, and that day's work. This also shows when you're both free", me.day)
                if let error { Note(error, ok: false) }
            }
            .card(padding: 20)
        }
    }

    private func toggle(_ key: String, _ label: String, _ hint: String, _ on: Bool) -> some View {
        SettingToggle(label: label, hint: hint, isOn: Binding(get: { on }, set: { v in
            Task {
                error = nil
                do { try await APIClient.shared?.ok("PUT", "/schedule/sharing", json: [key: v]) } catch { self.error = errorText(error) }
                await schedules.loadPeople()
            }
        }))
    }
}

// MARK: Settings > Google Calendar

struct CalendarsSettingsPage: View {
    private struct Cal: Decodable, Identifiable {
        var id: String; var name: String; var color: String; var shared: Bool; var events: Int
        var last_synced_at: String?; var error: String
        var hidden: Int?  // how many repeating events are left out; nil from a server that can't yet
    }
    private struct Series: Decodable, Identifiable {
        var key: String; var title: String; var when: String; var same_as: String; var hidden: Bool
        var id: String { key }
    }
    private static let colors = ["#2D6296", "#A84F2E", "#3F7D58", "#7A4E9E", "#B7791F", "#B23A6B"]

    @ObservedObject private var schedules = Schedules.shared
    @State private var list: [Cal]?
    @State private var url = ""
    @State private var name = ""
    @State private var color = colors[0]
    @State private var shared = true
    @State private var busy = false
    @State private var error: String?
    @State private var removing: Cal?
    @State private var opened: String?  // the calendar whose repeating events are showing
    @State private var series: [Series]?

    private var family: Bool { schedules.people.count > 1 }

    var body: some View {
        SettingsPage(title: "Google Calendar") {
            if let error { Note(error, ok: false) }
            VStack(alignment: .leading, spacing: 12) {
                Blurb("Events show in your day, week and Home, apart from homework. CourseLoad checks for changes every 30 minutes, but Google can take a few hours to pass them on. Nothing here changes your Google Calendar.")
                ForEach(list ?? []) { c in
                    Divider().overlay(Theme.line)
                    row(c)
                }
                if list?.isEmpty == false {
                    Button { Task { await act("POST", "/calendars/refresh") } } label: { Label("Check for changes now", systemImage: "arrow.clockwise") }
                        .buttonStyle(.ghost(fullWidth: true)).disabled(busy)
                }
            }
            .card(padding: 20)
            if list != nil { addCard }
        }
        .task { await act("GET", "/calendars"); await schedules.loadPeople() }
        .confirmationDialog("Remove \(removing?.name ?? "") from CourseLoad?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { c in
            Button("Remove", role: .destructive) { Task { await act("DELETE", "/calendars/\(c.id)") } }
        } message: { _ in Text("Your Google Calendar isn't changed.") }
    }

    private func row(_ c: Cal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Capsule().fill(Color(hex: c.color)).frame(width: 6, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.name).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text("\(c.events) \(c.events == 1 ? "event" : "events")").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                }
                Spacer(minLength: 4)
                RoundIconButton(symbol: "trash", label: "Remove \(c.name)") { removing = c }
            }
            if !c.error.isEmpty { Note("Couldn't update: \(c.error)", ok: false) }
            if family { sharedToggle(Binding(get: { c.shared }, set: { v in Task { await act("PATCH", "/calendars/\(c.id)", ["shared": v]) } })) }
            if let hidden = c.hidden { repeating(c, hidden: hidden) }
        }
    }

    /// The calendar's repeating events, each with a switch for whether CourseLoad shows it.
    @ViewBuilder private func repeating(_ c: Cal, hidden: Int) -> some View {
        let open = opened == c.id
        Button {
            withAnimation(.snappy) { opened = open ? nil : c.id; series = nil }
            if !open { Task { await loadSeries(c) } }
        } label: {
            HStack(spacing: 6) {
                Text(hidden > 0 ? "Repeating events (\(hidden) hidden)" : "Repeating events").font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(open ? 180 : 0))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.accent).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Open" : "Closed")
        if open {
            if let series {
                Blurb(series.isEmpty ? "Nothing in this calendar repeats."
                      : "Turn off the ones you don't want in CourseLoad, like classes it already has. New dates stay hidden too.")
                ForEach(series) { s in
                    SettingToggle(label: s.title, hint: s.same_as.isEmpty ? s.when : "\(s.when) · same time as \(s.same_as)",
                                  isOn: Binding(get: { !s.hidden }, set: { on in Task { await hide(s, !on, in: c) } }))
                }
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 8)
            }
        }
    }

    private func loadSeries(_ c: Cal) async {
        guard let api = APIClient.shared else { return }
        do {
            let got = try await api.ok("GET", "/calendars/\(c.id)/series").decode([Series].self)
            if opened == c.id { series = got }
        } catch {
            self.error = errorText(error)
            if opened == c.id { opened = nil }
        }
    }

    private func hide(_ s: Series, _ hidden: Bool, in c: Cal) async {
        guard let api = APIClient.shared else { return }
        func mark(_ v: Bool) { if let i = series?.firstIndex(where: { $0.key == s.key }) { series?[i].hidden = v } }
        mark(hidden)
        error = nil
        do {
            let got = try await api.ok("PUT", "/calendars/\(c.id)/series", json: ["key": s.key, "hidden": hidden]).decode([Series].self)
            if let i = list?.firstIndex(where: { $0.id == c.id }) { list?[i].hidden = got.filter(\.hidden).count }
            await schedules.calendarsChanged()
        } catch {
            mark(!hidden)
            self.error = errorText(error)
        }
    }

    private func sharedToggle(_ on: Binding<Bool>) -> some View {
        SettingToggle(label: "Family can see it", hint: "When you share your day or week. If this is off, you may look free during its events", isOn: on)
    }

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(text: "Add a calendar", symbol: "calendar.badge.plus")
            Blurb("On a computer, open calendar.google.com. Point at the calendar's name, click the three dots, then Settings and sharing. Under Integrate calendar, copy \"Secret address in iCal format\" and send it to yourself.")
            Blurb("Some school and work accounts don't offer that address. Anyone with it can read the calendar, so CourseLoad keeps it private.")
            field("Secret address", $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            field("Name, such as Campus events", $name)
            HStack(spacing: 4) {
                ForEach(Array(Self.colors.enumerated()), id: \.element) { i, c in
                    Button { color = c } label: {
                        Circle().fill(Color(hex: c)).frame(width: 26, height: 26)
                            .padding(4).overlay(Circle().strokeBorder(color == c ? Theme.ink : .clear, lineWidth: 2))
                            .frame(width: 44, height: 44).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Color \(i + 1)").accessibilityAddTraits(color == c ? .isSelected : [])
                }
            }
            if family { sharedToggle($shared) }
            Button(busy ? "Loading events..." : "Add calendar") {
                Task {
                    if await act("POST", "/calendars", ["url": url, "name": name, "color": color, "shared": shared]) {
                        (url, name, shared) = ("", "", true)
                        color = Self.colors[(list?.count ?? 0) % Self.colors.count]
                    }
                }
            }
            .buttonStyle(.primary(fullWidth: true))
            .disabled(busy || url.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .card(padding: 20)
    }

    private func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(Theme.ink.opacity(0.35)))
            .padding(.horizontal, 14).frame(minHeight: 48)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
            .accessibilityLabel(prompt)
    }

    /// Every calendar request answers with the whole list.
    @discardableResult private func act(_ method: String, _ path: String, _ body: [String: Any]? = nil) async -> Bool {
        guard let api = APIClient.shared else { return false }
        busy = true
        defer { busy = false }
        error = nil
        do {
            list = try await api.ok(method, path, json: body).decode([Cal].self)
        } catch APIError.http(let status, "") where status == 403 || status == 404 {
            error = "Your server needs an update first. Press Update now in Settings > Server on the website."
            return false
        } catch {
            self.error = errorText(error)
            return false
        }
        if method != "GET" { await schedules.calendarsChanged() }
        return true
    }
}
