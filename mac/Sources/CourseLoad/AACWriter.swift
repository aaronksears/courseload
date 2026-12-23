import AVFoundation
import Foundation

/// Encodes mono PCM to AAC and appends it to a file as ADTS frames.
///
/// ADTS is a plain stream of self-contained frames, so the file is valid at
/// every moment: it can be uploaded while it grows, and nothing is lost if the
/// app or Mac stops suddenly. Browsers and ffmpeg play it directly.
final class AACWriter {
    static let sampleRate: Double = 48_000
    static let bitRate = 48_000

    let pcmFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: AACWriter.sampleRate,
                                  channels: 1, interleaved: false)!
    private let aacFormat: AVAudioFormat
    private let converter: AVAudioConverter
    private let handle: FileHandle
    private(set) var framesWritten: Int64 = 0 // PCM frames encoded

    var seconds: Double { Double(framesWritten) / AACWriter.sampleRate }

    init(url: URL) throws {
        var desc = AudioStreamBasicDescription(
            mSampleRate: AACWriter.sampleRate, mFormatID: kAudioFormatMPEG4AAC,
            mFormatFlags: UInt32(MPEG4ObjectID.AAC_LC.rawValue), mBytesPerPacket: 0, mFramesPerPacket: 1024,
            mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        guard let aac = AVAudioFormat(streamDescription: &desc),
              let conv = AVAudioConverter(from: pcmFormat, to: aac) else {
            throw NSError(domain: "CourseLoad", code: 1, userInfo: [NSLocalizedDescriptionKey: "AAC encoder unavailable"])
        }
        conv.bitRate = AACWriter.bitRate
        aacFormat = aac
        converter = conv
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    deinit { try? handle.close() }

    func write(_ pcm: AVAudioPCMBuffer) {
        framesWritten += Int64(pcm.frameLength)
        var fed = false
        while true {
            let out = AVAudioCompressedBuffer(format: aacFormat, packetCapacity: 16,
                                              maximumPacketSize: max(converter.maximumOutputPacketSize, 1536))
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, inputStatus in
                if fed {
                    inputStatus.pointee = .noDataNow
                    return nil
                }
                fed = true
                inputStatus.pointee = .haveData
                return pcm
            }
            appendPackets(out)
            if status != .haveData || out.packetCount == 0 { break }
        }
    }

    /// Flush what the encoder is still holding (call once at the end).
    func finish() {
        var done = false
        for _ in 0..<8 {
            let out = AVAudioCompressedBuffer(format: aacFormat, packetCapacity: 16,
                                              maximumPacketSize: max(converter.maximumOutputPacketSize, 1536))
            var error: NSError?
            let status = converter.convert(to: out, error: &error) { _, inputStatus in
                inputStatus.pointee = .endOfStream
                return nil
            }
            appendPackets(out)
            if status == .endOfStream || status == .error || out.packetCount == 0 { done = true }
            if done { break }
        }
        try? handle.synchronize()
    }

    private func appendPackets(_ buf: AVAudioCompressedBuffer) {
        guard buf.packetCount > 0, let descs = buf.packetDescriptions else { return }
        var data = Data()
        for i in 0..<Int(buf.packetCount) {
            let d = descs[i]
            let size = Int(d.mDataByteSize)
            data.append(contentsOf: AACWriter.adtsHeader(payload: size))
            data.append(buf.data.advanced(by: Int(d.mStartOffset)).assumingMemoryBound(to: UInt8.self), count: size)
        }
        try? handle.write(contentsOf: data)
    }

    /// 7-byte ADTS header: AAC-LC, 48 kHz (index 3), mono.
    static func adtsHeader(payload: Int) -> [UInt8] {
        let len = payload + 7
        let profile = 1 // AAC-LC (object type 2) minus 1
        let freqIndex = 3
        let channels = 1
        return [
            0xFF, 0xF1,
            UInt8((profile << 6) | (freqIndex << 2) | (channels >> 2)),
            UInt8(((channels & 3) << 6) | (len >> 11)),
            UInt8((len & 0x7FF) >> 3),
            UInt8(((len & 7) << 5) | 0x1F),
            0xFC,
        ]
    }

    /// Length of an ADTS file in seconds, by counting its frames (for a recording
    /// that was cut off by a crash or a dead battery).
    static func duration(of url: URL) -> Double {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return 0 }
        var i = 0, frames = 0
        let n = data.count
        while i + 7 <= n {
            guard data[i] == 0xFF, data[i + 1] & 0xF0 == 0xF0 else { break }
            let len = (Int(data[i + 3] & 0x03) << 11) | (Int(data[i + 4]) << 3) | (Int(data[i + 5] & 0xE0) >> 5)
            if len < 7 || i + len > n { break }
            frames += 1
            i += len
        }
        return Double(frames * 1024) / sampleRate
    }
}
