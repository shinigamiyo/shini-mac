import Foundation

private struct Recognition: Decodable {
    struct Segment: Decodable {
        let start: Double
        let end: Double?
        let text: String
        let no_speech_prob: Double?
    }
    let text: String
    let segments: [Segment]?
}

package enum Transcriber {
    static func languageField(_ engine: Engine) -> String {
        engine.route == .openAI && engine.model.hasPrefix("gpt-transcribe") ? "languages[]" : "language"
    }

    package static func estimate(_ clips: [Clip], engine: Engine) -> String? {
        guard engine.route == .openAI, engine.model == "gpt-transcribe" else { return nil }
        let minutes = clips.filter { $0.engine == nil }.reduce(0.0) { $0 + $1.seconds } / 60
        return String(format: "Осталось %.1f мин аудио по всем дорожкам. Ориентир $%.3f при $0.0045/мин. Итог зависит от тарифа OpenAI.", minutes, minutes * 0.0045)
    }

    /// One part per request. Never send a whole meeting as one large buffer.
    package static func run(_ clip: Clip, at url: URL, using prefs: Preferences) async throws -> [Line] {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size > 0, size < 24_000_000 else { throw Problem("Фрагмент пуст или слишком большой.") }
        let engine = prefs.speech
        let detailed = engine.route == .openAI ? engine.model == "whisper-1" : prefs.localSegments
        let boundary = "Shini-" + UUID().uuidString
        var body = Data()
        func field(_ name: String, _ value: String) {
            let header = "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n"
            body.append(contentsOf: (header + value + "\r\n").utf8)
        }
        field("model", engine.model)
        field("response_format", detailed ? "verbose_json" : "json")
        if detailed && engine.route == .openAI { field("timestamp_granularities[]", "segment") }
        if !prefs.language.clean.isEmpty {
            field(languageField(engine), prefs.language.clean)
        }
        body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"part.m4a\"\r\nContent-Type: audio/mp4\r\n\r\n".utf8)
        body.append(try Data(contentsOf: url))
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        let answer = try await engine.request("audio/transcriptions", data: body,
                                              type: "multipart/form-data; boundary=\(boundary)")
        guard let response = try? JSONDecoder().decode(Recognition.self, from: answer) else {
            throw Problem("Ожидался JSON с полем text. Проверьте формат сервера распознавания.")
        }
        if let parts = response.segments, !parts.isEmpty {
            return parts.compactMap { part in
                guard !part.text.clean.isEmpty, (part.no_speech_prob ?? 0) < 0.9,
                      part.start.isFinite, part.start >= 0, part.start < clip.seconds + 0.5 else { return nil }
                let end = part.end.flatMap { value -> Double? in
                    guard value.isFinite, value > part.start else { return nil }
                    return clip.start + min(value, clip.seconds)
                }
                return Line(clip: clip.id, side: clip.side, at: clip.start + part.start, text: part.text.clean, end: end)
            }
        }
        if response.text.clean.isEmpty { return [] }
        return [Line(clip: clip.id, side: clip.side, at: clip.start, text: response.text.clean)]
    }
}
