import Foundation
import AVFoundation

package extension Library {
    /// Stage only newly encoded audio. An interrupted import is not a library page.
    func importMedia(_ url: URL, title: String, project: String, date: Date,
                     progress: @escaping (Int, Int) async -> Void) async throws -> Meeting {
        guard url.isFileURL else { throw Problem("Выберите локальный файл.") }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard duration.isFinite, duration > 0, duration <= 86_400,
              !tracks.isEmpty else {
            throw Problem("Нужна запись со звуком длительностью до суток.")
        }
        try checkSpace()
        var page = Meeting(title: title, project: project, source: "Импорт", date: date)
        let fm = FileManager.default
        let staging = base.appendingPathComponent(".import-" + page.id.uuidString)
        let folder = staging.appendingPathComponent("Audio")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }
        let count = Int(ceil(duration / 120))
        for index in 0..<count {
            try Task.checkCancellation()
            try checkSpace()
            await progress(index + 1, count)
            guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                throw Problem("macOS не может извлечь звук из этого файла.")
            }
            let start = Double(index) * 120
            let length = min(120, duration - start)
            let clip = Clip(side: .system, start: start, seconds: length)
            exporter.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 48_000),
                                             duration: CMTime(seconds: length, preferredTimescale: 48_000))
            let output = folder.appendingPathComponent(clip.file)
            try await exporter.export(to: output, as: .m4a)
            guard try AVAudioFile(forReading: output).length > 0 else { throw Problem("Пустой звуковой фрагмент.") }
            page.add(clip)
        }
        try Task.checkCancellation()
        page.phase = .saved
        try JSONEncoder().encode(page).write(to: staging.appendingPathComponent("meeting.json"), options: .atomic)
        try fm.moveItem(at: staging, to: home(page.id))
        return page
    }
}
