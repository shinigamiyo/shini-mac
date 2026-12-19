#if !SHINI_LITE
import Foundation
import MLXLLM
import MLXLMCommon
import MLXHuggingFace
import Tokenizers

/// Keep weights warm for one meeting. A new chat for each batch prevents a
/// previous group's numbering or instructions from leaking into the next.
actor MLXSummary {
    private var container: ModelContainer?

    func respond(prompt: String, source: String) async throws -> String {
        if container == nil {
            let directory = try ModelPack.summary.ready()
            container = try await LLMModelFactory.shared.loadContainer(
                from: directory, using: #huggingFaceTokenizerLoader())
        }
        try Task.checkCancellation()
        guard let container else { throw Problem("Не удалось открыть Qwen.") }
        var parameters = GenerateParameters()
        parameters.maxTokens = 2048
        parameters.temperature = 0
        let session = ChatSession(container, instructions: prompt, generateParameters: parameters)
        return try await session.respond(to: source)
    }
}
#endif
