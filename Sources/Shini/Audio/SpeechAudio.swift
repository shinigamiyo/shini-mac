import AVFoundation
import ShiniCore

/// The original player and archive always use the source files. A temporary input
/// lives only for the corresponding recognition request, including cancellation.
final class SpeechAudio {
    let url: URL
    private let folder: URL?
    private init(_ url: URL, folder: URL? = nil) {
        self.url = url
        self.folder = folder
    }
    deinit { if let folder { try? FileManager.default.removeItem(at: folder) } }

    // Wait for the paired rotation, but don't strand a microphone if the other
    // stream never starts. Stop processes any outstanding parts without this gate.
    static func ready(_ clip: Clip, in meeting: Meeting, now: Double) -> Bool {
        let end = clip.start + clip.seconds
        return clip.side == .system || now > end + 1 ||
            meeting.clips.contains { $0.side == .system && $0.start < end &&
                $0.start + $0.seconds >= end - 0.15 && $0.start + $0.seconds > clip.start }
    }

    private static func mono(_ url: URL) throws -> [Float]? {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard format.sampleRate == 24000, format.channelCount == 1, file.length > 0, file.length <= 480000,
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        try file.read(into: pcm)
        guard pcm.frameLength > 0, let data = pcm.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(pcm.frameLength)))
    }

    static func prepare(_ clip: Clip, in meeting: Meeting, folder: URL) async throws -> SpeechAudio {
        try Task.checkCancellation()
        let input = SpeechAudio(folder.appendingPathComponent(clip.file))
        guard clip.side == .microphone, clip.seconds <= 20 else { return input }
        let refs = meeting.clips.filter {
            $0.side == .system && $0.start < clip.start + clip.seconds && $0.start + $0.seconds > clip.start
        }
        guard !refs.isEmpty, let mic = try? mono(input.url), let filter = SpeakerEcho() else { return input }
        var reference = [Float](repeating: 0, count: mic.count)
        for ref in refs {
            try Task.checkCancellation()
            guard let samples = try? mono(folder.appendingPathComponent(ref.file)) else { continue }
            let offset = Int(((ref.start - clip.start) * 24000).rounded())
            let lo = max(0, -offset), hi = min(samples.count, mic.count - offset)
            if hi > lo {
                reference.replaceSubrange((lo+offset)..<(hi+offset), with: samples[lo..<hi])
            }
        }
        guard let clean = filter.reduce(mic, reference: reference),
              let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1),
              let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(clean.count)),
              let samples = pcm.floatChannelData else { return input }
        try Task.checkCancellation()
        pcm.frameLength = AVAudioFrameCount(clean.count)
        clean.withUnsafeBufferPointer { samples[0].update(from: $0.baseAddress!, count: $0.count) }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("com.shinigamiyo.shini.voice-\(getpid())_" + UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let output = SpeechAudio(dir.appendingPathComponent("speech.m4a"), folder: dir)
        let file = try AVAudioFile(forWriting: output.url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 24000,
            AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48000
        ])
        try file.write(from: pcm)
        file.close()
        return output
    }

    static func batch(_ clips: [Clip], in meeting: Meeting, folder: URL, recognizer: LocalRecognizer) async throws -> [[Line]] {
        var inputs = [SpeechAudio]()
        for clip in clips { inputs.append(try await prepare(clip, in: meeting, folder: folder)) }
        defer { withExtendedLifetime(inputs) {} }
        try Task.checkCancellation()
        return try await recognizer.transcribe(zip(clips, inputs).map { ($0, $1.url) })
    }

    static func recognize(_ clip: Clip, in meeting: Meeting, folder: URL, using prefs: Preferences) async throws -> [Line] {
        let input = try await prepare(clip, in: meeting, folder: folder)
        defer { withExtendedLifetime(input) {} }
        try Task.checkCancellation()
        return try await Transcriber.run(clip, at: input.url, using: prefs)
    }
}
