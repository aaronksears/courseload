import CoreText
import SwiftUI
import UIKit

// The web app's touch layout (frontend/src/touch/ui.jsx, frontend/src/index.css)
// as SwiftUI pieces: cards, eyebrows, page headers, pill segmented controls,
// status rings, assignment rows and buttons. Colors come from Theme, which
// follows the palette picked in Settings.

// MARK: fonts

/// The display font for titles. The web app's default, Fraunces, is bundled;
/// the others are the iPhone's own, so nothing has to download.
enum DisplayFont: String, CaseIterable, Identifiable {
    case fraunces, newYork, rounded, system
    var id: String { rawValue }

    var label: String {
        switch self {
        case .fraunces: return "Fraunces"
        case .newYork: return "New York"
        case .rounded: return "Rounded"
        case .system: return "System"
        }
    }

    var note: String {
        switch self {
        case .fraunces: return "Chunky, warm serif (like the website)"
        case .newYork: return "Bookish serif"
        case .rounded: return "Soft and friendly"
        case .system: return "Clean and plain"
        }
    }

    static var current: DisplayFont {
        get { DisplayFont(rawValue: AppGroup.defaults.string(forKey: "displayFont") ?? "") ?? .fraunces }
        set { AppGroup.defaults.set(newValue.rawValue, forKey: "displayFont") }
    }

    /// Registers the bundled font files once at launch.
    static func registerBundled() {
        for name in ["Fraunces-SemiBold"] {
            let url = Bundle.main.url(forResource: name, withExtension: "ttf")
                ?? Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
            if let url { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
        }
    }

    func font(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        switch self {
        case .fraunces: return .custom("Fraunces-SemiBold", size: size, relativeTo: style)
        case .newYork: return .system(size: size, weight: .semibold, design: .serif)
        case .rounded: return .system(size: size, weight: .bold, design: .rounded)
        case .system: return .system(size: size, weight: .bold)
        }
    }

    /// Fraunces is drawn a little smaller than SF at the same size; nudge the others to match.
    var tracking: CGFloat { self == .fraunces ? -0.2 : -0.4 }
}

extension Font {
    /// A title in the display font, scaling with the text size setting.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        DisplayFont.current.font(size, relativeTo: style)
    }
}

extension View {
    /// Display-font text, with the font's own letter spacing.
    func displayFont(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> some View {
        font(.display(size, relativeTo: style)).tracking(DisplayFont.current.tracking)
    }
}

// MARK: assignment types and statuses (frontend/src/lib/constants.js)

enum AssignmentKind: String, CaseIterable, Identifiable {
    case homework, reading, exam, quiz, project, study, other
    var id: String { rawValue }

    init(_ raw: String?) { self = AssignmentKind(rawValue: raw ?? "") ?? .other }

    var label: String { rawValue.capitalized }

    var color: Color {
        switch self {
        case .homework: return Color(hex: "#6B7F3A")
        case .reading: return Color(hex: "#4F7088")
        case .exam: return Color(hex: "#B04A3C")
        case .quiz: return Color(hex: "#B47F1C")
        case .project: return Color(hex: "#85608F")
        case .study: return Color(hex: "#2D6E6A")
        case .other: return Color(hex: "#7A746A")
        }
    }

    /// The type colors are tuned for light paper; the web brightens them on dark themes.
    func tint(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? color.mix(with: .white, by: 0.28) : color
    }

    var symbol: String {
        switch self {
        case .homework: return "pencil.line"
        case .reading: return "book"
        case .exam: return "graduationcap"
        case .quiz: return "list.clipboard"
        case .project: return "flask"
        case .study: return "brain"
        case .other: return "questionmark.circle"
        }
    }
}

enum WorkStatus: String, CaseIterable, Identifiable {
    case notStarted = "not_started", inProgress = "in_progress", done
    var id: String { rawValue }

    init(_ raw: String?) { self = WorkStatus(rawValue: raw ?? "") ?? .notStarted }

    var label: String {
        switch self {
        case .notStarted: return "Not started"
        case .inProgress: return "In progress"
        case .done: return "Done"
        }
    }

    var color: Color {
        switch self {
        case .notStarted: return Color(hex: "#9A9384")
        case .inProgress: return Color(hex: "#C28A2B")
        case .done: return Color(hex: "#5F7A3A")
        }
    }

