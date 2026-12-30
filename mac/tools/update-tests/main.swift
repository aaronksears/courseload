import Foundation
// Following a server update: it has to end, once, however the restart goes.
var bad = 0
func ok(_ n: String, _ v: Bool) { print(v ? "ok   " : "FAIL ", n); if !v { bad += 1 } }
typealias S = UpdateWatch.Step
func ends(_ s: S) -> Bool { if case .wait = s { false } else { true } }

var w = UpdateWatch(was: "old")
ok("waits while the request is pending, even with the last update's result", w.see(alive: true, version: "old", state: "success", message: "Updated to old.", pending: true) == .wait("Waiting for the server to start..."))
ok("shows what the updater is doing", w.see(alive: true, version: "old", state: "running", message: "Backing up") == .wait("Backing up"))
ok("silence is a restart", w.see(alive: false, version: nil) == .wait("Restarting..."))
ok("a new version waits for the updater to finish", w.see(alive: true, version: "new", state: "running", message: "Restarting the app") == .wait("Finishing up..."))
ok("then it's done", w.see(alive: true, version: "new", state: "success", message: "x") == .done("The server is updated."))
w = UpdateWatch(was: "old"); var n = 0
while n < 50, !ends(w.see(alive: true, version: "new", state: "running", message: "Restarting the app")) { n += 1 }
ok("an updater stuck on running can't hold it forever", n == 10)
w = UpdateWatch(was: "old"); n = 0; while n < 50, !ends(w.see(alive: true, version: "new", status: false)) { n += 1 }
ok("nor a status that can't be read", n == 10)
w = UpdateWatch(was: "old")
ok("nothing new to install ends it", w.see(alive: true, version: "old", state: "up_to_date", message: "Already on the latest version.") == .done("Already on the latest version."))
ok("a rolled back update is a failure", w.see(alive: true, version: "old", state: "failed", message: "Went back") == .failed("Went back"))
ok("a request nobody picks up is a failure", ends(w.see(alive: true, version: "old", pending: true, stalled: true)))
ok("opened during the clean-up, it ends with the updater", { var x = UpdateWatch(was: "new"); return x.see(alive: true, version: "new", state: "running", message: "Restarting") == .wait("Restarting") && ends(x.see(alive: true, version: "new", state: "success")) }())
print(bad == 0 ? "All passed" : "\(bad) failed"); exit(bad == 0 ? 0 : 1)
