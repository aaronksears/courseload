import AVFoundation
import Foundation

// Plays a lecture's parts as one long recording.

final class LecturePlayerModel: ObservableObject {
    @Published var time: Double = 0
    @Published var playing = false
    @Published var rate: Float = 1
    @Published var error: String?

    private(set) var parts: [FullRecording.Part] = []
    private var offsets: [Double] = []
    private var player: AVPlayer?
    private var index = -1
    private var observer: Any?
    private var endObserver: NSObjectProtocol?

    static let rates: [Float] = [1, 1.25, 1.5, 2]

    var total: Double { (offsets.last ?? 0) + (parts.last?.duration_sec ?? 0) }
    var anyPlayable: Bool { parts.contains { $0.playable } }

    func configure(_ rec: FullRecording) {
        let same = rec.parts.map { "\($0.id):\($0.playable)" } == parts.map { "\($0.id):\($0.playable)" }
        parts = rec.parts
        offsets = rec.offsets
        if !same { stop(); index = -1 }
    }

    func toggle() {
        if playing { pause(); return }
        if player == nil || index < 0 {
            seek(time, play: true)
        } else {
            startSession()
            player?.playImmediately(atRate: rate)
            playing = true
        }
    }

    func pause() {
        player?.pause()
        playing = false
    }

    func skip(_ d: Double) { seek(time + d, play: playing) }

    func cycleRate() {
        let i = Self.rates.firstIndex(of: rate) ?? 0
        rate = Self.rates[(i + 1) % Self.rates.count]
        if playing { player?.rate = rate }
    }

    /// Jumps to t seconds on the combined timeline.
    func seek(_ t: Double, play: Bool = true) {
        let target = max(0, min(t, total > 0 ? total : t))
        guard !parts.isEmpty else { return }
        var i = parts.indices.last!
        for (j, o) in offsets.enumerated() where target < o + parts[j].duration_sec { i = j; break }
        var offset = target - offsets[i]
        if !parts[i].playable {
            guard let next = parts.indices.first(where: { $0 > i && parts[$0].playable }) else { return }
            i = next
            offset = 0
        }
        time = offsets[i] + offset
        load(i)
        player?.seek(to: CMTime(seconds: offset, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if play {
            startSession()
            player?.playImmediately(atRate: rate)
            playing = true
        }
    }

    private func load(_ i: Int) {
        guard i != index || player == nil, let api = APIClient.shared else { return }
        stop()
        index = i
        let req = api.makeRequest("GET", "/parts/\(parts[i].id)/audio")
        let asset = AVURLAsset(url: req.url!, options: ["AVURLAssetHTTPHeaderFieldsKey": req.allHTTPHeaderFields ?? [:]])
        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        player = p
        let base = offsets[i]
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.index == i else { return }
                self.time = base + t.seconds
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let next = self.parts.indices.first(where: { $0 > i && self.parts[$0].playable }) {
                    self.seek(self.offsets[next], play: true)
                } else {
                    self.playing = false
                }
            }
        }
    }

    func stop() {
        if let observer { player?.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        observer = nil
        endObserver = nil
        player?.pause()
        player = nil
        playing = false
    }

    private func startSession() {
        #if os(iOS)
        // The recorder owns the audio session while it records; leave it alone then.
        let s = AVAudioSession.sharedInstance()
        if s.category == .record || s.category == .playAndRecord { return }
        try? s.setCategory(.playback, mode: .spokenAudio)
        try? s.setActive(true)
        #endif
    }
}
