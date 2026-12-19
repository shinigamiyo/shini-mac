import AVFoundation
import ShiniCore

/// Used only on CaptureSession's serial queue. Each part is an independent M4A.
final class ChannelWriter {
    let side: Side
    let start: Double
    let id = UUID()
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let firstPTS: CMTime
    private let format: CMFormatDescription
    private(set) var seconds = 0.0

    init(side: Side, start: Double, folder: URL, sample: CMSampleBuffer) throws {
        self.side = side
        self.start = start
        firstPTS = sample.presentationTimeStamp
        guard let format = sample.formatDescription,
              let asbd = format.audioStreamBasicDescription else {
            throw Problem("Неизвестный формат звука.")
        }
        self.format = format
        let clip = Clip(id: id, side: side, start: start, seconds: 0)
        writer = try AVAssetWriter(outputURL: folder.appendingPathComponent(clip.file), fileType: .m4a)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 24_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48_000
        ]
        guard asbd.mSampleRate > 0 else { throw Problem("Нет частоты входного сигнала.") }
        input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings, sourceFormatHint: format)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { throw Problem("Не удалось создать дорожку \(side.rawValue).") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Problem("Не удалось открыть аудиофайл.") }
        writer.startSession(atSourceTime: firstPTS)
    }

    func needsRotation(_ sample: CMSampleBuffer, quiet: Bool) -> Bool {
        let elapsed = CMTimeSubtract(sample.presentationTimeStamp, firstPTS).seconds
        return seconds >= 16 || (seconds >= 12 && quiet) || elapsed < 0 || abs(elapsed - seconds) > 0.5
            || sample.formatDescription != format
    }

    func append(_ sample: CMSampleBuffer) throws {
        guard input.isReadyForMoreMediaData, input.append(sample) else {
            throw writer.error ?? Problem("Не удаётся записывать \(side.rawValue). Проверьте диск.")
        }
        let offset = CMTimeSubtract(sample.presentationTimeStamp, firstPTS).seconds
        let duration = Double(sample.numSamples) / (format.audioStreamBasicDescription?.mSampleRate ?? 48_000)
        seconds = max(seconds, offset + duration)
    }

    func finish(_ completion: @escaping (Result<Clip, Error>) -> Void) {
        input.markAsFinished()
        writer.finishWriting { [self] in
            guard writer.status == .completed, seconds > 0 else {
                completion(.failure(writer.error ?? Problem("Пустая дорожка \(side.rawValue).")))
                return
            }
            completion(.success(Clip(id: id, side: side, start: start, seconds: seconds)))
        }
    }
}

enum Level {
    static func peak(_ buffer: CMSampleBuffer) -> Float {
        guard let sound = buffer.formatDescription?.audioStreamBasicDescription else { return 0 }
        return (try? buffer.withAudioBufferList { buffers, _ -> Float in
            let big = sound.mFormatFlags & kAudioFormatFlagIsBigEndian != 0
            var peak: Float = 0
            for b in buffers {
                guard let data = b.mData else { continue }
                if sound.mFormatFlags & kAudioFormatFlagIsFloat != 0 && sound.mBitsPerChannel == 32 {
                    let samples = data.assumingMemoryBound(to: UInt32.self)
                    for i in stride(from: 0, to: Int(b.mDataByteSize) / 4, by: 1) {
                        let value = Float(bitPattern: big ? UInt32(bigEndian: samples[i]) : UInt32(littleEndian: samples[i]))
                        if value.isFinite { peak = max(peak, abs(value)) }
                    }
                } else if sound.mBitsPerChannel == 16 {
                    let samples = data.assumingMemoryBound(to: Int16.self)
                    for i in stride(from: 0, to: Int(b.mDataByteSize) / 2, by: 1) {
                        peak = max(peak, abs(Float(big ? Int16(bigEndian: samples[i]) : Int16(littleEndian: samples[i]))) / 32768)
                    }
                } else if sound.mBitsPerChannel == 32 {
                    let samples = data.assumingMemoryBound(to: Int32.self)
                    for i in stride(from: 0, to: Int(b.mDataByteSize) / 4, by: 1) {
                        peak = max(peak, abs(Float(big ? Int32(bigEndian: samples[i]) : Int32(littleEndian: samples[i]))) / 2147483648)
                    }
                }
            }
            return min(1, peak)
        }) ?? 0
    }
}
