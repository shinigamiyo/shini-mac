import Foundation

/// Deliberately separate from Meeting and Preferences. Never part of exports.
package struct VoiceProfile: Codable, Identifiable {
    private static let account = "voice-library.speakerkit-v1"
    package let id: UUID
    package let name: String
    // Keep the first, legacy vector readable, even when upgrading in place.
    let vector: [Float]
    private let source: VoiceEngine?
    private struct Example: Codable {
        let engine: VoiceEngine
        let vector: [Float]
    }
    private var additional: [Example]?
    private var examples: [Example] {
        [Example(engine: source ?? .speakerKit, vector: vector)] + (additional ?? [])
    }

    package func count(_ engine: VoiceEngine) -> Int {
        examples.filter { $0.engine == engine }.count
    }

    package mutating func add(_ sample: [Float], engine: VoiceEngine) throws {
        let prior = examples.filter { $0.engine == engine }
        guard Self.similarity(sample, sample) != nil,
              prior.allSatisfy({ $0.vector.count == sample.count }) else {
            throw Problem("Не удалось проверить образец. Попробуйте другую запись.")
        }
        guard !prior.contains(where: { (Self.similarity(sample, $0.vector) ?? 0) > 0.9999 }) else {
            throw Problem("Такой образец уже есть. Снимите флажок запоминания, чтобы сохранить правку.")
        }
        guard prior.count < 3 else {
            throw Problem("Для этой модели уже есть три образца. Снимите флажок запоминания.")
        }
        additional = (additional ?? []) + [Example(engine: engine, vector: sample)]
    }

    package init(name: String, vector: [Float], engine: VoiceEngine = .speakerKit) {
        self.id = UUID()
        self.name = name.clean
        self.source = engine
        self.vector = vector
    }

    package static func all() throws -> [VoiceProfile] {
        guard let value = try Keychain.get(account) else { return [] }
        guard let bytes = Data(base64Encoded: value) else { throw Problem("Профили голосов недоступны.") }
        return try JSONDecoder().decode([VoiceProfile].self, from: bytes)
    }

    package static func store(_ profiles: [VoiceProfile]) throws {
        let data = try JSONEncoder().encode(profiles)
        try Keychain.put(profiles.isEmpty ? "" : data.base64EncodedString(), for: account)
    }

    static func similarity(_ lhs: [Float], _ rhs: [Float]) -> Float? {
        guard !lhs.isEmpty, lhs.count == rhs.count else { return nil }
        var dot: Float = 0, x: Float = 0, y: Float = 0
        for (a, b) in zip(lhs, rhs) {
            dot += a * b
            x += a * a
            y += b * b
        }
        guard x > 0, y > 0, x.isFinite, y.isFinite else { return nil }
        let score = dot / (x.squareRoot() * y.squareRoot())
        return score.isFinite ? score : nil
    }

    /// Compete across people, not across examples of the same person.
    /// These conservative thresholds are for suggestions, not identification.
    package static func suggestion(for sample: [Float], from profiles: [VoiceProfile],
                                   engine: VoiceEngine = .speakerKit) -> String? {
        let scores = profiles.compactMap { profile -> (name: String, score: Float)? in
            let matches = profile.examples.filter { $0.engine == engine }
                .compactMap { similarity(sample, $0.vector) }
            guard let score = matches.max() else { return nil }
            return (profile.name, score)
        }.sorted { $0.score > $1.score }
        guard let top = scores.first, top.score >= 0.8,
              scores.count == 1 || top.score - scores[1].score >= 0.12 else { return nil }
        return top.name
    }

    package static func suggestions(for samples: [Int: [Float]], from profiles: [VoiceProfile],
                                    engine: VoiceEngine) -> [Int: String] {
        let hints = samples.compactMapValues { suggestion(for: $0, from: profiles, engine: engine) }
        let counts = Dictionary(grouping: hints.values, by: { $0.key })
        return hints.filter { counts[$0.value.key]?.count == 1 }
    }
}
