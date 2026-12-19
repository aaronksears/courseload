import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The Live Activity sits on the dark Lock Screen, so it uses your dark palette
/// (Settings > Appearance): its paper behind, its ink for text, its accent for Mark.
/// Recording itself stays red everywhere, like the record button.
private enum LivePalette {
    static var tokens: Palette.Tokens {
        PaletteStore.reload()
        return PaletteStore.tokens(dark: true)
    }
    static var paper: Color { Color(uiColor: tokens.paper) }
    static var ink: Color { Color(uiColor: tokens.ink) }
    static var accent: Color { Color(uiColor: tokens.accent) }
    static var accentInk: Color { Color(uiColor: tokens.accentInk) }
    static var muted: Color { Color(uiColor: tokens.muted) }
}

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            LockScreenRecording(context: context)
                .activityBackgroundTint(LivePalette.paper.opacity(0.92))
                .activitySystemActionForegroundColor(LivePalette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        StatusDot(status: context.state.status)
                        TimerText(state: context.state).font(.title3.monospacedDigit().weight(.semibold))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LevelBars(levels: context.state.levels, color: barColor(context.state.status))
                        .frame(width: 70, height: 24)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text("\(context.attributes.className) · \(context.attributes.title)")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Controls(state: context.state)
                    }
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    StatusDot(status: context.state.status)
                    LevelBars(levels: Array(context.state.levels.suffix(4)), color: barColor(context.state.status), spacing: 1.5)
                        .frame(width: 16, height: 12)
                }
            } compactTrailing: {
                TimerText(state: context.state).font(.caption.monospacedDigit()).frame(maxWidth: 52)
            } minimal: {
                StatusDot(status: context.state.status)
            }
            .keylineTint(Theme.record)
        }
    }
}

private func barColor(_ status: String) -> Color { status == "recording" ? .red : LivePalette.muted }

private struct LockScreenRecording: View {
    let context: ActivityViewContext<RecordingActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: context.attributes.colorHex)).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.className).font(.headline).foregroundStyle(LivePalette.ink).lineLimit(1)
                    Text(statusLine).font(.caption).foregroundStyle(LivePalette.muted).lineLimit(1)
                }
                Spacer()
                TimerText(state: context.state)
                    .font(.system(.title, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(LivePalette.ink)
            }
            HStack(spacing: 12) {
                LevelBars(levels: context.state.levels, color: barColor(context.state.status), spacing: 3)
                    .frame(height: 26)
                Controls(state: context.state)
            }
        }
        .padding(14)
    }

    private var statusLine: String {
        switch context.state.status {
        case "paused": return "Paused · \(context.attributes.title)"
        case "interrupted": return "Paused by another app · tap Resume"
        case "stopped": return "Saved · uploads when you have a connection"
        default:
            let m = context.state.marks
            return context.attributes.title + (m > 0 ? " · \(m) marked" : "")
        }
    }
}

private struct Controls: View {
    let state: RecordingActivityAttributes.ContentState

    var body: some View {
        if state.status != "stopped" {
            HStack(spacing: 8) {
                Button(intent: TogglePauseIntent()) {
                    Image(systemName: state.status == "recording" ? "pause.fill" : "play.fill")
                        .frame(width: 22, height: 22)
                }
                .tint(LivePalette.ink.opacity(0.2))
                .foregroundStyle(LivePalette.ink)
                Button(intent: MarkImportantIntent()) {
                    Label(state.marks > 0 ? "Mark (\(state.marks))" : "Mark", systemImage: "star.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(LivePalette.accentInk)
                }
                .tint(LivePalette.accent)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
    }
}

private struct StatusDot: View {
    let status: String
    var body: some View {
        Image(systemName: status == "recording" ? "record.circle.fill" : status == "stopped" ? "checkmark.circle.fill" : "pause.circle.fill")
            .foregroundStyle(status == "recording" ? .red : status == "stopped" ? LivePalette.accent : .orange)
    }
}

private struct TimerText: View {
    let state: RecordingActivityAttributes.ContentState
    var body: some View {
        if let paused = state.pausedAt {
            Text(Clock.format(paused))
        } else {
            Text(state.timerStart, style: .timer).multilineTextAlignment(.trailing)
        }
    }
}
