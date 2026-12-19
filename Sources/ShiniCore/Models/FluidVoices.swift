#if SHINI_FLUID
import CoreML
import FluidAudio
import Foundation

enum FluidVoices {
    /// Build from verified, precompiled local assets. The convenience loader
    /// in FluidAudio can download models, even on a retry after a load error.
    static func manager(at folder: URL, count: Int?) throws -> OfflineDiarizerManager {
        for asset in ModelSource.fluid.files {
            guard try asset.matches(folder.appendingPathComponent(asset.path)) else {
                throw Problem("Повреждён комплект FluidAudio. Установите его заново в разделе «Голоса».")
            }
        }
        func model(_ name: String, _ units: MLComputeUnits = .all) throws -> MLModel {
            let config = MLModelConfiguration()
            config.computeUnits = units
            return try MLModel(contentsOf: folder.appendingPathComponent(name + ".mlmodelc"), configuration: config)
        }
        let data = try Data(contentsOf: folder.appendingPathComponent("plda-parameters.json"))
        struct Parameters: Decodable {
            struct Tensor: Decodable { let data_base64: Data }
            let tensors: [String: Tensor]
        }
        guard let bytes = try JSONDecoder().decode(Parameters.self, from: data).tensors["psi"]?.data_base64,
              bytes.count == 128 * MemoryLayout<Float>.size else { throw Problem("Неверные параметры FluidAudio.") }
        var values = [Float](repeating: 0, count: 128)
        _ = values.withUnsafeMutableBytes { bytes.copyBytes(to: $0) }
        let models = OfflineDiarizerModels(
            segmentationModel: try model("Segmentation"), fbankModel: try model("FBank", .cpuOnly),
            embeddingModel: try model("Embedding"), pldaRhoModel: try model("PldaRho"),
            pldaPsi: values.map(Double.init), compilationDuration: 0)
        var config = OfflineDiarizerConfig.default
        config.exclusiveSegments = false
        config.segmentationStepRatio = 0.1
        config.segmentation.batchSize = 8
        config.embeddingExcludeOverlap = true
        if let count { config = config.withSpeakers(exactly: count) }
        let manager = OfflineDiarizerManager(config: config)
        manager.initialize(models: models)
        return manager
    }

    static func analyze(_ audio: [Float], at folder: URL, count: Int?, compare: Bool) async throws
        -> (turns: [SpeechTurn], vectors: [Int: [Float]]) {
        let engine = try manager(at: folder, count: count)
        try Task.checkCancellation()
        let result = try await engine.process(audio: audio)
        try Task.checkCancellation()
        var ids = [String: Int]()
        let turns = result.segments.compactMap { segment -> SpeechTurn? in
            let start = max(0, Double(segment.startTimeSeconds))
            let end = min(Double(audio.count) / 16000, Double(segment.endTimeSeconds))
            guard start < end else { return nil }
            if ids[segment.speakerId] == nil { ids[segment.speakerId] = ids.count }
            return SpeechTurn(start: start, end: end, voice: ids[segment.speakerId])
        }
        var vectors = [Int: [Float]]()
        if compare {
            for (key, id) in ids { vectors[id] = result.speakerDatabase?[key] }
        }
        return (turns, vectors)
    }
}
#endif