    /// Tapping the ring steps through the three.
    var next: WorkStatus {
        switch self {
        case .notStarted: return .inProgress
        case .inProgress: return .done
        case .done: return .notStarted
        }
    }
}

/// Earthy class colors offered when you make a class (CLASS_COLOR_PALETTE).
let classColorChoices = ["#B5603E", "#6B7F3A", "#C98E82", "#2D6E6A", "#C4952F",
                         "#85608F", "#4F7088", "#8A9A5B", "#9C4A2F", "#B39B72"]

// MARK: cards and type

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    var radius: CGFloat = 20
    var lifted = false

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // .shadow-card: a soft drop under the card only (not its text).
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.surface)
                    .shadow(color: Theme.shadow.opacity(lifted ? 0.3 : 0.16), radius: lifted ? 18 : 12, y: lifted ? 10 : 7)
            }
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

extension View {
    /// The web's `.card`: surface fill, hairline border, soft shadow, 20pt corners.
    func card(padding: CGFloat = 16, radius: CGFloat = 20, lifted: Bool = false) -> some View {
        modifier(CardModifier(padding: padding, radius: radius, lifted: lifted))
    }

    /// The paper background behind a whole screen, edge to edge.
    func paperBackground() -> some View {
        background(Theme.paper.ignoresSafeArea())
    }
}

/// Spacing every screen uses, so headers and sections line up from page to page
/// (the web touch layout: px-4, pt-6 under the bar, eyebrow mt-1, h2 mb-3).
enum Space {
    /// Left and right page margin.
    static let side: CGFloat = 16
    /// From the top bar to the page header.
    static let top: CGFloat = 12
    /// Between the top-level blocks of a page with titled sections (Home, Week, Day).
    static let section: CGFloat = 24
    /// Between the cards of a page that is a stack of cards (class, assignment,
    /// recording, settings), and from its header card to the first card.
    static let card: CGFloat = 16
    /// From a section title to its content.
    static let heading: CGFloat = 12
    /// From an eyebrow to the title under it.
    static let eyebrow: CGFloat = 4
    /// From a page title to its subtitle or details line.
    static let subtitle: CGFloat = 6
    /// From a header's details to its row of buttons.
    static let actions: CGFloat = 16
    /// Left and right margin inside a sheet.
    static let sheetSide: CGFloat = 20
    /// From the top of a sheet (under its grabber) to its first row, so a sheet's
    /// header sits clear of the grabber and the rounded corner.
    static let sheetTop: CGFloat = 34
    /// Under the last thing in a sheet.
    static let sheetBottom: CGFloat = 30
    /// The largest text size for compact controls (the top bar, dock, pill
    /// switches, date switcher, timeline labels). Page text keeps growing past it;
    /// these would otherwise cut their words off.
    static let controlTextCap = DynamicTypeSize.xxxLarge
}

extension View {
    /// The standard page margins: sides and the gap under the top bar.
    func pageInsets() -> some View {
        padding(.horizontal, Space.side).padding(.top, Space.top)
    }

    /// The standard margins of a sheet that draws its own header (no nav bar).
    func sheetInsets() -> some View {
        padding(.horizontal, Space.sheetSide).padding(.top, Space.sheetTop).padding(.bottom, Space.sheetBottom)
    }
}

/// Small uppercase label in the accent color (`.eyebrow`).
struct Eyebrow: View {
    var text: String
    var color: Color = Theme.accent
    init(_ text: String, color: Color = Theme.accent) { self.text = text; self.color = color }

    var body: some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(1.4)
            .foregroundStyle(color)
    }
}

/// Uppercase field label (`.label`).
struct FieldLabel: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.semibold))
            .tracking(0.9)
            .foregroundStyle(Theme.muted)
    }
}

/// The header every touch screen starts with: eyebrow, big display title, and an
/// optional control on the right.
struct PageHeader<Trailing: View>: View {
    var eyebrow: String?
    var title: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: Space.eyebrow) {
                if let eyebrow { Eyebrow(eyebrow) }
                Text(title)
                    .displayFont(32, relativeTo: .largeTitle)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            // The heading is the title; buttons beside it stay their own.
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(eyebrow: String? = nil, title: String) {
        self.init(eyebrow: eyebrow, title: title) { EmptyView() }
    }
}

