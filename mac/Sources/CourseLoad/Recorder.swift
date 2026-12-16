import AVFoundation
import Foundation

/// Receives microphone audio on the capture queue, encodes it, and measures the level.
final class CaptureSink: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "app.courseload.capture")
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: AACWriter.sampleRate,
                               channels: 1, interleaved: false)!
    // Only touched on `queue`.
    var writer: AACWriter?
    var paused = false
    private var lastLevelAt = Date.distantPast
    var onLevel: (@Sendable (Float) -> Void)?

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buf.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames),
                                                                 into: buf.mutableAudioBufferList)
        guard status == noErr else { return }
        if !paused { writer?.write(buf) }

        let now = Date()
        if now.timeIntervalSince(lastLevelAt) >= 0.1, let ch = buf.floatChannelData?[0] {
            lastLevelAt = now
            var sum: Float = 0
            for i in 0..<Int(frames) { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(frames))
            // Map roughly -60 dB...0 dB to 0...1.
            let db = 20 * log10(max(rms, 0.000_001))
            let level = max(0, min(1, (db + 60) / 60))
            onLevel?(paused ? 0 : level)
        }
    }

    var seconds: Double { queue.sync { writer?.seconds ?? 0 } }
}

/// Records from a microphone into numbered parts of a CourseLoad recording.
@MainActor
final class Recorder: ObservableObject {
    enum State: String { case idle, recording, paused }

    @Published private(set) var state: State = .idle
    @Published private(set) var level: Float = 0
    private(set) var recordingId: String?
    private(set) var partId: String?
    private(set) var deviceId: String?
    private(set) var deviceName = ""
    /// Seconds of earlier parts of this recording, so marks land on the whole timeline.
    private var offset: Double = 0
    private var session: AVCaptureSession?
    private let sink = CaptureSink()
    private var activity: NSObjectProtocol?
    private var ticker: Timer?
    private var disconnectObserver: NSObjectProtocol?
    private let api: API

