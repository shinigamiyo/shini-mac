import AVFoundation
import ShiniCore

/// Short, disposable display history. Never used to mute an input or determine
/// whether buffers are arriving. CaptureSession confines this to its audio queue.
final class EchoMeter {
    private var mic = [Float]()
    private var call = [Float]()
    private let filter = SpeakerEcho()
    private let capacity = 16384
    private var checkedAt = -1.0
    private var displayed: Float?

    func reset() {
        mic.removeAll(keepingCapacity: true)
        call.removeAll(keepingCapacity: true)
        checkedAt = -1
        displayed = nil
    }

    func append(_ sample: CMSampleBuffer, side: Side) {
        guard let format = sample.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              format.mSampleRate >= 8000, format.mSampleRate <= 192000,
              sample.numSamples <= 32768 else { return }
        let stride = Int(format.mBytesPerFrame)
        let floating = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let bits = format.mBitsPerChannel
        guard (bits == 32 || (bits == 16 && !floating)), stride >= Int(bits / 8) else { return }
        let count = Int((Double(sample.numSamples) * 24000 / format.mSampleRate).rounded())
        guard count > 0 else { return }
        try? sample.withAudioBufferList { buffers, _ in
            guard let first = buffers.first, let data = first.mData,
                  Int(first.mDataByteSize) >= sample.numSamples * stride else { return }
            var part = [Float](repeating: 0, count: count)
            for i in part.indices {
                let pos = min(sample.numSamples-1, Int(Double(i) * format.mSampleRate / 24000)) * stride
                if floating {
                    part[i] = data.loadUnaligned(fromByteOffset: pos, as: Float.self)
                } else if bits == 16 {
                    part[i] = Float(data.loadUnaligned(fromByteOffset: pos, as: Int16.self)) / 32768
                } else {
                    part[i] = Float(data.loadUnaligned(fromByteOffset: pos, as: Int32.self)) / 2147483648
                }
            }
            append(part, side: side)
        }
    }

    func append(_ part: [Float], side: Side) {
        // Trim in large blocks, not once per audio callback.
        if side == .microphone {
            mic.append(contentsOf: part)
            if mic.count > 2 * capacity { mic.removeFirst(mic.count - capacity) }
        } else {
            call.append(contentsOf: part)
            if call.count > 2 * capacity { call.removeFirst(call.count - capacity) }
        }
    }

    func peak(at time: Double) -> Float? {
        if time - checkedAt < 0.15 { return displayed }
        checkedAt = time
        displayed = nil
        let n = min(capacity, mic.count, call.count)
        guard n >= 4096 else { return nil }
        let input = Array(mic.suffix(n))
        guard let clean = filter?.reduce(input, reference: Array(call.suffix(n))) else { return nil }
        var original: Float = 0, residual: Float = 0, peak: Float = 0
        for i in max(0,n - 4800)..<n {
            original += input[i]*input[i]
            residual += clean[i]*clean[i]
            peak = max(peak, abs(clean[i]))
        }
        displayed = residual < 0.10 * original || peak < 0.003 ? 0 : min(1,peak)
        return displayed
    }
}
