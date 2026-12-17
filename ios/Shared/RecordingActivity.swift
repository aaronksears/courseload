import ActivityKit
import Foundation

/// The lock screen / Dynamic Island card shown while recording.
struct RecordingActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// When the timer would have started if there had been no pauses (now - elapsed).
        var timerStart: Date
        /// Set while paused: the time to show, frozen.
        var pausedAt: Double?
        /// "recording", "paused" or "interrupted" (a phone call or Siri took the mic).
        var status: String
        /// The last few microphone levels, 0...1, oldest first.
        var levels: [Double]
        var marks: Int
    }

    var title: String
    var className: String
    var colorHex: String
}
