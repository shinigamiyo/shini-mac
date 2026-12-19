import Foundation

package typealias ChatPreview = @MainActor @Sendable (String) -> Void

/// Send snapshots in order. Don't redraw a long answer for every token.
struct ChatBuffer {
    let preview: ChatPreview?
    private(set) var text = ""
    private var last: ContinuousClock.Instant?

    init(_ preview: ChatPreview?) { self.preview = preview }

    mutating func append(_ piece: String) async throws {
        try Task.checkCancellation()
        guard !piece.isEmpty else { return }
        text += piece
        let now = ContinuousClock.now
        if let last, now - last < .milliseconds(65) { return }
        last = now
        await preview?(text)
    }
}

struct ChatStream {
    private struct Event: Decodable {
        struct Choice: Decodable {
            let index: Int?
            let delta: Completion.Choice.Message?
            let message: Completion.Choice.Message?
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    private var buffer: ChatBuffer
    private var stopped = false
    private(set) var usage: Data?
    init(_ preview: ChatPreview?) { buffer = ChatBuffer(preview) }

    mutating func consume(_ data: Data, standalone: Bool = false) async throws {
        guard let event = try? JSONDecoder().decode(Event.self, from: data) else {
            throw Problem("Не удалось прочитать ответ модели.")
        }
        if let json = try JSONSerialization.jsonObject(with: data) as? [String:Any],
           json["usage"] is [String:Any] { usage = data }
        guard let choice = event.choices.first(where: { ($0.index ?? 0) == 0 }) else { return }
        let part = standalone ? choice.message : choice.delta
        guard !stopped, part?.refusal == nil else { throw Problem("Модель не вернула ответ.") }
        switch choice.finish_reason {
        case "stop": stopped = true
        case nil: stopped = standalone
        case "length": throw Problem("Ответ не поместился. Сузьте вопрос или выберите другую модель.")
        default: throw Problem("Модель прервала ответ.")
        }
        try await buffer.append(part?.content ?? "")
    }

    func finish() throws -> String {
        try Task.checkCancellation()
        guard stopped, !buffer.text.clean.isEmpty else {
            throw Problem("Ответ не завершён. Попробуйте ещё раз.")
        }
        return buffer.text
    }
}

extension Engine {
    func streamChat(prompt: String, source: String, preview: ChatPreview?) async throws -> String {
        let (url, token) = try destination("chat/completions")
        let body = try analysisRequest(prompt: prompt, source: source, json: false, stream: true)
        let request = Transport.postRequest(url, body: body, type: "application/json", token: token, key: nil)
        let session = Transport.session(for: request)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        try Transport.validate(response)
        var stream = ChatStream(preview)
        do {
            if response.mimeType == "application/json" {
                var data = Data()
                for try await byte in bytes { data.append(byte) }
                try await stream.consume(data, standalone: true)
            } else {
                // Chat Completions sends one JSON object per data line.
                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    guard line.hasPrefix("data:") else { continue }
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if payload == "[DONE]" { break }
                    if !payload.isEmpty { try await stream.consume(Data(payload.utf8)) }
                }
            }
        } catch {
            if route == .openAI { await UsageHistory.shared.record(model, response: stream.usage ?? Data()) }
            throw error
        }
        if route == .openAI { await UsageHistory.shared.record(model, response: stream.usage ?? Data()) }
        return try stream.finish()
    }
}
