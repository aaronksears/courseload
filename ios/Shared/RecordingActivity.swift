import ActivityKit
import Foundation

/// The lock screen / Dynamic Island card shown while recording.
struct RecordingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the timer would have started if there had been no pauses (now - elapsed).
        var timerStart: Date
        /// Set while paused: the time to show, frozen.
        var pausedAt: Double?
        /// "recording", "paused", "interrupted" (a phone call or Siri took the mic) or "stopped".
        var status: String
        var marks: Int
    }

    var title: String
    var className: String
    var colorHex: String
}
