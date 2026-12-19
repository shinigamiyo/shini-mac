import Accelerate
import Foundation

/// Mono 24 kHz. A missing or unrelated reference must not turn this into a voice gate.
final class SpeakerEcho {
    private struct Spectrum {
        var r, i: [Float]
        init(_ size: Int) {
            r = Array(repeating: 0, count: size)
            i = r
        }
    }

    private final class Transform {
        let forward, inverse: vDSP_DFT_Setup
        let window: [Float]
        init?(_ size: Int) {
            guard let f = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .FORWARD) else { return nil }
            guard let b = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(size), .INVERSE) else {
                vDSP_DFT_DestroySetup(f)
                return nil
            }
            forward = f
            inverse = b
            window = (0..<size).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(size))) }
        }
        deinit {
            vDSP_DFT_DestroySetup(forward)
            vDSP_DFT_DestroySetup(inverse)
        }
        func bins(_ samples: [Float], at start: Int) -> Spectrum {
            let count = window.count
            var data = Spectrum(count)
            let lo = max(0, -start), hi = min(count, samples.count - start)
            if hi > lo {
                for j in lo..<hi { data.r[j] = samples[start+j] * window[j] }
            }
            var result = Spectrum(count)
            vDSP_DFT_Execute(forward, data.r, data.i, &result.r, &result.i)
            return result
        }
        // A speaker path is short. Restrict its impulse response so independent
        // microphone speech cannot be fitted by thousands of free coefficients.
        func constrain(_ bins: inout Spectrum) {
            let n = window.count
            var impulse = reconstruct(bins)
            for j in impulse.indices {
                let t = j < n/2 ? j : j-n
                let taper = t < 0 ? Float(t + 96)/64 : Float(900-t)/480
                impulse[j] *= min(1, max(0, taper)) / Float(n)
            }
            let zero = [Float](repeating: 0, count: n)
            vDSP_DFT_Execute(forward, impulse, zero, &bins.r, &bins.i)
        }

        func reconstruct(_ bins: Spectrum) -> [Float] {
            var out = Spectrum(window.count)
            vDSP_DFT_Execute(inverse, bins.r, bins.i, &out.r, &out.i)
            return out.r
        }
    }

    private let alignment: Transform
    private let bands: Transform
    init?() {
        guard let a = Transform(16384), let b = Transform(4096) else { return nil }
        alignment = a
        bands = b
    }

    // GCC-PHAT: agreement across frequencies, independent of the volume of the speakers.
    // Timestamp jitter can put the apparent echo slightly ahead of the reference.
    private func delay(_ mic: [Float], _ ref: [Float], _ center: Int) -> Int? {
        let n = alignment.window.count
        var a = alignment.bins(mic, at: center - n/2)
        let b = alignment.bins(ref, at: center - n/2)
        for k in 0..<n {
            let r = a.r[k]*b.r[k] + a.i[k]*b.i[k]
            let i = a.i[k]*b.r[k] - a.r[k]*b.i[k]
            let weight = 1 / (sqrt(r*r + i*i) + 0.0001)
            a.r[k] = r * weight
            a.i[k] = i * weight
        }
        let response = alignment.reconstruct(a)
        var peak = Float(n) * 0.055
        var lag: Int?
        for t in -2400...4800 {
            let value = abs(response[t < 0 ? t+n : t])
            if value > peak { lag = t; peak = value }
        }
        return lag
    }

    // Estimate a short acoustic path from neighbouring spectra. Each block contributes
    // eight frames, with Hann overlap-add across block boundaries. Re-estimate lag to
    // tolerate independent microphone and application clocks and clip boundaries.
    func reduce(_ mic: [Float], reference: [Float]) -> [Float]? {
        guard mic.count == reference.count, mic.count >= 4096 else { return nil }
        let size = 4096, hop = 1024
        var output = [Float](repeating: 0, count: mic.count)
        var matched = false
        for start in stride(from: -3*hop, to: mic.count, by: 8*hop) {
            let center = min(mic.count - 1, start + 6*hop)
            let shift = delay(mic, reference, center)
            var gain = Spectrum(size)
            var part = [(mic: Spectrum, ref: Spectrum)]()
            var ratio: Float = 1
            if let shift {
                var refPower = [Float](repeating: 0.0001, count: size)
                var power: Float = 0
                for frame in -4..<12 {
                    let pos = start + frame*hop
                    let a = bands.bins(mic, at: pos)
                    let b = bands.bins(reference, at: pos - shift)
                    for k in 0..<size {
                        power += a.r[k]*a.r[k] + a.i[k]*a.i[k]
                        refPower[k] += b.r[k]*b.r[k] + b.i[k]*b.i[k]
                        gain.r[k] += a.r[k]*b.r[k] + a.i[k]*b.i[k]
                        gain.i[k] += a.i[k]*b.r[k] - a.r[k]*b.i[k]
                    }
                    if (0..<8).contains(frame) { part.append((a,b)) }
                }
                var explained: Float = 0
                for k in 0..<size {
                    explained += (gain.r[k]*gain.r[k] + gain.i[k]*gain.i[k]) / refPower[k]
                    gain.r[k] /= refPower[k]
                    gain.i[k] /= refPower[k]
                }
                ratio = max(0, 1 - explained / max(power, 0.0001))
                if ratio > 0.16 && ratio <= 0.72 { bands.constrain(&gain) }
            }
            for frame in 0..<8 {
                let pos = start + frame*hop
                guard pos < mic.count else { break }
                let lo = max(0,-pos), hi = min(size,mic.count-pos)
                if ratio > 0.72 {
                    for j in lo..<hi {
                        let w = bands.window[j]
                        output[pos+j] += mic[pos+j] * w*w / 1.5
                    }
                    continue
                }
                matched = true
                var residual = part[frame].mic
                let ref = part[frame].ref
                var before: Float = 0, after: Float = 0
                for k in 0..<size {
                    let r = residual.r[k], i = residual.i[k]
                    let er = gain.r[k]*ref.r[k] - gain.i[k]*ref.i[k]
                    let ei = gain.i[k]*ref.r[k] + gain.r[k]*ref.i[k]
                    // In double talk, destructive interference can make a real voice
                    // louder after subtraction. Permit this within a bounded range.
                    let original = r*r + i*i
                    let remainder = (r-er)*(r-er) + (i-ei)*(i-ei)
                    before += original
                    after += min(original, remainder)
                    if remainder < original * (ratio > 0.16 ? 4 : 1) {
                        residual.r[k] -= er
                        residual.i[k] -= ei
                    }
                }
                // Independent (near-end) speech increases the residual. Keep it even
                // while the far end is speaking. Only damp tails of confident matches.
                let local = after / max(before, 0.0001)
                let strength = max(ratio, local)
                let keep = min(1, max(0.008, (strength - 0.14) / 0.27))
                let samples = bands.reconstruct(residual)
                for j in lo..<hi {
                    output[pos+j] += samples[j] * bands.window[j] * keep / (1.5 * Float(size))
                }
            }
        }
        return matched ? output : nil
    }
}
