// Developer-only, generated speech. Never export features from a real meeting.
import Foundation
import SpeakerKit
import FluidAudio

@main struct Compare {
    static func main() async throws {
        let base = URL(fileURLWithPath: "out/voicelab/fixture")
        let data = try Data(contentsOf: base.appendingPathComponent("audio.f32"))
        var audio = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.size)
        _ = audio.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let engine = try FluidVoices.manager(at: root, count: nil)
        let prepared = try await engine.prepare(audio: audio)
        let encoder = JSONEncoder()
        try encoder.encode(prepared.features).write(to: base.appendingPathComponent("features.json"))
        let fluid = try engine.cluster(prepared)
        func save(_ turns: [[Double]], _ label: String) throws {
            try encoder.encode(turns).write(to: base.appendingPathComponent(label + ".json"))
        }
        let names = Array(Set(fluid.segments.map(\.speakerId))).sorted()
        try save(fluid.segments.map {
            [Double($0.startTimeSeconds), Double($0.endTimeSeconds), Double(names.firstIndex(of: $0.speakerId)!)]
        }, "fluid")
        let kit = try await SpeakerKit(PyannoteConfig(modelFolder: ModelPack.voices.ready().path,
                                                      download: false, load: true, verbose: false))
        for exclusive in [true, false] {
            let options = PyannoteDiarizationOptions(useExclusiveReconciliation: exclusive)
            let result = try await kit.diarize(audioArray: audio, options: options)
            try save(result.segments.compactMap {
                guard let id = $0.speaker.speakerId else { return nil }
                return [Double($0.startTime), Double($0.endTime), Double(id)]
            }, exclusive ? "legacy" : "speakerkit")
        }
        try await checkProfiles(audio, kit: kit, fluidRoot: root, base: base)
    }
}

// Enrol the two synthetic speakers in memory on the first half, test other
// sentences from the second half, and check a known single-speaker recording.
extension Compare {
    struct Utterance: Decodable {
        let start: Double
        let end: Double
        let speaker: String
        init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            start = try c.decode(Double.self)
            end = try c.decode(Double.self)
            speaker = try c.decode(String.self)
        }
    }

    static func checkProfiles(_ audio: [Float], kit: SpeakerKit, fluidRoot: URL, base: URL) async throws {
        let mid = 6
        let truth = try JSONDecoder().decode([Utterance].self, from: Data(contentsOf: base.appendingPathComponent("truth.json")))
        precondition(truth.count == 2 * mid && truth[mid-1].end < truth[mid].start)
        let split = (truth[mid-1].end + truth[mid].start) / 2
        for engine in VoiceEngine.supported {
            func analyze(_ chunk: [Float], count: Int) async throws -> ([SpeechTurn], [Int: [Float]]) {
                if engine == .fluid {
                    return try await FluidVoices.analyze(chunk, at: fluidRoot, count: count, compare: true)
                }
                let options = PyannoteDiarizationOptions(numberOfSpeakers: count, useExclusiveReconciliation: false)
                let result = try await kit.diarize(audioArray: chunk, options: options)
                return (result.segments.map {
                    SpeechTurn(start: Double($0.startTime), end: Double($0.endTime), voice: $0.speaker.speakerId)
                }, result.speakerCentroidEmbeddings)
            }
            var profiles = [VoiceProfile]()
            for i in [0, 1] {
                let start = i == 0 ? 0 : split
                let samples = i == 0 ? Array(audio.prefix(Int(split * 16000))) : Array(audio.dropFirst(Int(split * 16000)))
                let (turns, vectors) = try await analyze(samples, count: 2)
                let solo = VoiceLabels.isolatedSeconds(turns)
                var known = [Int: String]()
                for row in truth[(mid * i)..<(mid * (i+1))] {
                    let t = (row.start + row.end)/2 - start
                    let ids = Set(turns.filter { $0.start <= t && $0.end >= t }.compactMap(\.voice))
                    guard ids.count == 1, let id = ids.first,
                          known[id] == nil || known[id] == row.speaker else {
                        throw Problem("Unexpected assignment at the middle of a synthetic phrase")
                    }
                    known[id] = row.speaker
                }
                guard known.count == 2, Set(known.values).count == 2,
                      known.keys.allSatisfy({ (solo[$0] ?? 0) >= 3 && vectors[$0] != nil }) else {
                    throw Problem("Missing clean samples")
                }
                if i == 0 {
                    profiles = known.map { VoiceProfile(name: $0.value, vector: vectors[$0.key]!, engine: engine) }
                } else {
                    let names = VoiceProfile.suggestions(for: vectors, from: profiles, engine: engine)
                    guard names == known else { throw Problem("Synthetic voices did not match across recordings") }
                }
            }
            let single = [0,6,10].flatMap { i in Array(audio[Int(truth[i].start*16000)..<Int(truth[i].end*16000)]) }
            let (one, _) = try await analyze(single, count: 1)
            precondition(Set(one.compactMap(\.voice)).count == 1)
            print("PASS", engine.title, "two synthetic identities on unseen sentences and one-speaker override")
        }
    }
}
