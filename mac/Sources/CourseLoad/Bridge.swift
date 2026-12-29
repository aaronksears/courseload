import AppKit
import Foundation
import WebKit

/// Lets the CourseLoad page talk to the Mac app. The page sees
///   window.courseloadMac = { version, request(type, payload) -> Promise }
/// and listens for `courseload-native` events for live state.
/// Only pages from your CourseLoad server can use it.
@MainActor
final class Bridge: NSObject, WKScriptMessageHandlerWithReply {
    static let name = "courseload"

    static func userScript(version: String) -> WKUserScript {
        let js = """
        (function () {
          if (window.courseloadMac) return;
          window.courseloadMac = {
            version: \(Bridge.jsString(version)),
            request: function (type, payload) {
              return window.webkit.messageHandlers.\(name).postMessage({ type: type, payload: payload || {} });
            },
          };
          window.dispatchEvent(new Event('courseload-mac-ready'));
        })();
        """
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }

    static func jsString(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        let model = AppModel.shared
        guard message.frameInfo.isMainFrame,
              let server = model.serverURL,
              message.frameInfo.securityOrigin.host == server.host,
              let body = message.body as? [String: Any],
              let type = body["type"] as? String else {
            replyHandler(nil, "Not allowed")
            return
        }
        let payload = body["payload"] as? [String: Any] ?? [:]
        Task { @MainActor in
            do {
                let result = try await self.handle(type, payload)
                replyHandler(Bridge.plain(result), nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        }
    }

    private func handle(_ type: String, _ p: [String: Any]) async throws -> Any? {
        let m = AppModel.shared
        let rec = m.recorder
        switch type {
        case "state":
            await VaultSync.shared.findAccount()
            return [
                "version": m.version,
                "recorder": rec.snapshot(),
                "engine": m.engine.snapshot(),
                "uploads": uploadsSnapshot(),
                "reminders": ["enabled": ClassReminders.enabled, "minutesBefore": ClassReminders.minutesBefore],
                "obsidian": ObsidianSync.shared.snapshot(),
                "vaults": VaultSync.shared.snapshot(),
                "digest": ["enabled": MorningDigest.enabled],
            ]
        case "devices":
            return rec.deviceList()
        case "start":
            guard let rid = p["recordingId"] as? String else { throw MacAPIError.http(400, "recordingId is required") }
            try await rec.start(recordingId: rid, deviceId: p["deviceId"] as? String)
            if let d = p["deviceId"] as? String { UserDefaults.standard.set(d, forKey: "lastDevice") }
            return rec.snapshot()
        case "pause":
            rec.pause()
            return rec.snapshot()
        case "resume":
            rec.resume()
            return rec.snapshot()
        case "stop":
            rec.stop()
            return rec.snapshot()
        case "mark":
            return ["at": await rec.mark() as Any]
        case "engine.processNow":
            m.engine.processNow()
            return m.engine.snapshot()
        case "engine.setup":
            // Runs for minutes; progress arrives as engine events.
            let token = p["token"] as? String
            Task { try? await m.engine.setup(token: token) }
            return m.engine.snapshot()
        case "uploads.retry":
            m.uploader.kick()
            return uploadsSnapshot()
        case "update.check":
            return await m.updater.check()
        case "update.run":
            Task { try? await m.updater.update() }
            return m.updater.snapshot()
        case "settings.set":
            if let path = p["repoPath"] as? String { m.repoPath = path }
            if let on = p["reminders"] as? Bool { ClassReminders.enabled = on }
            if let mins = p["reminderMinutes"] as? Int { ClassReminders.minutesBefore = mins }
            if let on = p["digest"] as? Bool { MorningDigest.enabled = on }
            return ["repoPath": m.repoPath, "reminders": ClassReminders.enabled,
                    "reminderMinutes": ClassReminders.minutesBefore, "digest": MorningDigest.enabled]
        case "obsidian.choose":
            let sync = ObsidianSync.shared
            if await sync.chooseFolder() != nil {
                ObsidianSync.enabled = true
                Task { await sync.sync(force: true) }
            }
            return sync.snapshot()
        case "obsidian.set":
            if let on = p["enabled"] as? Bool { ObsidianSync.enabled = on }
            if let t = p["transcripts"] as? Bool { ObsidianSync.transcripts = t }
            if ObsidianSync.enabled { Task { await ObsidianSync.shared.sync() } }
            return ObsidianSync.shared.snapshot()
        case "obsidian.syncNow":
            Task { await ObsidianSync.shared.sync(force: true) }
            return ObsidianSync.shared.snapshot()
        case "vaults.choose":
            try await VaultSync.shared.choose()
            return VaultSync.shared.snapshot()
        case "vaults.set":
            try await VaultSync.shared.set(enabled: p["enabled"] as? Bool, transcripts: p["transcripts"] as? Bool)
            return VaultSync.shared.snapshot()
        case "vaults.syncNow":
            Task { await VaultSync.shared.sync(asked: true) }
            return VaultSync.shared.snapshot()
        case "vaults.resume":
            try await VaultSync.shared.resume(p["choice"] as? String ?? "")
            return VaultSync.shared.snapshot()
        case "vaults.reveal":
            VaultSync.shared.reveal()
            return true
        case "digest.refresh":
            MorningDigest.shared.refresh()
            return true
        case "digest.test":
            try await MorningDigest.shared.test()
            return true
        case "window.color":
            if let rgb = p["rgb"] as? String { (NSApp.delegate as? AppDelegate)?.main?.setBackground(rgb: rgb) }
            return true
        case "lastDevice":
            return UserDefaults.standard.string(forKey: "lastDevice")
        default:
            throw MacAPIError.http(400, "Unknown request \(type)")
        }
    }

    private func uploadsSnapshot() -> [String: Any] {
        let u = AppModel.shared.uploader
        let items = u.journals().map {
            ["partId": $0.partId, "recordingId": $0.recordingId, "uploadedBytes": $0.uploadedBytes,
             "finished": $0.finished] as [String: Any]
        }
        return ["pendingBytes": u.pendingBytes, "lastError": u.lastError as Any, "items": items]
    }

    /// Make a value safe to hand to JavaScript (no Optionals, NSNull for nil).
    static func plain(_ v: Any?) -> Any {
        guard let v else { return NSNull() }
        let mirror = Mirror(reflecting: v)
        if mirror.displayStyle == .optional {
            guard let inner = mirror.children.first?.value else { return NSNull() }
            return plain(inner)
        }
        if let d = v as? [String: Any] { return d.mapValues { plain($0) } }
        if let a = v as? [Any] { return a.map { plain($0) } }
        if let date = v as? Date { return ISO8601DateFormatter().string(from: date) }
        return v
    }
}
