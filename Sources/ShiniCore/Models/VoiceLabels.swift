#if !SHINI_LITE || SHINI_VOICES
import Foundation
import SpeakerKit
import WhisperKit

struct SpeechTurn {
    let start: Double
    let end: Double
    let voice: Int?
}

package struct VoiceAnalysis {
    package let lines: [Line]
    package let labels: [UUID: Int]
    package let alignedWordCount: Int
    package let samples: [Int: [Float]]
}

package enum VoiceLabels {
    /// Each remote clip is decoded at WhisperKit's 16 kHz. Keep real gaps on
    /// the meeting timeline so that mic-only periods never shift the labels.
    package static func assign(_ page: Meeting, library: Library, compare: Bool,
                               engine: VoiceEngine = .speakerKit, count: Int? = nil, whisper: Bool = false) async throws -> VoiceAnalysis {
        let root = try engine.ready()
        if let count, !(1...12).contains(count) { throw Problem("Укажите от 1 до 12 собеседников.") }
        let clips = page.clips.filter { $0.side == .system }
        let rate = 16_000.0
        guard page.hasAudio, page.complete, !clips.isEmpty,
              page.duration > 0, page.duration <= 3 * 3600 else {
            throw Problem("Для разделения нужен расшифрованный звук звонка до трёх часов.")
        }
        var audioBuffer = [Float](repeating: 0, count: Int(ceil(page.duration * rate)))
        for clip in clips {
            try Task.checkCancellation()
            guard clip.start >= 0, clip.start < page.duration, clip.seconds > 0, clip.seconds <= page.duration + 0.1 else {
                throw Problem("Повреждена временная шкала.")
            }
            let start = Int((clip.start * rate).rounded())
            let signal = try AudioProcessor.loadAudioAsFloatArray(fromPath: library.file(page.id, clip).path)
            let length = min(signal.count, audioBuffer.count - start, Int(clip.seconds * rate))
            audioBuffer.replaceSubrange(start..<(start + length), with: signal.prefix(length))
        }
        try Task.checkCancellation()
        let (timed, wordCount) = whisper ? try await WhisperTiming.refine(page, audio: audioBuffer) : (page, 0)
        try Task.checkCancellation()
        let turns: [SpeechTurn]
        let vectors: [Int: [Float]]
        switch engine {
        case .speakerKit:
            let kit = try await SpeakerKit(PyannoteConfig(modelFolder: root.path, download: false,
                                                          load: true, verbose: false))
            let options = PyannoteDiarizationOptions(numberOfSpeakers: count, useExclusiveReconciliation: false)
            let result = try await kit.diarize(audioArray: audioBuffer, options: options)
            turns = result.segments.map {
                SpeechTurn(start: Double($0.startTime), end: Double($0.endTime), voice: $0.speaker.speakerId)
            }
            vectors = compare ? result.speakerCentroidEmbeddings : [:]
        case .fluid:
            #if SHINI_FLUID
            (turns, vectors) = try await FluidVoices.analyze(audioBuffer, at: root, count: count, compare: compare)
            #else
            throw Problem("Эта сборка не поддерживает FluidAudio.")
            #endif
        }
        try Task.checkCancellation()
        let numbers = aligned(timed, turns: turns)
        let labels = numbers.labels
        guard !labels.isEmpty else {
            throw Problem("Уверенных совпадений нет. Нужна расшифровка с началом и концом реплик.")
        }
        var samples = [Int: [Float]]()
        if compare {
            let cleanSpeech = isolatedSeconds(turns)
            for (cluster, number) in numbers.byCluster {
                // A brief interjection or a cluster containing only cross-talk
                // is not a suitable example for a persistent identity.
                if cleanSpeech[cluster, default: 0] >= 3, let vector = vectors[cluster],
                   VoiceProfile.similarity(vector, vector) != nil { samples[number] = vector }
            }
        }
        return VoiceAnalysis(lines: numbers.lines, labels: labels, alignedWordCount: wordCount, samples: samples)
    }

    static func isolatedSeconds(_ turns: [SpeechTurn]) -> [Int: Double] {
        let edges = turns.flatMap { turn -> [(Double, Int, Int)] in
            guard let id = turn.voice, turn.end > turn.start else { return [] }
            return [(turn.start, id, 1), (turn.end, id, -1)]
        }.sorted { $0.0 < $1.0 }
        var active = [Int: Int]()
        var seconds = [Int: Double]()
        var last = 0.0
        for (time, id, change) in edges {
            if active.count == 1, let solo = active.keys.first {
                seconds[solo, default: 0] += time - last
            }
            active[id, default: 0] += change
            if active[id] == 0 { active.removeValue(forKey: id) }
            last = time
        }
        return seconds
    }

    static func match(_ lines: [Line], turns: [SpeechTurn]) -> [UUID: Int] {
        var page = Meeting(title: "Test", project: "", source: "")
        page.lines = lines
        return aligned(page, turns: turns).labels
    }

    static func aligned(_ page: Meeting, turns: [SpeechTurn]) -> (lines: [Line], labels: [UUID: Int], byCluster: [Int: Int]) {
        let sorted = turns.sorted { $0.start < $1.start }
        var result = [Line]()
        var numbers = [Int: Int]()
        let protected = page.protectedLines
        var cursor = 0
        for line in page.lines.sorted(by: { $0.at < $1.at }) {
            guard line.side == .system, let end = line.end, end > line.at else {
                result.append(line)
                continue
            }
            while cursor < sorted.count && sorted[cursor].end <= line.at { cursor += 1 }
            let candidates = sorted[cursor...].prefix { $0.start < end }
            // Distinguish a speaker change from two simultaneous voices.
            // Ignore sub-frame jitter. Do not bridge true overlap during gap filling.
            func simultaneous(_ start: Double, _ stop: Double) -> Bool {
                let tolerance = min(0.10, (stop - start) * 0.3)
                for (i, a) in candidates.enumerated() where a.voice != nil && a.end > start && a.start < stop {
                    for b in candidates.dropFirst(i + 1) {
                        if b.start >= min(stop, a.end) { break }
                        if let id = b.voice, id != a.voice,
                           min(stop, a.end, b.end) - max(start, a.start, b.start) >= tolerance { return true }
                    }
                }
                return false
            }
            func best(_ start: Double, _ stop: Double) -> Int? {
                var overlap = [Int: Double]()
                for turn in candidates {
                    guard let id = turn.voice else { continue }
                    let length = min(turn.end, stop) - max(turn.start, start)
                    if length > 0 { overlap[id, default: 0] += length }
                }
                let ranked = overlap.sorted { $0.value > $1.value }
                guard let first = ranked.first, first.value >= (stop - start) * 0.55,
                      ranked.count == 1 || first.value > ranked[1].value * 1.5 else { return nil }
                return first.key
            }
            func append(_ row: Line, _ cluster: Int?) {
                var copy = row
                if let cluster, numbers[cluster] == nil { numbers[cluster] = numbers.count + 1 }
                copy.voice = cluster.flatMap { numbers[$0] }
                result.append(copy)
            }
            // Never duplicate a manually supplied name or split a cited passage.
            guard let words = line.words, !words.isEmpty, line.name == nil,
                  !protected.contains(line.id), line.original == nil,
                  words.map(\.text).joined(separator: " ") == line.text else {
                var preserved = line
                if let timings = line.words {
                    let voices = Set(timings.compactMap { best($0.at, $0.end) })
                    preserved.mixedVoices = voices.count > 1 ? true : nil
                }
                if simultaneous(line.at, end) { preserved.mixedVoices = true }
                append(preserved, preserved.mixedVoices == true ? nil : best(line.at, end))
                continue
            }
            let overlaps = words.map { simultaneous($0.at, $0.end) }
            var ids = words.indices.map { overlaps[$0] ? nil : best(words[$0].at, words[$0].end) }
            // A word timestamp can straddle the edge of a voice segment.
            // Bridge only short gaps, never overlap or two different neighbours.
            let evidence = ids
            for i in words.indices where ids[i] == nil && !overlaps[i] {
                let word = words[i]
                let nearby = Set(candidates.compactMap { turn -> Int? in
                    guard turn.start < word.end + 0.24, turn.end > word.at - 0.24 else { return nil }
                    return turn.voice
                })
                let left = i > 0 ? evidence[i - 1] : nil
                let right = i + 1 < words.count ? evidence[i + 1] : nil
                guard left == nil || right == nil || left == right else { continue }
                if let neighbour = left ?? right, nearby == [neighbour] {
                    ids[i] = neighbour
                } else if nearby.isEmpty, let left, left == right, word.end - word.at < 0.45 {
                    ids[i] = left
                }
            }
            var start = 0
            for i in 1...words.count {
                if i == words.count || ids[i] != ids[start] || words[i].at - words[i-1].end >= 0.8 {
                    var row = line.slice(Array(words[start..<i]), keepingID: start == 0)
                    if overlaps[start..<i].contains(true) { row.mixedVoices = true }
                    append(row, ids[start])
                    start = i
                }
            }
        }
        result.sort { $0.at < $1.at }
        var labels = [UUID: Int]()
        for row in result where row.side == .system { labels[row.id] = row.voice }
        return (result, labels, numbers)
    }
}
#endif
