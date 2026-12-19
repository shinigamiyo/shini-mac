import Foundation

@MainActor final class Samples {
    var values = [String]()
}

@main struct ChatStreamCheck {
    @MainActor static func main() async throws {
        let cloud = Engine(route: .openAI, port: 0, localModel: "", cloudModel: SummaryModels.standard)
        for live in [false, true] {
            let body = try cloud.analysisRequest(prompt: "test", source: "fixture", json: !live, stream: live)
            let json = try JSONSerialization.jsonObject(with: body) as! [String:Any]
            precondition(json["stream"] as? Bool == live)
            precondition((json["stream_options"] != nil) == live)
            precondition(json["store"] as? Bool == false)
        }
        let port = Int(CommandLine.arguments[1])!
        var page = Meeting(title: "Демо", project: "Тест", source: "Fixture")
        page.lines = [Line(clip: UUID(), side: .system, at: 1, text: "Обсудили макет встречи.")]
        for mode in ["live", "json", "cut", "length", "refusal", "cancel", "broken"] {
            let engine = Engine(route: .local, port: port, localModel: mode, cloudModel: "")
            let chat = try Conversation("Что обсудили?", meeting: page, projectMode: mode == "live",
                                        archive: [page], history: [], local: true)
            let samples = Samples()
            let task = Task {
                try await chat.answer(using: engine) { text in samples.values.append(text) }
            }
            if mode == "cancel" {
                for _ in 0..<100 where samples.values.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
                precondition(samples.values == ["Макет"])
                task.cancel()
            }
            do {
                let item = try await task.value
                precondition(["live", "json"].contains(mode))
                precondition(item.answer == "Макет [1]" && item.links.count == 1)
                if mode == "live" { precondition(samples.values == ["Макет", "Макет [1]"]) }
            } catch {
                precondition(!["live", "json"].contains(mode), error.localizedDescription)
            }
            print("PASS", mode)
        }
    }
}
