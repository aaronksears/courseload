import ActivityKit
import AVFoundation
import Foundation
import UIKit

/// Receives microphone audio from the engine's tap, converts it to 48 kHz mono,
/// encodes it and measures the level. Used from the audio thread, so it locks.
final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var writer: AACWriter?
    private var converter: AVAudioConverter?
    private var converterInput: AVAudioFormat?
    private var paused = false
    private var level: Float = 0

    func begin(_ w: AACWriter) {
        lock.lock(); defer { lock.unlock() }
        writer = w
        paused = false
    }

    func setPaused(_ p: Bool) {
        lock.lock(); defer { lock.unlock() }
        paused = p
        if p { level = 0 }
    }

    /// Closes the file and returns its length in seconds.
    func end() -> Double {
        lock.lock(); defer { lock.unlock() }
        writer?.finish()
        let s = writer?.seconds ?? 0
        writer = nil
        converter = nil
        converterInput = nil
        level = 0
        return s
    }

    var seconds: Double {
        lock.lock(); defer { lock.unlock() }
        return writer?.seconds ?? 0
    }

    var currentLevel: Float {
        lock.lock(); defer { lock.unlock() }
        return level
    }

    func handle(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard let writer, buffer.frameLength > 0 else { return }
        if converter == nil || converterInput != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: AACWriter.pcmFormat)
            converterInput = buffer.format
        }
        guard let converter else { return }
        let ratio = AACWriter.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let mono = AVAudioPCMBuffer(pcmFormat: AACWriter.pcmFormat, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: mono, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard mono.frameLength > 0 else { return }

        if let ch = mono.floatChannelData?[0] {
            var sum: Float = 0
            let n = Int(mono.frameLength)
            for i in 0..<n { sum += ch[i] * ch[i] }
            let rms = sqrt(sum / Float(n))
            let db = 20 * log10(max(rms, 0.000_001))
            let l = max(0, min(1, (db + 55) / 50)) // about -55 dB ... -5 dB
            level = paused ? 0 : max(l, level * 0.6) // quick rise, gentle fall
        }
        if !paused { writer.write(mono) }
    }
}

/// Records lectures on the iPhone. Keeps going with the screen off (background
/// audio), shows a Live Activity, and saves everything locally first so a lecture
/// with no signal is never lost.
@MainActor
final class Recorder: ObservableObject {
    static let shared = Recorder()

    enum State: String { case idle, recording, paused, interrupted }

    @Published private(set) var state: State = .idle
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var levels: [Double] = Array(repeating: 0, count: 28)
    @Published private(set) var marks: [Double] = []
    @Published private(set) var target: RecordTarget?
    @Published var notice: String?
    /// Set when a recording ends, for the "Add photos" prompt.
    @Published var justFinished: PartJournal?

    private(set) var activeJournalId: String?
    private var startedAt = Date()
    private var engine = AVAudioEngine()
    private let sink = AudioSink()
    private var ticker: Timer?
    private var lastActivityPush = Date.distantPast
    private var observers: [NSObjectProtocol] = []
    private let live = LiveActivityController()

    var isActive: Bool { state != .idle }

