// Upload recovery cases, the same ones as android's UploadTest.kt. Run: ios/tools/upload-tests/run.sh
// With COURSELOAD_TEST_SERVER and COURSELOAD_TEST_TOKEN set to a throwaway server, they run against
// the real API instead of the stand-in.
import Foundation

/// A stand-in for backend/app/routers/recordings.py, with the same piece rules.
@MainActor
final class FakeServer: UploadServer {
    final class Part { var rec = "", startedAt = "", data = Data(), chunks = 0, last = 0, done = false, duration = 0.0 }
    var recordings: [String: [Double]] = [:]
    var parts: [String: Part] = [:]

    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> APIClient.Response {
        let p = path.split(separator: "/").map(String.init), o = json as? [String: Any] ?? [:]
        func reply(_ status: Int, _ d: [String: Any] = [:]) -> APIClient.Response {
            .init(status: status, data: try! JSONSerialization.data(withJSONObject: d))
        }
        if method == "POST" && path == "/recordings" {
            let id = "r\(recordings.count + 1)"
            recordings[id] = []
            return reply(200, ["id": id])
        }
        if method == "POST" && p.last == "parts" {
            guard recordings[p[1]] != nil else { return reply(404) }
            let id = "p\(parts.count + 1)", part = Part()
            part.rec = p[1]
            part.startedAt = o["started_at"] as! String
            parts[id] = part
            return reply(200, ["id": id])
        }
        if method == "PUT" {
            guard let part = parts[p[1]] else { return reply(404) }
            let i = Int(p[3])!, size = body!.count
            if part.done { return reply(409, ["detail": "This part is already finished"]) }
            if i == part.chunks - 1 {
                return size == part.last ? reply(200) : reply(409, ["detail": "Piece doesn't match the one already saved"])
            }
            if i != part.chunks { return reply(409, ["detail": "Expected piece \(part.chunks)", "expected": part.chunks, "size": part.data.count]) }
            part.data.append(body!)
            part.chunks += 1
            part.last = size
            return reply(200)
        }
        if p.last == "finish" {
            parts[p[1]]!.done = true
            parts[p[1]]!.duration = o["duration_sec"] as! Double
            return reply(200)
        }
        if method == "PATCH" {
            recordings[p[1]] = (o["marks"] as! [Double])
            return reply(200)
        }
        if method == "DELETE" { parts[p[1]] = nil; return reply(200) }
        return reply(200, ["id": p[1], "title": "", "kind": "lecture", "date": "2027-01-14", "duration_sec": 0, "status": "waiting",
                           "marks": recordings[p[1]]!, "parts": parts.filter { $0.value.rec == p[1] }.map {
            ["id": $0.key, "started_at": $0.value.startedAt, "duration_sec": $0.value.duration, "status": "waiting"] as [String: Any] }])
    }
}

/// Loses replies and lets things happen in the middle of a piece, in front of either server.
@MainActor
final class Flaky: UploadServer {
    let inner: UploadServer
    var loseReplyTo: String?
    var during: (() -> Void)?
    var calls = 0
    init(_ s: UploadServer) { inner = s }

    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> APIClient.Response {
        calls += 1
        let r = try await inner.send(method, path, json: json, body: body)
        if method == "PUT", let d = during { during = nil; d() }
        if loseReplyTo == method { loseReplyTo = nil; throw APIError.offline }
        return r
    }
}

let env = ProcessInfo.processInfo.environment
let real = env["COURSELOAD_TEST_SERVER"].map { APIClient(base: URL(string: $0)!, token: env["COURSELOAD_TEST_TOKEN"]) }
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("upload-tests-\(UUID().uuidString)")
var fails = 0

@MainActor
final class Case {
    let store: JournalStore, fake = FakeServer(), net: Flaky, suite = "upload-tests-\(UUID().uuidString)"
    let new = NewRecording(classId: nil, title: "Lecture 3", kind: "lecture", date: "2027-01-14")

    init() {
        JournalStore.dir = tmp.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: JournalStore.dir, withIntermediateDirectories: true)
        store = JournalStore(defaults: UserDefaults(suiteName: suite)!)
        net = Flaky(real ?? fake)
    }

    func part(_ audio: Data, finished: Bool = true, marks: [Double] = [], at: Double = 1_800_000_000) -> PartJournal {
        var j = PartJournal(target: RecordTarget(newRecording: new, title: "Lecture 3", className: "Biology", colorHex: ""),
                            startedAt: Date(timeIntervalSince1970: at))
        j.finished = finished
        j.durationSec = 60
        j.marks = marks
        j.save()
        try! audio.write(to: j.audioURL)
        return j
    }

    @discardableResult
    func run(_ j: PartJournal) async -> PartJournal? { try? await PartUpload(store: store, server: net).run(j.id) }

    func detail() async -> RecordingDetail {
        let rid = store.serverRecordingId(for: RecordTarget(newRecording: new, title: "", className: "", colorHex: ""))!
        return try! await net.inner.send("GET", "/recordings/\(rid)", json: nil, body: nil).decode(RecordingDetail.self)
    }

    /// The audio the server ended up with.
    func audio() async -> Data {
        let pid = await detail().parts[0].id
        guard let real else { return fake.parts[pid]!.data }
        return try! await real.send("GET", "/parts/\(pid)/audio", json: nil, body: nil).data
    }
}

