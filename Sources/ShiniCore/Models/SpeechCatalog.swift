import Foundation

/// Each repository is pinned. Alternate exports installed by OpenBot have their
/// own manifests and are never treated as files that Shini owns.
package enum SpeechModel: String, CaseIterable, Codable, Identifiable {
    case parakeet, turbo, small, base, tiny
    package var id: String { rawValue }
    package var title: String {
        switch self {
        case .parakeet: return "Parakeet TDT 0.6B v3"
        case .turbo: return "Whisper Large v3 Turbo"
        case .small: return "Whisper Small"
        case .base: return "Whisper Base"
        case .tiny: return "Whisper Tiny"
        }
    }

    private var source: ModelSource {
        let path = "asr-" + rawValue
        if self == .parakeet {
            return ModelSource(repository: "csukuangfj/sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8",
                revision: "ed5d745623472f97cfc2e6c2916ee248798fc5a8", prefix: "", destination: path, files: [
                    Asset("encoder.int8.onnx", 652282294, "1afbe69c1ffdabee94755f42e4daf1d93549131a3da11356bda84fcef0f2c479"),
                    Asset("decoder.int8.onnx", 11845274, "0222a86147299d4dee90edf95b6d13827edb42ad8b7c9cf0b2582f030937c0b5"),
                    Asset("joiner.int8.onnx", 6355277, "cbd02f3696e9944970111fb439d9c3fd365a80374565f13f2b9c7007d253fc98"),
                    Asset("tokens.txt", 93939, "d58544679ea4bc6ac563d1f545eb7d474bd6cfa467f0a6e2c1dc1c7d37e3c35d")
                ])
        }
        let revision: String
        let encoder: Asset
        let decoder: Asset
        switch self {
        case .turbo:
            revision = "2ca6ff69fc878651b770880507669577ac41c2ff"
            encoder = Asset("turbo-encoder.int8.onnx", 674716297, "b02dcdf54f348741e93fe732b67d933c8dcb6735655f710640143081db38878b")
            decoder = Asset("turbo-decoder.onnx", 636209532, "b24db5d90fa230c5eaa6b823d74862ced9e0d1dc3e01ec46601968e8db0e09ec")
        case .small:
            revision = "8f3c18b358db4d1f2fc1eae49d75cd20989e4309"
            encoder = Asset("small-encoder.int8.onnx", 112442483, "4cbe7b22fa9026b843b60a68640c747de05bafb1a11b57edc0e66c232d9f33a9")
            decoder = Asset("small-decoder.int8.onnx", 262226114, "acad50b5c782696e91b55914cc5ab4f756f1532f76e22aa6fc615f39fb69a8ee")
        case .base:
            revision = "bb53ee204431c90d314c1cc08d28d23e5b7927cc"
            encoder = Asset("base-encoder.int8.onnx", 29120534, "0b8fb1304b6109976038efff5ace81720e00386f3ff6b54ee8c75291ca0a1e11")
            decoder = Asset("base-decoder.int8.onnx", 130672026, "9759d217388a01b3a4c7c15533201067b48ae819c4daafc8624e64b9409dc02d")
        case .tiny:
            revision = "65176e2deb88badc814a94058666cadccc29b61c"
            encoder = Asset("tiny-encoder.int8.onnx", 12937772, "d24fb083ae3b1041fc24e97971d60e280c9342201fbb67b0ab428a8b4a51a434")
            decoder = Asset("tiny-decoder.int8.onnx", 89855401, "d2fece8dd42771f1df975c6c0445770d0c292bf7547c2cae04a6c0cc57540925")
        case .parakeet: preconditionFailure()
        }
        return ModelSource(repository: "csukuangfj/sherpa-onnx-whisper-" + rawValue,
            revision: revision, prefix: "", destination: path, files: [encoder, decoder,
                Asset(rawValue + "-tokens.txt", 816730, "b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126")])
    }

    private var external: (URL, [Asset])? {
        let root = URL.applicationSupportDirectory.appendingPathComponent("OpenBot/runtimes")
        switch self {
        case .parakeet:
            return (root.appendingPathComponent("parakeet-tdt-0.6b-v3-int8"), [
                Asset("encoder.int8.onnx", 652184281, "acfc2b4456377e15d04f0243af540b7fe7c992f8d898d751cf134c3a55fd2247"),
                Asset("decoder.int8.onnx", 11845275, "179e50c43d1a9de79c8a24149a2f9bac6eb5981823f2a2ed88d655b24248db4e"),
                Asset("joiner.int8.onnx", 6355277, "3164c13fc2821009440d20fcb5fdc78bff28b4db2f8d0f0b329101719c0948b3"),
                source.files[3]
            ])
        case .turbo: return (root.appendingPathComponent("whisper-turbo-int8"), source.files)
        default: return nil
        }
    }

    private var store: PackStorage { PackStorage(rawValue: source.destination, sources: [source]) }
    package var bytes: Int64 { store.bytes }
    package var owned: Bool { store.exists }
    package var installed: Bool { store.available }
    package var shared: Bool {
        guard let (folder, assets) = external else { return false }
        return assets.allSatisfy {
            let attrs = try? folder.appendingPathComponent($0.path).resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            return attrs?.isRegularFile == true && attrs?.fileSize == Int($0.size)
        }
    }
    package var ready: Bool { installed || shared }
    package func trash() throws { try store.trash() }
    package func install(progress: @escaping (Int64, String) async -> Void) async throws {
        try await store.install(progress: progress)
    }

    func verifiedFiles() throws -> [String] {
        let bundle: (URL, [Asset])
        if installed { bundle = (store.folder, source.files) }
        else if shared, let external { bundle = external }
        else { throw Problem("Нет файлов модели. Откройте «Модели и ключи».") }
        return try bundle.1.map { asset in
            let url = bundle.0.appendingPathComponent(asset.path)
            guard try asset.matches(url) else {
                throw Problem("Файлы модели изменились. Установите копию в Shini.")
            }
            return url.path
        }
    }
}