    init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            Task { @MainActor in Recorder.shared.interruption(type) }
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { note in
            guard note.object is AVAudioEngine else { return }
            Task { @MainActor in Recorder.shared.configurationChanged() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in Recorder.shared.configurationChanged() }
        })
    }

    // MARK: control

    /// What each setup tried by the last start did, for the Action button's prompt.
    static var startLog = ""

    static func code(_ error: Error) -> String {
        let ns = error as NSError
        let c = UInt32(truncatingIfNeeded: ns.code)
        let chars = [24, 16, 8, 0].map { UInt8((c >> $0) & 0xFF) }
        if chars.allSatisfy({ $0 >= 32 && $0 < 127 }) { return "'" + String(decoding: chars, as: UTF8.self) + "'" }
        return "\(ns.code)"
    }

    func start(_ target: RecordTarget) async throws {
        guard state == .idle else { throw IntentFailure(message: "Already recording.") }
        let session = AVAudioSession.sharedInstance()
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else {
            throw IntentFailure(message: "CourseLoad needs the microphone. Turn it on in Settings > Apps > CourseLoad.")
        }
        // From the Action button (in the background), turn the audio session on first,
        // then show the Live Activity: once the activity starts, iOS no longer lets a
        // background app activate a session ('!pla' / '!int').
        let background = UIApplication.shared.applicationState != .active
        var log: [String] = []
        var preActivated = false
        if background {
            // A session that stops other audio isn't allowed from the background
            // ('!int'), so fall back to ones that mix with it.
            let pre: [(String, AVAudioSession.Category, AVAudioSession.CategoryOptions)] = [
                ("pre1", .record, []),
                ("pre2", .playAndRecord, [.mixWithOthers, .defaultToSpeaker]),
                ("pre3", .record, [.mixWithOthers]),
            ]
            for (name, category, options) in pre {
                do {
                    try session.setCategory(category, mode: .default, options: options)
                    try session.setActive(true)
                    preActivated = true
                    log.append("\(name) ok")
                    break
                } catch {
                    log.append("\(name) \(Recorder.code(error))")
                }
            }
        }
        live.start(target: target, state: .init(timerStart: Date(), pausedAt: nil, status: "recording", levels: [], marks: 0))
        let journal = PartJournal(target: target, startedAt: Date())
        let writer: AACWriter
        do { writer = try AACWriter(url: journal.audioURL) } catch { live.endAll(); throw error }
        sink.begin(writer)
        // In the foreground one plain setup works. From the Action button (in the
        // background) iOS is pickier, so try a few setups in turn and keep a note of
        // what failed, which the open-the-app prompt shows.
        // Each try waits a little longer first: iOS only allows the microphone once it
        // counts the Live Activity as showing, which can lag the request.
        let setups: [(String, AVAudioSession.Category, AVAudioSession.CategoryOptions, UInt64)] = background ? [
            ("B", .record, [.mixWithOthers], 0),
            ("C", .playAndRecord, [.mixWithOthers, .defaultToSpeaker], 0),
            ("D", .record, [.mixWithOthers], 700),
        ] : [("A", .record, [], 0)]
        if background { log.append("activity \(live.stateName)") }
        var started = false
        if preActivated {
            do {
                try startEngine()
                started = true
                log.append("engine ok")
            } catch {
                log.append("engine \(Recorder.code(error))")
                engine.stop()
                engine.reset()
            }
            // Test 2: a fresh engine, made now that the session is on (the old one was
            // made at launch, before it).
            if !started {
                engine = AVAudioEngine()
                do {
                    try startEngine()
                    started = true
                    log.append("engine2 ok")
                } catch {
                    log.append("engine2 \(Recorder.code(error))")
                    engine.stop()
                    engine.reset()
                }
            }
            // Test 3 (diagnostic only): can AVAudioRecorder record right now?
            if !started {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("probe.aac")
                let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000,
                                               AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96_000]
                do {
                    let rec = try AVAudioRecorder(url: url, settings: settings)
                    log.append(rec.record() ? "rec ok" : "rec false")
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    rec.stop()
                    rec.deleteRecording()
                } catch {
                    log.append("rec \(Recorder.code(error))")
                }
            }
        }
        for (name, category, options, waitMs) in (started ? [] : setups) {
            if waitMs > 0 { try? await Task.sleep(nanoseconds: waitMs * 1_000_000) }
            do {
                try session.setCategory(category, mode: .default, options: options)
                try session.setActive(true)
            } catch {
                log.append("\(name) session \(Recorder.code(error)) [\(live.stateName)]")
                continue
            }
            do {
                try startEngine()
                started = true
                if background { log.append("\(name) ok") }
                break
            } catch {
                log.append("\(name) engine \(Recorder.code(error))")
                engine.stop()
                engine.reset()
            }
        }
        Recorder.startLog = log.joined(separator: ", ")
        guard started else {
            _ = sink.end()
            live.endAll()
            throw NSError(domain: "CourseLoad.start", code: 1, userInfo: [NSLocalizedDescriptionKey: Recorder.startLog])
        }
        Uploader.shared.create(journal)

        activeJournalId = journal.id
        startedAt = journal.startedAt
        self.target = target
        marks = []
        elapsed = 0
        levels = Array(repeating: 0, count: levels.count)
        state = .recording
        notice = nil
        justFinished = nil
        UIApplication.shared.isIdleTimerDisabled = false // the screen may lock; recording continues
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            Task { @MainActor in Recorder.shared.tick() }
        }
        live.update(activityState())
    }

    private func startEngine() throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw IntentFailure(message: "No microphone is available right now.")
        }
        let sink = self.sink
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            sink.handle(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    func pause() {
        guard state == .recording else { return }
        sink.setPaused(true)
        state = .paused
        pushActivity(force: true)
    }

    func resume() {
        switch state {
        case .paused:
            sink.setPaused(false)
            state = .recording
        case .interrupted:
            do {
                try AVAudioSession.sharedInstance().setActive(true)
                if !engine.isRunning { try startEngine() }
                sink.setPaused(false)
                state = .recording
                notice = nil
            } catch {
                notice = "Couldn't get the microphone back yet. Try Resume again in a moment."
            }
        default:
            return
        }
        pushActivity(force: true)
    }

    /// Stop recording. The audio keeps uploading in the background until the server has it all.
    @discardableResult
    func stop() -> PartJournal? {
        guard state != .idle, let id = activeJournalId else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        let duration = sink.end()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        ticker?.invalidate()
        ticker = nil
        Uploader.shared.update(id) {
            $0.finished = true
            $0.durationSec = duration
            $0.marks = marks
        }
        let finished = Uploader.shared.journal(id)
        live.end(state: activityState(stopped: true))
        state = .idle
        activeJournalId = nil
        target = nil
        elapsed = 0
        levels = Array(repeating: 0, count: levels.count)
        justFinished = finished
        Uploader.shared.kickInBackground()
        return finished
    }

    /// Mark an important moment. Saved on the phone; sent with the audio.
    @discardableResult
    func mark() -> Double? {
        guard state != .idle, let id = activeJournalId else { return nil }
        let t = (sink.seconds * 10).rounded() / 10
        marks.append(t)
        let all = marks
        Uploader.shared.update(id) { $0.marks = all }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        pushActivity(force: true)
        return t
    }

    // MARK: updates

    private func tick() {
        elapsed = sink.seconds
        levels.removeFirst()
        levels.append(state == .recording ? Double(sink.currentLevel) : 0)
        pushActivity(force: false)
    }

    private func activityState(stopped: Bool = false) -> RecordingActivityAttributes.ContentState {
        let status = stopped ? "stopped" : state == .interrupted ? "interrupted" : state == .paused ? "paused" : "recording"
        // The Live Activity shows 12 bars: each is the loudest of a few recent readings.
        let chunk = max(1, levels.count / 12)
        let bars = stride(from: 0, to: levels.count, by: chunk).map { i in levels[i..<min(i + chunk, levels.count)].max() ?? 0 }
        return .init(timerStart: Date().addingTimeInterval(-elapsed),
                     pausedAt: state == .recording && !stopped ? nil : elapsed,
                     status: status, levels: Array(bars.suffix(12)), marks: marks.count)
    }

    /// The Live Activity's meter updates about every 2 seconds (iOS limits how often it redraws).
    private func pushActivity(force: Bool) {
        guard state != .idle else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastActivityPush) >= 2 else { return }
        lastActivityPush = now
        live.update(activityState())
    }

    private func interruption(_ type: AVAudioSession.InterruptionType?) {
        guard state != .idle else { return }
        switch type {
        case .began:
            if state == .recording {
                sink.setPaused(true)
                state = .interrupted
                notice = "Paused by a call or Siri. It resumes when that ends, or tap Resume."
                pushActivity(force: true)
            }
        case .ended:
            if state == .interrupted { resume() }
        default:
            break
        }
    }

    /// A mic was plugged in or removed, or audio services restarted: rebuild the tap.
    private func configurationChanged() {
        guard state != .idle else { return }
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            engine.stop()
            try startEngine()
        } catch {
            sink.setPaused(true)
            state = .interrupted
            notice = "The microphone changed. Tap Resume to keep recording."
            pushActivity(force: true)
        }
    }
}

/// Starts, updates and ends the lock screen Live Activity.
@MainActor
final class LiveActivityController {
    /// Why the last Live Activity didn't start, shown if the Action button has to open the app.
    static var lastError: String?
    private var activity: Activity<RecordingActivityAttributes>?

    func start(target: RecordTarget, state: RecordingActivityAttributes.ContentState) {
        endAll()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attrs = RecordingActivityAttributes(title: target.title, className: target.className, colorHex: target.colorHex)
        do {
            activity = try Activity.request(attributes: attrs, content: .init(state: state, staleDate: nil), pushType: nil)
            LiveActivityController.lastError = nil
        } catch {
            LiveActivityController.lastError = error.localizedDescription
        }
    }

    var stateName: String {
        guard let activity else { return "none" }
        return "\(activity.activityState)"
    }

    func update(_ state: RecordingActivityAttributes.ContentState) {
        guard let activity else { return }
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    func end(state: RecordingActivityAttributes.ContentState) {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 5)) }
    }

    /// Clear any left over from a crash.
    func endAll() {
        for a in Activity<RecordingActivityAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
