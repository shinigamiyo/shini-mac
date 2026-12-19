#if !SHINI_LITE
import Foundation
import WhisperKit

/// Lifetime is a speech job. Reuse the encoder across fragments, never across jobs.
package final class DeviceSpeech {
    private let runtime: WhisperKit

    package init() async throws {
        let root = try ModelPack.speech.ready()
        let tokens = root.appendingPathComponent("tokenizer")
        // Reject unreadable tokenizer data before entering the SDK's fallback loader.
        _ = try await AutoTokenizerWrapper.from(modelFolder: tokens)
        let config = WhisperKitConfig(modelFolder: root.appendingPathComponent("whisper").path,
                                      tokenizerFolder: tokens, verbose: false, load: true, download: false)
        runtime = try await WhisperKit(config)
    }

    package func transcribe(_ clip: Clip, at url: URL, language: String) async throws -> [Line] {
        let options = DecodingOptions(language: language.isEmpty ? nil : language,
                                      detectLanguage: language.isEmpty, skipSpecialTokens: true)
        let output = try await runtime.transcribe(audioPath: url.path, decodeOptions: options)
        return output.flatMap(\.segments).compactMap { part in
            let start = Double(part.start)
            let end = min(clip.seconds, Double(part.end))
            guard part.noSpeechProb < 0.9, !part.text.clean.isEmpty, start >= 0, end > start else { return nil }
            return Line(clip: clip.id, side: clip.side, at: clip.start + start, text: part.text.clean,
                        end: clip.start + end)
        }
    }
}
#endif