/// A card title with an icon (`.card-title`).
struct CardTitle: View {
    var text: String
    var symbol: String?
    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).font(.system(size: 15, weight: .semibold)) }
            Text(text).displayFont(20, relativeTo: .title3)
        }
        .foregroundStyle(Theme.ink)
    }
}

// MARK: controls

/// The big pill segmented control (Segmented in ui.jsx).
struct PillSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    var options: [(Value, String)]
    @Namespace private var ns
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = value == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = value }
                } label: {
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Theme.ink : Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if on {
                                Capsule().fill(selectedFill(scheme))
                                    .shadow(color: Theme.shadow.opacity(0.2), radius: 6, y: 3)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.wash.opacity(0.7), in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .sensoryFeedback(.selection, trigger: selection)
        .dynamicTypeSize(...Space.controlTextCap)
    }
}

/// The status ring: empty, half filled, or filled with a check. Tapping it moves to
/// the next status. The tap area is 44pt whatever the ring's size.
struct StatusRing: View {
    var status: WorkStatus
    var size: CGFloat = 24
    var onChange: ((WorkStatus) -> Void)?

    var body: some View {
        Button {
            onChange?(status.next)
        } label: {
            ring.frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.88))
        .disabled(onChange == nil)
        .accessibilityLabel("Status: \(status.label)")
        .accessibilityHint("Double-tap to change")
        .sensoryFeedback(.impact(weight: .light), trigger: status)
    }

    private var ring: some View {
        let c = status.color
        return ZStack {
            Circle().fill(status == .done ? c : .clear)
            if status == .inProgress {
                Circle().fill(c).mask(alignment: .leading) { Rectangle().frame(width: size / 2) }
            }
            Circle().strokeBorder(c, lineWidth: 2)
            if status == .done {
                Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .animation(.snappy(duration: 0.2), value: status)
    }
}

/// Three big buttons for the status, used on the assignment sheet (StatusPicker).
struct StatusPicker: View {
    @Binding var status: WorkStatus
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 4) {
            ForEach(WorkStatus.allCases) { s in
                let on = s == status
                Button { withAnimation(.snappy(duration: 0.2)) { status = s } } label: {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle().fill(s == .done ? s.color : .clear)
                            if s == .inProgress { Circle().fill(s.color).mask(alignment: .leading) { Rectangle().frame(width: 6) } }
                            Circle().strokeBorder(s.color, lineWidth: 2)
                        }
                        .frame(width: 12, height: 12)
                        Text(s.label).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Theme.ink : Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selectedFill(scheme))
                                .shadow(color: Theme.shadow.opacity(0.2), radius: 6, y: 3)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.wash.opacity(0.7), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
        .sensoryFeedback(.selection, trigger: status)
    }
}

/// The chosen segment: the card color on light palettes; on dark ones the card
/// color is darker than the track, so it's lifted toward the ink instead.
func selectedFill(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Theme.ink.opacity(0.16) : Theme.surface
}

/// Scales a little while pressed, like the web's active:scale.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.98
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// `.btn-primary`: accent pill with a 2pt ink ledge under it.
struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.accentInk)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background {
                Capsule().fill(Theme.accent.opacity(configuration.isPressed ? 0.88 : 1))
                    .shadow(color: Theme.ink.opacity(0.18), radius: 0, y: configuration.isPressed ? 1 : 2)
            }
            .offset(y: configuration.isPressed ? 1 : 0)
            .opacity(enabled ? 1 : 0.5)
    }
}

/// `.btn-ghost`: surface pill with a hairline border.
struct GhostButtonStyle: ButtonStyle {
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink.opacity(0.85))
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(configuration.isPressed ? Theme.wash : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(configuration.isPressed ? Theme.ink.opacity(0.25) : Theme.line))
            .opacity(enabled ? 1 : 0.5)
    }
}

/// `.btn-danger`: red text on surface with a faint red border.
struct DangerButtonStyle: ButtonStyle {
    var fullWidth = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.danger)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .background(configuration.isPressed ? Theme.danger.opacity(0.1) : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.danger.opacity(0.25)))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(fullWidth: Bool) -> PrimaryButtonStyle { PrimaryButtonStyle(fullWidth: fullWidth) }
}
extension ButtonStyle where Self == GhostButtonStyle {
    static var ghost: GhostButtonStyle { GhostButtonStyle() }
    static func ghost(fullWidth: Bool) -> GhostButtonStyle { GhostButtonStyle(fullWidth: fullWidth) }
}
extension ButtonStyle where Self == DangerButtonStyle {
    static var danger: DangerButtonStyle { DangerButtonStyle() }
    static func danger(fullWidth: Bool) -> DangerButtonStyle { DangerButtonStyle(fullWidth: fullWidth) }
}

