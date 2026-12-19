import Foundation
import Darwin

package enum TextModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case balanced = "qwen35-4b"
    case small = "qwen35-2b"

    package var id: String { rawValue }
    package var title: String { self == .balanced ? "Qwen3.5 4B" : "Qwen3.5 2B" }
    package var detail: String {
        self == .balanced ? "Подробные итоги и вопросы по проекту" : "Короткие вопросы и простые задачи"
    }
    package static var recommended: Self {
        ProcessInfo.processInfo.physicalMemory >= 12 * 1024 * 1024 * 1024 ? .balanced : .small
    }

    var source: ModelSource {
        let large = self == .balanced
        let name = "Qwen3.5-" + (large ? "4B" : "2B")
        return ModelSource(repository: "unsloth/\(name)-GGUF",
            revision: large ? "e87f176479d0855a907a41277aca2f8ee7a09523" : "f6d5376be1edb4d416d56da11e5397a961aca8ae",
            prefix: "", destination: id, files: [
                Asset(name + "-Q4_K_M.gguf", large ? 2740937888 : 1280835840,
                      large ? "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4"
                            : "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223")
            ])
    }

    private var storage: PackStorage { PackStorage(rawValue: id, sources: [source]) }
    package var bytes: Int64 { storage.bytes }
    package var exists: Bool { storage.exists }
    package var ready: Bool { storage.available && Self.supported }
    static let executable = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/ShiniText")
    package static var supported: Bool { FileManager.default.isExecutableFile(atPath: executable.path) }
    package func trash() throws { try storage.trash() }
    package func install(progress: @escaping (Int64, String) async -> Void) async throws {
        guard Self.supported else { throw Problem("В этой сборке нет движка локального чата.") }
        try await storage.install(progress: progress)
    }

    package func check() async throws {
        let path = try verifiedFile()
        _ = try await DeviceSummary.run(file: path, input: "Shini", minutes: false, check: true)
    }

    func verifiedFile() throws -> URL {
        let asset = source.files[0]
        let url = storage.folder.appendingPathComponent(asset.path)
        guard ready, try asset.matches(url) else {
            throw Problem("Файл \(title) отсутствует или повреждён. Установите модель заново.")
        }
        return url
    }
}

package extension Engine {
    mutating func selectText(_ choice: TextModel) {
        route = .device
        textModel = choice
        offline = nil
    }
    var textAvailable: Bool {
        guard route == .device else { return !model.isEmpty }
        if let textModel { return textModel.ready }
        #if SHINI_LITE
        return false
        #else
        return ModelPack.summary.available
        #endif
    }
}

actor DeviceSummary {
    private var verified: (TextModel, URL)?
    #if !SHINI_LITE
    private let legacy = MLXSummary()
    #endif

    static func input(prompt: String, source: String) -> String {
        // Only the template supplies ChatML delimiters. Use Qwen3.5 non-thinking mode.
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "<|", with: "< |") }
        return "<|im_start|>system\n\(plain(prompt))<|im_end|>\n<|im_start|>user\n\(plain(source))<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
    }

    func respond(prompt: String, source: String, using engine: Engine, minutes: Bool = false, preview: ChatPreview? = nil) async throws -> String {
        guard let choice = engine.textModel else {
            #if SHINI_LITE
            throw Problem("Выберите локальную модель в настройках Shini.")
            #else
            return try await legacy.respond(prompt: prompt, source: source)
            #endif
        }
        if verified?.0 != choice { verified = (choice, try choice.verifiedFile()) }
        guard let file = verified?.1, choice.ready else { throw Problem("Локальная модель недоступна.") }
        return try await Self.run(file: file, input: Self.input(prompt: prompt, source: source), minutes: minutes, preview: preview)
    }

    static func run(file: URL, input: String, minutes: Bool, check: Bool = false, preview: ChatPreview? = nil) async throws -> String {
        try Task.checkCancellation()
        let child = Process()
        child.executableURL = TextModel.executable
        child.environment = [:]
        child.arguments = [file.path, check ? "check" : minutes ? "minutes" : "chat"]
        let stdin = Pipe(), stdout = Pipe()
        child.standardInput = stdin
        child.standardOutput = stdout
        child.standardError = FileHandle.nullDevice
        let writer = stdin.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        try child.run()
        return try await withTaskCancellationHandler {
            defer {
                try? writer.close()
                if child.isRunning { child.terminate() }
            }
            do {
                try writer.write(contentsOf: Data(input.utf8))
                try writer.close()
            } catch {
                try Task.checkCancellation()
                throw Problem("Не удалось передать запрос локальной модели.")
            }
            var bytes = Data()
            var buffer = ChatBuffer(preview)
            if preview != nil && !minutes && !check {
                // Token pieces may split a UTF-8 scalar, including Cyrillic.
                var pending = Data()
                while true {
                    let chunk = stdout.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    bytes.append(chunk)
                    pending.append(chunk)
                    if let piece = String(data: pending, encoding: .utf8) {
                        try await buffer.append(piece)
                        pending.removeAll(keepingCapacity: true)
                    }
                }
            } else {
                bytes = try stdout.fileHandleForReading.readToEnd() ?? Data()
            }
            child.waitUntilExit()
            try Task.checkCancellation()
            switch child.terminationStatus {
            case 0:
                if check { return "" }
                guard let answer = String(data: bytes, encoding: .utf8)?.clean, !answer.isEmpty else {
                    throw Problem("Модель вернула пустой ответ.")
                }
                return answer
            case 4: throw Problem("Слишком много текста для локальной модели. Попробуйте сократить запрос.")
            case 5: throw Problem("Не удалось выделить ресурсы для обработки. Закройте тяжёлые приложения и повторите.")
            case 7: throw Problem("Ответ превысил лимит длины. Уточните вопрос или сократите задание.")
            default: throw Problem("Не удалось получить ответ локальной модели. Проверьте её в настройках Shini.")
            }
        } onCancel: {
            if child.isRunning { child.terminate() }
        }
    }
}
