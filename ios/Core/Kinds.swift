import SwiftUI

// Assignment types and statuses (frontend/src/lib/constants.js), and what a list row shows.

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