func bytes(_ n: Int) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 7) }) }

@MainActor
func test(_ name: String, _ body: (Case, (Bool, String) -> Void) async -> Void) async {
    let c = Case()
    var bad: [String] = []
    await body(c) { ok, what in if !ok { bad.append(what) } }
    UserDefaults.standard.removePersistentDomain(forName: c.suite)
    fails += bad.isEmpty ? 0 : 1
    print(bad.isEmpty ? "ok    \(name)" : "FAIL  \(name): \(bad.joined(separator: ", "))")
}

await test("sends everything in pieces, then forgets it") { c, check in
    let a = bytes(9_000_000), j = c.part(a, marks: [5])
    let done = await c.run(j)
    check(done?.recordingId != nil, "done")
    check(await c.audio() == a, "audio")
    check(await c.detail().marks == [5], "marks")
    check(c.store.all().isEmpty && !FileManager.default.fileExists(atPath: j.audioURL.path), "cleaned up")
}
await test("a mark and Stop during a piece are kept") { c, check in
    let j = c.part(bytes(700 * 1024), finished: false)
    c.net.during = { c.store.update(j.id) { $0.finished = true; $0.durationSec = 58; $0.marks = [7] } }
    let done = await c.run(j)
    check(done != nil, "finished")
    let d = await c.detail()
    check(d.marks == [7], "marks \(d.marks)")
    check(d.parts[0].duration_sec == 58, "duration")
}
await test("a mark during a piece survives while still recording") { c, check in
    let j = c.part(bytes(700 * 1024), finished: false)
    c.net.during = { c.store.update(j.id) { $0.marks = [7] } }
    await c.run(j)
    let s = c.store.get(j.id)
    check(s?.marks == [7] && s?.uploadedBytes == 700 * 1024 && s?.finished == false, "journal")
}
await test("a lost reply never duplicates audio") { c, check in
    let a = bytes(9_000_000), j = c.part(a)
    c.net.loseReplyTo = "PUT"
    check(await c.run(j) == nil, "first try fails")
    check(await c.run(j) != nil, "second finishes")
    check(await c.audio() == a, "audio")
}
await test("a lost reply while the file grew still lines up") { c, check in
    let a = bytes(3_000_000), j = c.part(a.prefix(1_000_000), finished: false)
    c.net.loseReplyTo = "PUT"
    await c.run(j)
    try! a.write(to: j.audioURL)
    c.store.update(j.id) { $0.finished = true }
    check(await c.run(j) != nil, "finished")
    check(await c.audio() == a, "audio")
}
await test("marks are not added twice") { c, check in
    let j = c.part(bytes(1000), marks: [1, 2.5])
    c.net.loseReplyTo = "PATCH"
    await c.run(j)
    await c.run(j)
    check(await c.detail().marks == [1, 2.5], "marks")
}
await test("a second part joins the same recording and its marks move along") { c, check in
    await c.run(c.part(bytes(1000), marks: [10]))
    await c.run(c.part(bytes(1000), marks: [4], at: 1_800_000_600))
    let d = await c.detail()
    check(d.parts.count == 2 && d.marks == [10, 64], "\(d.marks)")
}
await test("a recording deleted on the server keeps its audio and stops trying") { c, check in
    let j = c.part(bytes(1000))
    c.store.update(j.id) { $0.recordingId = "gone" }
    await c.run(j)
    check(c.store.all().isEmpty && FileManager.default.fileExists(atPath: j.audioURL.path), "kept")
}
await test("a part already finished on the server keeps the extra audio and stops trying") { c, check in
    let j = c.part(bytes(700 * 1024), finished: false)
    await c.run(j)
    let pid = c.store.get(j.id)!.partId!
    _ = try! await c.net.inner.send("POST", "/parts/\(pid)/finish", json: ["duration_sec": 5.0], body: nil)
    try! bytes(900 * 1024).write(to: j.audioURL)
    c.store.update(j.id) { $0.finished = true }
    await c.run(j)
    check(c.store.all().isEmpty && FileManager.default.fileExists(atPath: j.audioURL.path), "kept")
}
await test("an empty recording is dropped") { c, check in
    await c.run(c.part(Data()))
    check(c.store.all().isEmpty && c.net.calls == 0, "dropped")
}
try? FileManager.default.removeItem(at: tmp)
print(fails == 0 ? "All passed" : "\(fails) failed")
exit(fails == 0 ? 0 : 1)