/// Back, Today, forward: the week and day planners' switcher.
struct DateSwitcher: View {
    var previous: String
    var next: String
    var onPrevious: () -> Void
    var onToday: () -> Void
    var onNext: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            RoundIconButton(symbol: "chevron.left", label: previous, action: onPrevious)
            Button("Today", action: onToday)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .padding(.horizontal, 2)
            RoundIconButton(symbol: "chevron.right", label: next, action: onNext)
        }
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.line))
        .shadow(color: Theme.shadow.opacity(0.08), radius: 6, y: 2)
        .dynamicTypeSize(...Space.controlTextCap)
    }
}

/// A round 44pt icon button for headers and row actions (RoundButton).
struct RoundIconButton: View {
    var symbol: String
    var label: String
    var filled = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(filled ? Theme.accentInk : Theme.ink.opacity(0.65))
                .frame(width: 44, height: 44)
                .background(filled ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.clear), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(label)
    }
}

/// `.input`: a text field on surface with a hairline border that turns accent when focused.
struct InputFieldStyle: ViewModifier {
    var focused: Bool
    func body(content: Content) -> some View {
        content
            .font(.body)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(focused ? Theme.accent.opacity(0.6) : Theme.line, lineWidth: 1))
            .background(RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(focused ? Theme.accent.opacity(0.18) : .clear).padding(-3))
    }
}

/// A labeled text field in the web's style.
struct InputField: View {
    var label: String
    @Binding var text: String
    var prompt: String = ""
    var axis: Axis = .horizontal
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.ink.opacity(0.35)), axis: axis)
                .focused($focused)
                .padding(.vertical, axis == .vertical ? 12 : 0)
                .modifier(InputFieldStyle(focused: focused))
                .animation(.easeOut(duration: 0.15), value: focused)
        }
    }
}

/// A small rounded chip on the wash color ("Next day off: ...").
struct Chip: View {
    var text: String
    var symbol: String?
    var tint: Color?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
            Text(text).font(.caption.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(tint ?? Theme.ink.opacity(0.7))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background((tint ?? Theme.ink).opacity(tint == nil ? 0 : 0.14), in: Capsule())
        .background(tint == nil ? Theme.wash : .clear, in: Capsule())
    }
}

/// An empty state: an icon in a soft circle, a line of title and a hint.
struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 52, height: 52)
                .background(Theme.accent.opacity(0.12), in: Circle())
            Text(title).displayFont(19, relativeTo: .title3).foregroundStyle(Theme.ink)
            if let message {
                Text(message).font(.subheadline).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
    }
}

// MARK: assignment row

/// What a row shows about one assignment. The data layer fills this from the
/// server's assignment; the gallery fills it by hand.
struct AssignmentRowData: Identifiable, Hashable {
    var id: String
    var title: String
    var kind: AssignmentKind
    var status: WorkStatus
    var className: String?
    var classColor: String?
    var dateText: String?
    var timeText: String?
    var countdown: Countdown?
    var subtasksDone = 0
    var subtasksTotal = 0
    var files = 0
    var progress = 0
    /// "1h 30m on the timeline" (the day planner).
    var note: String?

    /// "Exam in 4 days": amber at 3 days, red on the last day (CountdownBadge).
    struct Countdown: Hashable {
        enum Tone: Hashable { case calm, soon, urgent }
        var short: String
        var tone: Tone
        /// "Exam in 4 days", for the assignment sheet and page.
        var label: String = ""
    }
}

