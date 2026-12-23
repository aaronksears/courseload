// Upload recovery cases for the Mac app. Run: mac/tools/upload-tests/run.sh
// With COURSELOAD_TEST_SERVER and COURSELOAD_TEST_TOKEN set to a throwaway server, they run
// against the real API instead of the stand-in.
import Foundation

/// A stand-in for backend/app/routers/recordings.py, with the same piece rules.
@MainActor
final class FakeServer: UploadServer {
    final class Part { var rec = "", data = Data(), chunks = 0, last = 0, done = false, duration = 0.0 }
    var recordings: [String: [Double]] = [:]
    var parts: [String: Part] = [:]
    var made = 0
    func newId(_ kind: String) -> String { made += 1; return "\(kind)\(made)" } // never reused, like the server's

    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> UploadReply {
        let p = path.split(separator: "/").map(String.init), o = json as? [String: Any] ?? [:]
        func reply(_ s: Int, _ d: [String: Any] = [:]) -> UploadReply { .init(status: s, dict: d) }
        if method == "POST" && path == "/recordings" {
            let id = newId("r")
            recordings[id] = []
            return reply(200, ["id": id])
        }
        if p[0] == "recordings" {
            guard let have = recordings[p[1]] else { return reply(404) }
            if p.last == "parts" {
                let part = Part()
                part.rec = p[1]
                let id = newId("p")
                parts[id] = part
                return reply(200, ["id": id])
            }
            if method == "PATCH" { recordings[p[1]] = Set(o["marks"] as! [Double]).sorted() }
            if method == "DELETE" { recordings[p[1]] = nil; parts = parts.filter { $0.value.rec != p[1] } }
            return reply(200, ["marks": have, "parts": parts.filter { $0.value.rec == p[1] }.map {
                ["id": $0.key, "duration_sec": $0.value.duration, "status": $0.value.done ? "waiting" : "recording"] as [String: Any] }])
        }
        guard let part = parts[p[1]] else { return reply(404) }
        if method == "DELETE" { parts[p[1]] = nil; return reply(200) }
        if p.last == "finish" {
            part.done = true
            part.duration = o["duration_sec"] as! Double
            return reply(200)
        }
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
}

struct RealServer: UploadServer {
    let base: String, token: String
    func raw(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> (Int, Data) {
        var req = URLRequest(url: URL(string: base + "/api" + path)!)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = try json.map { try JSONSerialization.data(withJSONObject: $0) } ?? body
        if json != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (d, r) = try await URLSession.shared.data(for: req)
        return ((r as! HTTPURLResponse).statusCode, d)
    }
    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> UploadReply {
        let (s, d) = try await raw(method, path, json: json, body: body)
        return UploadReply(status: s, dict: (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:])
    }
}

/// Loses replies and lets things happen in the middle of a request, in front of either server.
@MainActor
final class Flaky: UploadServer {
    let inner: UploadServer
    var loseReplyTo: String?
    var during: (method: String, run: () -> Void)?
    init(_ s: UploadServer) { inner = s }

    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> UploadReply {
        let r = try await inner.send(method, path, json: json, body: body)
        if let d = during, d.method == method { during = nil; d.run() }
        if loseReplyTo == method { loseReplyTo = nil; throw URLError(.networkConnectionLost) }
        return r
    }
}

let env = ProcessInfo.processInfo.environment
let real = env["COURSELOAD_TEST_SERVER"].map { RealServer(base: $0, token: env["COURSELOAD_TEST_TOKEN"] ?? "") }
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("upload-tests-\(UUID().uuidString)")
var fails = 0

@MainActor
final class Case {
    let store: JournalStore, fake = FakeServer(), net: Flaky
    var rid = ""

    init() {
        store = JournalStore(dir: tmp.appendingPathComponent(UUID().uuidString))
        try! FileManager.default.createDirectory(at: store.dir, withIntermediateDirectories: true)
        net = Flaky(real ?? fake)
    }

    func part(_ audio: Data, finished: Bool = true, marks: [Double] = []) async -> String {
        rid = try! await net.inner.send("POST", "/recordings", json: ["title": "Lecture 3", "kind": "lecture", "date": "2027-01-14"], body: nil).dict["id"] as! String
        let pid = try! await net.inner.send("POST", "/recordings/\(rid)/parts", json: [
            "source": "mac", "original_name": "recording.aac", "content_type": "audio/aac"], body: nil).dict["id"] as! String
        store.save(UploadJournal(partId: pid, recordingId: rid, finished: finished, durationSec: 60, pendingMarks: marks))
        try! audio.write(to: store.audio(pid))
        return pid
    }

    @discardableResult
    func run(_ id: String) async -> UploadJournal? { try? await PartUpload(store: store, server: net).run(id) }

