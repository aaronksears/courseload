import Foundation

/// Follows a server update from outside. The server goes offline while it restarts, so silence is expected,
/// and it's done once a new version answers and the updater has finished.
struct UpdateWatch {
    enum Step: Equatable { case wait(String), done(String), failed(String) }
    /// The version that was running when the update started.
    var was: String
    /// How many times the new version has answered while the updater was still tidying up.
    private(set) var settling = 0
    init(was: String) { self.was = was }

    mutating func see(alive: Bool, version: String?, status: Bool = true, state: String? = nil, message: String? = nil, pending: Bool = false, stalled: Bool = false) -> Step {
        guard alive else { return .wait("Restarting...") }
        if let version, version != was {
            if status, state == "failed" { return .failed(message ?? "The update failed.") }
            // Half a minute is plenty: the new version is up, whatever the updater still says.
            if !status || state == "running" || pending, settling < 10 { settling += 1; return .wait("Finishing up...") }
            return .done("The server is updated.")
        }
        guard status else { return .wait("Restarting...") }
        if stalled { return .failed("The server didn't pick up the request. Check that its updater is installed.") }
        if state == "running" { return .wait(message ?? "Working...") }
        if pending { return .wait("Waiting for the server to start...") }
        switch state {
        case "failed": return .failed(message ?? "The update failed.")
        case "up_to_date", "success": return .done(message ?? "Done.")
        default: return .wait("Working...")
        }
    }
}