/// One assignment as a list row (TouchRow): class color down the left edge, a big
/// status ring, title, type, class, date and the little counters. Tapping the row
/// does `onOpen`; `trailing` is an optional action (Move, Add time).
struct AssignmentRow<Trailing: View>: View {
    var data: AssignmentRowData
    var onStatus: ((WorkStatus) -> Void)?
    var onOpen: (() -> Void)?
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let done = data.status == .done
        let typeColor = data.kind.tint(scheme)
        Button { onOpen?() } label: {
            HStack(spacing: 12) {
                StatusRing(status: data.status, onChange: onStatus)
                    .padding(.leading, -2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(data.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .strikethrough(done, color: Theme.ink.opacity(0.6))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    meta(typeColor: typeColor)
                    if data.progress > 0 && !done {
                        GeometryReader { g in
                            Capsule().fill(Theme.wash)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(typeColor).frame(width: g.size.width * CGFloat(data.progress) / 100)
                                }
                        }
                        .frame(maxWidth: 160)
                        .frame(height: 4)
                        .padding(.top, 3)
                    }
                    if let note = data.note {
                        Label(note, systemImage: "clock")
                            .labelStyle(TightLabel())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing()
            }
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.vertical, 10)
            .frame(minHeight: 68)
            .background(Theme.surface)
            .overlay(alignment: .leading) {
                Rectangle().fill(data.classColor.map { Color(hex: $0) } ?? typeColor).frame(width: 10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
            .opacity(done ? 0.6 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.99))
        .accessibilityElement(children: .combine)
        .accessibilityValue(data.status.label)
        // The row reads as one element, so its status ring is reached as actions.
        .accessibilityActions {
            if let onStatus {
                ForEach(WorkStatus.allCases.filter { $0 != data.status }) { s in
                    Button("Mark \(s.label.lowercased())") { onStatus(s) }
                }
            }
        }
    }

    @ViewBuilder private func meta(typeColor: Color) -> some View {
        // Wraps onto a second line when it doesn't fit, like the web's flex-wrap.
        FlowRow(spacing: 8, lineSpacing: 2) {
            Label { Text(data.kind.label).fontWeight(.semibold) } icon: { Image(systemName: data.kind.symbol) }
                .labelStyle(TightLabel())
                .foregroundStyle(typeColor)
            if let c = data.className { Text(c).fontWeight(.medium).foregroundStyle(Theme.ink.opacity(0.7)).lineLimit(1) }
            if let d = data.dateText { Text(d) }
            if let t = data.timeText { Text(t) }
            if let c = data.countdown { CountdownPill(countdown: c) }
            if data.subtasksTotal > 0 {
                Label("\(data.subtasksDone)/\(data.subtasksTotal)", systemImage: "checklist").labelStyle(TightLabel()).monospacedDigit()
            }
            if data.files > 0 { Label("\(data.files)", systemImage: "paperclip").labelStyle(TightLabel()) }
        }
        .font(.caption)
        .foregroundStyle(Theme.muted)
    }
}

extension AssignmentRow where Trailing == EmptyView {
    init(data: AssignmentRowData, onStatus: ((WorkStatus) -> Void)? = nil, onOpen: (() -> Void)? = nil) {
        self.init(data: data, onStatus: onStatus, onOpen: onOpen) { EmptyView() }
    }
}

struct CountdownPill: View {
    var countdown: AssignmentRowData.Countdown
    var long = false
    var body: some View {
        // TONE_STYLE in lib/studyplan.js: red, amber, or quiet ink.
        let color: Color = switch countdown.tone {
        case .urgent: Theme.danger
        case .soon: Color(hex: "#B47F1C")
        case .calm: Theme.ink.opacity(0.7)
        }
        Label(long && !countdown.label.isEmpty ? countdown.label : countdown.short, systemImage: "hourglass")
            .labelStyle(TightLabel())
            .font(.system(size: long ? 11 : 10, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, long ? 8 : 6)
            .frame(height: long ? 24 : 18)
            .background((countdown.tone == .calm ? Theme.ink.opacity(0.06) : color.opacity(0.13)), in: Capsule())
    }
}

/// Icon and text close together, for the small meta lines.
struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

/// Lays its children out left to right, wrapping onto new lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let h = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        let w = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.init(width: bounds.width, height: nil))
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - s.height) / 2), proposal: .init(width: min(s.width, bounds.width), height: s.height))
                x += s.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [], cur = Row()
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.init(width: width, height: nil))
            let w = min(s.width, width)
            if !cur.items.isEmpty && cur.width + spacing + w > width {
                rows.append(cur); cur = Row()
            }
            cur.width += (cur.items.isEmpty ? 0 : spacing) + w
            cur.height = max(cur.height, s.height)
            cur.items.append(i)
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
    }
}
