import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The Live Activity sits on the dark Lock Screen, so it uses your dark palette
/// (Settings > Appearance): its paper behind, its ink for text, its accent for Mark.
/// Recording itself stays red everywhere.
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
    /// Brighter than the record button's red, to read on a dark background.
    static let record = Color(hex: "#EF6A5A")
}

private extension RecordingActivityAttributes.ContentState {
    var tint: Color {
        switch status {
        case "recording": return LivePalette.record
        case "stopped": return LivePalette.accent
        default: return .orange
        }
    }
    var symbol: String {
        switch status {
        case "recording": return "circle.fill"
        case "stopped": return "checkmark.circle.fill"
        default: return "pause.fill"
        }
    }
    var word: String {
        switch status {
        case "recording": return "Recording"
        case "stopped": return "Saved"
        case "interrupted": return "Paused by a call or another app"
        default: return "Paused"
        }
    }
}

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            LockScreenRecording(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(LivePalette.paper.opacity(PaletteStore.isGlass ? 0.6 : 0.92))
                .activitySystemActionForegroundColor(LivePalette.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading, priority: 1) {
                    Lecture(attributes: context.attributes, state: context.state, compact: true)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerText(state: context.state, size: 26)
                        .foregroundStyle(.white)
                        .frame(maxHeight: .infinity)
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Controls(state: context.state)
                        .padding(.horizontal, 6)
                        .padding(.top, 10)
                }
            } compactLeading: {
                StatusMark(state: context.state, size: 12)
                    .padding(.leading, 4)
            } compactTrailing: {
                TimerText(state: context.state, size: 14)
                    .foregroundStyle(["paused", "interrupted"].contains(context.state.status) ? .orange : .white)
                    .padding(.trailing, 2)
            } minimal: {
                StatusMark(state: context.state, size: 13)
            }
            .keylineTint(LivePalette.record)
        }
    }
}

private struct LockScreenRecording: View {
    let attributes: RecordingActivityAttributes
    let state: RecordingActivityAttributes.ContentState

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Lecture(attributes: attributes, state: state, compact: false)
                Spacer(minLength: 0)
                TimerText(state: state, size: 32)
                    .foregroundStyle(LivePalette.ink.opacity(state.pausedAt == nil ? 1 : 0.7))
            }
            Controls(state: state)
        }
        .padding(16)
    }
}

/// What's being recorded: its state, the class with its color, and the lecture.
private struct Lecture: View {
    let attributes: RecordingActivityAttributes
    let state: RecordingActivityAttributes.ContentState
    /// The Dynamic Island is always black, so it uses white text and leaves out the lecture's title.
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            HStack(spacing: 5) {
                StatusMark(state: state, size: 8)
                Text(state.word).font(.caption.weight(.semibold)).foregroundStyle(state.tint)
            }
            HStack(spacing: 7) {
                if PaletteStore.isGlass { WidgetTile(name: attributes.className, hex: attributes.colorHex, size: 24).environment(\.colorScheme, .dark) } else { Capsule().fill(Color(hex: attributes.colorHex)).frame(width: 4, height: 18) }
                Text(attributes.className)
                    .font(.system(compact ? .headline : .title3, design: PaletteStore.isGlass ? .default : .serif, weight: .semibold))
                    .foregroundStyle(compact ? .white : LivePalette.ink)
                    .minimumScaleFactor(0.75)
            }
            if !compact {
                Text(detail).font(.footnote).foregroundStyle(LivePalette.muted)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        state.status == "stopped" ? "It uploads by itself" : attributes.title
    }
}

/// Two wide buttons of the same size, easy to hit without looking.
private struct Controls: View {
    let state: RecordingActivityAttributes.ContentState

    var body: some View {
        if state.status != "stopped" {
            let recording = state.status == "recording"
            HStack(spacing: 10) {
                Button(intent: TogglePauseIntent()) {
                    face(recording ? "Pause" : "Resume", recording ? "pause.fill" : "play.fill",
                         fill: LivePalette.ink.opacity(0.16), ink: LivePalette.ink)
                }
                Button(intent: MarkImportantIntent()) {
                    face(state.marks > 0 ? "Mark · \(state.marks)" : "Mark", "star.fill",
                         fill: LivePalette.accent, ink: LivePalette.accentInk)
                }
                .accessibilityLabel("Mark this moment, \(state.marks) so far")
            }
            .buttonStyle(.plain)
        }
    }

    private func face(_ title: String, _ symbol: String, fill: Color, ink: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.footnote.weight(.semibold))
            Text(title).font(.subheadline.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity)
        .frame(height: 40)
        .background(fill, in: Capsule())
        .contentShape(Capsule())
    }
}

private struct StatusMark: View {
    let state: RecordingActivityAttributes.ContentState
    let size: CGFloat
    var body: some View {
        Image(systemName: state.symbol)
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(state.tint)
            .accessibilityLabel(state.word)
    }
}

/// The running time. iOS counts it by itself, but gives that text all the width it can get, so an
/// unseen time of the same length sets the size.
private struct TimerText: View {
    let state: RecordingActivityAttributes.ContentState
    let size: CGFloat

    var body: some View {
        let seconds = state.pausedAt ?? Date().timeIntervalSince(state.timerStart)
        Text(seconds >= 36000 ? "00:00:00" : seconds >= 3600 ? "0:00:00" : "00:00")
            .hidden()
            .overlay(alignment: .trailing) {
                Group {
                    if let paused = state.pausedAt { Text(Clock.format(paused)) } else { Text(state.timerStart, style: .timer) }
                }
                .multilineTextAlignment(.trailing)
                .minimumScaleFactor(0.6)
            }
            .font(.system(size: size, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }
}
