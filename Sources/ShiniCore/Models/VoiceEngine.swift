import Foundation

/// Names are stable vector-space identifiers. A different encoder must use a
/// different identifier even if it happens to produce the same vector length.
package enum VoiceEngine: String, Codable {
    case speakerKit, fluid

    package static var supported: [Self] {
        #if SHINI_FLUID
        return [.speakerKit, .fluid]
        #else
        return [.speakerKit]
        #endif
    }

    package var title: String { self == .speakerKit ? "SpeakerKit" : "FluidAudio" }
    private var storage: PackStorage {
        switch self {
        case .speakerKit: return PackStorage(rawValue: "voices", sources: [.speakers])
        case .fluid: return PackStorage(rawValue: "fluid", sources: [.fluid])
        }
    }

    package var bytes: Int64 { storage.bytes }
    package var exists: Bool { storage.exists }
    package var available: Bool { Self.supported.contains(self) && storage.available }
    package func trash() throws { try storage.trash() }
    package func install(progress: @escaping (Int64, String) async -> Void) async throws {
        guard Self.supported.contains(self) else { throw Problem("Эта сборка не поддерживает \(title).") }
        try await storage.install(progress: progress)
    }

    func ready() throws -> URL {
        guard available else { throw Problem("Установите \(title) в разделе «Голоса».") }
        return storage.folder
    }
}
