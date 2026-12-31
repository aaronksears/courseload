import AVFoundation
import CoreImage
import ImageIO
import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

/// Your own photo or video as the background. It stays on this device. A video is kept without its sound, so it can never
/// interrupt music or a recording.
@MainActor
final class OwnMedia {
    static let shared = OwnMedia()
    private static let key = "b.own"
    private static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CourseLoad Background", isDirectory: true) }
    private static func photo(_ id: String) -> URL { folder.appendingPathComponent(id + ".jpg") }
    private static func movie(_ id: String) -> URL { folder.appendingPathComponent(id + ".mov") }

    /// What's on screen: the photo, or the video's newest frame.
    private var frame: CIImage?
    private var player: AVPlayer?, output: AVPlayerItemVideoOutput?, clock: Timer?, ended: Any?
    private struct Seat { weak var layer: OwnLayer? }
    private var seats: [Seat] = []

    /// The one saved earlier, if its files are still there.
    static func saved() -> Own? {
        guard let d = UserDefaults.standard.data(forKey: key), let o = try? JSONDecoder().decode(Own.self, from: d),
              FileManager.default.fileExists(atPath: photo(o.id).path), !o.video || FileManager.default.fileExists(atPath: movie(o.id).path) else { return nil }
        return o
    }

    // MARK: choosing

    struct Unreadable: LocalizedError { var errorDescription: String? { "That file couldn't be opened as a photo or video." } }