    init(api: API) {
        self.api = api
        sink.onLevel = { level in
            Task { @MainActor in AppModel.shared.recorder.setLevel(level) }
        }
        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .AVCaptureDeviceWasDisconnected, object: nil, queue: .main) { note in
            let id = (note.object as? AVCaptureDevice)?.uniqueID
            Task { @MainActor in await AppModel.shared.recorder.deviceDisconnected(id) }
        }
    }

    private func setLevel(_ l: Float) { level = l }

    var elapsed: Double { sink.seconds }

    // MARK: devices

    static func devices() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType]
        if #available(macOS 14.0, *) {
            types = [.microphone, .external]
        } else {
            types = [.builtInMicrophone, .externalUnknown]
        }
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified).devices
    }

    func deviceList() -> [[String: Any]] {
        let def = AVCaptureDevice.default(for: .audio)?.uniqueID
        return Recorder.devices().map { ["id": $0.uniqueID, "name": $0.localizedName, "isDefault": $0.uniqueID == def] }
    }

    // MARK: state for the page

    func snapshot() -> [String: Any] {
        [
            "state": state.rawValue,
            "elapsed": elapsed,
            "offset": offset,
            "level": level,
            "recordingId": recordingId as Any,
            "partId": partId as Any,
            "deviceId": deviceId as Any,
            "deviceName": deviceName,
        ]
    }

    private func publish() { AppModel.shared.emit("recorder", snapshot()) }

    // MARK: control

    /// Start a new part of `recordingId` from `deviceId` (nil means the system default mic).
    func start(recordingId: String, deviceId: String?) async throws {
        guard state == .idle else { throw APIError.http(409, "Already recording") }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            throw APIError.http(403, "CourseLoad needs microphone access. Turn it on in System Settings > Privacy & Security > Microphone.")
        }
        let device = Recorder.devices().first { $0.uniqueID == deviceId } ?? AVCaptureDevice.default(for: .audio)
        guard let device else { throw APIError.http(404, "No microphone found") }

        // How much audio this recording already has.
        let rec = try await api.ok("GET", "/recordings/\(recordingId)").dict
        let parts = rec["parts"] as? [[String: Any]] ?? []
        offset = parts.reduce(0) { $0 + (($1["duration_sec"] as? Double) ?? 0) }

        let iso = ISO8601DateFormatter().string(from: Date())
        let part = try await api.ok("POST", "/recordings/\(recordingId)/parts", json: [
            "source": "mac", "original_name": "recording.aac", "content_type": "audio/aac", "started_at": iso,
        ]).dict
        guard let pid = part["id"] as? String else { throw APIError.http(500, "The server didn't create the part") }

        let journal = UploadJournal(partId: pid, recordingId: recordingId)
        journal.save()
        let writer = try AACWriter(url: journal.audioURL)

        let s = AVCaptureSession()
        let input = try AVCaptureDeviceInput(device: device)
        guard s.canAddInput(input) else { throw APIError.http(500, "Can't use \(device.localizedName)") }
        s.addInput(input)
        let out = AVCaptureAudioDataOutput()
        out.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: AACWriter.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: true,
            AVLinearPCMIsBigEndianKey: false,
        ]
        out.setSampleBufferDelegate(sink, queue: sink.queue)
        guard s.canAddOutput(out) else { throw APIError.http(500, "Can't read audio from \(device.localizedName)") }
        s.addOutput(out)

        sink.queue.sync {
            sink.writer = writer
            sink.paused = false
        }
        let started = s
        sink.queue.async { started.startRunning() }
        session = s
        self.recordingId = recordingId
        self.partId = pid
        self.deviceId = device.uniqueID
        self.deviceName = device.localizedName
        state = .recording
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.idleSystemSleepDisabled, .userInitiated], reason: "Recording a lecture")
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in AppModel.shared.recorder.publish() }
        }
        MenuBar.shared?.refresh()
        publish()
    }

    func pause() {
        guard state == .recording else { return }
        sink.queue.sync { sink.paused = true }
        state = .paused
        MenuBar.shared?.refresh()
        publish()
    }

    func resume() {
        guard state == .paused else { return }
        sink.queue.sync { sink.paused = false }
        state = .recording
        MenuBar.shared?.refresh()
        publish()
    }

    /// Stop recording. The part keeps uploading in the background until the server has it all.
    func stop() {
        guard state != .idle, let pid = partId else { return }
        let s = session
        let duration: Double = sink.queue.sync {
            s?.stopRunning()
            sink.writer?.finish()
            let d = sink.writer?.seconds ?? 0
            sink.writer = nil
            return d
        }
        AppModel.shared.uploader.update(pid) {
            $0.finished = true
            $0.durationSec = duration
        }
        session = nil
        ticker?.invalidate()
        ticker = nil
        if let a = activity { ProcessInfo.processInfo.endActivity(a) }
        activity = nil
        state = .idle
        level = 0
        let rid = recordingId
        recordingId = nil
        partId = nil
        offset = 0
        AppModel.shared.uploader.kick()
        MenuBar.shared?.refresh()
        AppModel.shared.emit("recorder", snapshot().merging(["stoppedRecordingId": rid as Any]) { $1 })
    }

    /// Mark an important moment at the current spot. Works offline: the mark waits in the journal.
    func mark() async -> Double? {
        guard state != .idle, let rid = recordingId, let pid = partId else { return nil }
        let t = (offset + elapsed).rounded(toPlaces: 1)
        do {
            try await Recorder.addMarks(api: api, recordingId: rid, marks: [t])
        } catch {
            AppModel.shared.uploader.update(pid) { $0.pendingMarks.append(t) }
        }
        AppModel.shared.emit("mark", ["recordingId": rid, "at": t])
        return t
    }

    static func addMarks(api: API, recordingId: String, marks: [Double]) async throws {
        let rec = try await api.ok("GET", "/recordings/\(recordingId)").dict
        let existing = rec["marks"] as? [Double] ?? []
        try await api.ok("PATCH", "/recordings/\(recordingId)", json: ["marks": existing + marks])
    }

    /// The mic went away (a USB mic unplugged). Close this part and carry on in a new one
    /// with the built-in mic, so nothing after the unplug is lost.
    private func deviceDisconnected(_ id: String?) async {
        guard state != .idle, id == deviceId, let rid = recordingId else { return }
        let wasPaused = state == .paused
        stop()
        do {
            try await start(recordingId: rid, deviceId: nil)
            if wasPaused { pause() }
            AppModel.shared.emit("notice", ["text": "Microphone disconnected. Recording continues with \(deviceName) as a new part."])
        } catch {
            AppModel.shared.emit("notice", ["text": "Microphone disconnected and recording stopped: \(error.localizedDescription)"])
        }
    }
}

extension Double {
    func rounded(toPlaces p: Int) -> Double {
        let m = pow(10, Double(p))
        return (self * m).rounded() / m
    }
}