    func detail() async -> [String: Any] { try! await net.inner.send("GET", "/recordings/\(rid)", json: nil, body: nil).dict }
    func marks() async -> [Double] { await detail()["marks"] as! [Double] }
    func onServer() async -> [String: Any] { (await detail()["parts"] as! [[String: Any]]).first ?? [:] }
    func audio(_ id: String) async -> Data {
        guard let real else { return fake.parts[id]!.data }
        return try! await real.raw("GET", "/parts/\(id)/audio", json: nil, body: nil).1
    }
    func keptButStopped(_ id: String) -> Bool { store.all().isEmpty && store.audioBytes(id) > 0 }
}

func bytes(_ n: Int) -> Data { Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 / 7) }) }

@MainActor
func test(_ name: String, _ body: (Case, (Bool, String) -> Void) async -> Void) async {
    let c = Case()
    var bad: [String] = []
    await body(c) { ok, what in if !ok { bad.append(what) } }
    fails += bad.isEmpty ? 0 : 1
    print(bad.isEmpty ? "ok    \(name)" : "FAIL  \(name): \(bad.joined(separator: ", "))")
}

await test("sends everything in pieces, then forgets it") { c, check in
    let a = bytes(9_000_000), id = await c.part(a, marks: [5])
    check(await c.run(id) != nil, "done")
    check(await c.audio(id) == a, "audio")
    check(await c.marks() == [5], "marks")
    check(c.store.all().isEmpty && c.store.audioBytes(id) == 0, "cleaned up")
}
await test("Stop during a piece is kept") { c, check in
    let id = await c.part(bytes(300 * 1024), finished: false)
    c.net.during = ("PUT", { c.store.update(id) { $0.finished = true; $0.durationSec = 58 } })
    check(await c.run(id) != nil, "finished")
    check(await c.onServer()["duration_sec"] as? Double == 58, "duration")
}
await test("a mark during a piece is kept") { c, check in
    let id = await c.part(bytes(300 * 1024), finished: false)
    c.net.during = ("PUT", { c.store.update(id) { $0.pendingMarks.append(7) } })
    await c.run(id)
    c.store.update(id) { $0.finished = true }
    check(await c.run(id) != nil, "finished")
    check(await c.marks() == [7], "marks")
}
await test("a mark made while another is being sent is kept") { c, check in
    let id = await c.part(bytes(1000), marks: [3])
    c.net.during = ("PATCH", { c.store.update(id) { $0.pendingMarks.append(4) } })
    check(await c.run(id) != nil, "finished")
    check(await c.marks() == [3, 4], "marks")
}
await test("a lost reply never duplicates audio or marks") { c, check in
    let a = bytes(9_000_000), id = await c.part(a, marks: [2.5])
    c.net.loseReplyTo = "PATCH"
    check(await c.run(id) == nil, "first try fails")
    c.net.loseReplyTo = "PUT"
    check(await c.run(id) == nil, "second try fails")
    check(await c.run(id) != nil, "third finishes")
    check(await c.audio(id) == a, "audio")
    check(await c.marks() == [2.5], "marks")
}
await test("a lost reply while the file grew still lines up") { c, check in
    let a = bytes(3_000_000), id = await c.part(a.prefix(1_000_000), finished: false)
    c.net.loseReplyTo = "PUT"
    await c.run(id)
    try! a.write(to: c.store.audio(id))
    c.store.update(id) { $0.finished = true }
    check(await c.run(id) != nil, "finished")
    check(await c.audio(id) == a, "audio")
}
await test("a crash leaves a part that finishes with the audio it has") { c, check in
    let frame = Data(AACWriter.adtsHeader(payload: 100)) + Data(count: 100)
    var a = Data()
    for _ in 0..<469 { a += frame }
    let id = await c.part(a + frame.prefix(50), finished: false)
    c.store.recover()
    check(await c.run(id) != nil, "finished")
    let d = await c.onServer()["duration_sec"] as? Double ?? 0
    check(abs(d - 469 * 1024 / 48000.0) < 0.001, "duration \(d)")
}
await test("a recording deleted on the server keeps its audio and stops trying") { c, check in
    for marks in [[], [1.0]] {
        let id = await c.part(bytes(1000), marks: marks)
        _ = try! await c.net.inner.send("DELETE", "/recordings/\(c.rid)", json: nil, body: nil)
        await c.run(id)
        check(c.keptButStopped(id), "kept, marks \(marks)")
    }
}
await test("a part already finished on the server keeps the extra audio and stops trying") { c, check in
    let id = await c.part(bytes(300 * 1024), finished: false)
    await c.run(id)
    _ = try! await c.net.inner.send("POST", "/parts/\(id)/finish", json: ["duration_sec": 5.0], body: nil)
    try! bytes(600 * 1024).write(to: c.store.audio(id))
    await c.run(id)
    check(c.keptButStopped(id), "kept")
}
await test("an empty recording is dropped") { c, check in
    let id = await c.part(Data())
    await c.run(id)
    check(c.store.all().isEmpty, "journal")
    check(await c.onServer().isEmpty, "part")
}
try? FileManager.default.removeItem(at: tmp)
print(fails == 0 ? "All passed" : "\(fails) failed")
exit(fails == 0 ? 0 : 1)