    /// Copies a photo or video in and puts it behind the app. The old one is kept until the new one is ready.
    func use(_ file: URL) async throws {
        let id = UUID().uuidString.lowercased(), movie = Self.movie(id), photo = Self.photo(id)
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let video = UTType(filenameExtension: file.pathExtension)?.conforms(to: .audiovisualContent) ?? false
        do {
            try await Task.detached(priority: .userInitiated) {
                if video { try await Self.silent(file, to: movie) }
                try await Self.still(video ? movie : file, video: video, to: photo)
            }.value
        } catch { try? FileManager.default.removeItem(at: movie); try? FileManager.default.removeItem(at: photo); throw error }
        let old = Look.shared.own, new = Own(id: id, video: video)
        UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: Self.key)
        Look.shared.own = new; LookStore.shared.pick(Backdrop.own); load()
        if let old { Self.erase(old) }
    }
    func remove() {
        guard let old = Look.shared.own else { return }
        if Look.shared.backdrop == .own { LookStore.shared.pick(Backdrop.ink) }
        UserDefaults.standard.removeObject(forKey: Self.key); Look.shared.own = nil; load(); Self.erase(old)
    }
    private static func erase(_ o: Own) { for f in [photo(o.id), movie(o.id)] { try? FileManager.default.removeItem(at: f) } }

    /// Only the picture, at most 1080p.
    private nonisolated static func silent(_ from: URL, to: URL) async throws {
        let asset = AVURLAsset(url: from), all = AVMutableComposition()
        guard let track = try await asset.loadTracks(withMediaType: .video).first, let copy = all.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Unreadable() }
        let (range, turned) = try await track.load(.timeRange, .preferredTransform)
        try copy.insertTimeRange(range, of: track, at: .zero); copy.preferredTransform = turned
        guard let out = AVAssetExportSession(asset: all, presetName: AVAssetExportPresetHEVC1920x1080) ?? AVAssetExportSession(asset: all, presetName: AVAssetExportPreset1920x1080) else { throw Unreadable() }
        try await out.export(to: to, as: .mov)
    }
    /// A photo no bigger than a screen needs, turned the right way up and without its location. For a video, its first frame.
    private nonisolated static func still(_ from: URL, video: Bool, to: URL) async throws {
        var image: CGImage?
        if video {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: from)); g.appliesPreferredTrackTransform = true
            image = try await g.image(at: .zero).image
        } else if let s = CGImageSourceCreateWithURL(from as CFURL, nil) {
            image = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3200] as CFDictionary)
        }
        guard let image, let d = CGImageDestinationCreateWithURL(to as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { throw Unreadable() }
        CGImageDestinationAddImage(d, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(d) else { throw Unreadable() }
    }

    // MARK: showing

    private func load() {
        clock?.invalidate(); clock = nil; player?.pause(); player = nil; output = nil; if let ended { NotificationCenter.default.removeObserver(ended) }; ended = nil
        frame = Look.shared.own.flatMap { CIImage(contentsOf: Self.photo($0.id)) }
        if let o = Look.shared.own, o.video {
            let item = AVPlayerItem(url: Self.movie(o.id)), out = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferMetalCompatibilityKey as String: true])
            item.add(out)
            let p = AVPlayer(playerItem: item); p.isMuted = true; p.actionAtItemEnd = .none; p.preventsDisplaySleepDuringVideoPlayback = false
            ended = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak p] _ in p?.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) }
            player = p; output = out
            // Which way up it was filmed.
            Task { [weak self] in if let t = try? await item.asset.loadTracks(withMediaType: .video).first, let m = try? await t.load(.preferredTransform), self?.output === out { self?.turned = m } }
        }
        turned = .identity; redraw(); settle()
    }
    private var turned = CGAffineTransform.identity
    func join(_ l: OwnLayer) { seats.removeAll { $0.layer == nil }; if frame == nil { load() }; seats.append(Seat(layer: l)); settle() }
    /// Every page has a background of its own, but they all show the same moment. It plays only while one of them can be seen.
    func settle() {
        let on = player != nil && seats.contains { $0.layer?.awake == true }
        if on, clock == nil {
            player?.play()
            let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common); clock = t
        } else if !on, clock != nil { clock?.invalidate(); clock = nil; player?.pause() }
    }
    private func tick() {
        guard seats.contains(where: { $0.layer?.awake == true }) else { settle(); return }
        guard let output, case let now = output.itemTime(forHostTime: CACurrentMediaTime()), output.hasNewPixelBuffer(forItemTime: now), let b = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) else { return }
        // Video transforms count from the top, Core Image from the bottom.
        let raw = CIImage(cvPixelBuffer: b), flip = CGAffineTransform(scaleX: 1, y: -1), up = turned.isIdentity ? raw : raw.transformed(by: flip.concatenating(turned).concatenating(flip))
        frame = up.transformed(by: .init(translationX: -up.extent.minX, y: -up.extent.minY)); redraw()
    }
    private func redraw() { for s in seats where s.layer?.awake == true || player == nil || clock == nil { s.layer?.draw() } }

    /// The picture filling a size, with the sliders applied: softer, and more or less colorful, over the paper.
    func painted(_ size: CGSize, _ look: Film.Look) -> CIImage? {
        if frame == nil, Look.shared.own != nil { load() }
        guard let f = frame, f.extent.width > 0 else { return nil }
        let k = max(size.width / f.extent.width, size.height / f.extent.height), box = CGRect(origin: .zero, size: size), n = look.tune
        var i = f.transformed(by: CGAffineTransform(translationX: size.width / 2 - f.extent.width * k / 2, y: size.height / 2 - f.extent.height * k / 2).scaledBy(x: k, y: k))
        if n.softness > 0.01 { i = i.clampedToExtent().applyingGaussianBlur(sigma: n.softness * n.softness * max(size.width, size.height) * 0.05) }
        if abs(n.color - 0.5) > 0.01 { i = i.applyingFilter("CIColorControls", parameters: ["inputSaturation": n.color < 0.5 ? n.color * 2 : 1 + (n.color - 0.5) * 1.4]) }
        let paper = CIImage(color: CIColor(cgColor: NativeColor(hex: look.inks.paper).cgColor)).cropped(to: box)
        return i.cropped(to: box).applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: n.opacity)]).composited(over: paper)
    }
    static let device = MTLCreateSystemDefaultDevice()
    static let queue = device?.makeCommandQueue()
    static let ci = queue.map { CIContext(mtlCommandQueue: $0, options: [.cacheIntermediates: false]) } ?? CIContext()
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A still picture, for Settings and the widgets.
    func picture(_ look: Film.Look, _ size: CGSize) -> CGImage? {
        let px = CGSize(width: size.width * 2, height: size.height * 2)
        return painted(px, look).flatMap { Self.ci.createCGImage($0, from: CGRect(origin: .zero, size: px), format: .RGBA8, colorSpace: Self.space) }
    }
}

/// Your own picture in a window.
final class OwnLayer: PaintLayer {
    var awake = false { didSet { if awake != oldValue { MainActor.assumeIsolated { OwnMedia.shared.settle() } } } }
    override init(_ look: Film.Look) {
        super.init(look)
        device = OwnMedia.device; framebufferOnly = false
        MainActor.assumeIsolated { OwnMedia.shared.join(self) }
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(at t: Double = 0) {
        MainActor.assumeIsolated {
            guard drawableSize.width > 1, superlayer != nil, let i = OwnMedia.shared.painted(drawableSize, look), let d = nextDrawable(), let b = OwnMedia.queue?.makeCommandBuffer() else { return }
            let to = CIRenderDestination(mtlTexture: d.texture, commandBuffer: b); to.colorSpace = OwnMedia.space; to.isFlipped = true
            guard (try? OwnMedia.ci.startTask(toRender: i, from: CGRect(origin: .zero, size: drawableSize), to: to, at: .zero)) != nil else { return }
            b.commit(); b.waitUntilScheduled(); d.present()
        }
    }
}
