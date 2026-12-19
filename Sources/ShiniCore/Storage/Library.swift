import Foundation
import AVFoundation

/// Single writer: application state serializes edits on the main actor.
/// One atomic metadata file per meeting, independent of the audio files.
package struct Library: Sendable {
    private var fm: FileManager { .default }
    package let base: URL

    package init() {
        base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shini/Meetings", isDirectory: true)
    }

    package func home(_ id: UUID) -> URL {
        base.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    package func audio(_ id: UUID) -> URL {
        home(id).appendingPathComponent("Audio", isDirectory: true)
    }

    package func file(_ id: UUID, _ clip: Clip) -> URL {
        audio(id).appendingPathComponent(clip.file)
    }

    package func prepare(_ id: UUID) throws {
        try fm.createDirectory(at: audio(id), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
    }

    package func save(_ meeting: Meeting) throws {
        let data = try JSONEncoder().encode(meeting)
        try data.write(to: home(meeting.id).appendingPathComponent("meeting.json"), options: .atomic)
    }

    package func load() throws -> (meetings: [Meeting], skipped: Int) {
        try fm.createDirectory(at: base, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        var meetings = [Meeting]()
        var skipped = 0
        for folder in try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
            guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
            do {
                let data = try Data(contentsOf: folder.appendingPathComponent("meeting.json"))
                var meeting = try JSONDecoder().decode(Meeting.self, from: data)
                guard meeting.id == id else { throw Problem("Неверный каталог встречи.") }
                if meeting.phase == .writing {
                    recover(&meeting)
                    try save(meeting)
                }
                if meeting.phase != .textOnly && !fm.fileExists(atPath: audio(id).path) {
                    meeting.phase = .textOnly
                }
                meetings.append(meeting)
            } catch {
                skipped += 1 // Keep unreadable originals untouched.
            }
        }
        return (meetings.sorted { $0.date > $1.date }, skipped)
    }

    private func recover(_ meeting: inout Meeting) {
        meeting.phase = .interrupted
        meeting.warnings.append("Приложение было закрыто. Последняя часть могла не сохраниться.")
        let files = (try? fm.contentsOfDirectory(at: audio(meeting.id), includingPropertiesForKeys: nil)) ?? []
        for url in files where url.pathExtension == "m4a" {
            let parts = url.deletingPathExtension().lastPathComponent.components(separatedBy: "_")
            guard parts.count == 3, let side = Side.allCases.first(where: { $0.prefix == parts[0] }),
                  let ms = Int(parts[1]), ms >= 0, let id = UUID(uuidString: parts[2]),
                  !meeting.clips.contains(where: { $0.id == id }),
                  let file = try? AVAudioFile(forReading: url), file.length > 0 else { continue }
            let clip = Clip(id: id, side: side, start: Double(ms) / 1000,
                            seconds: Double(file.length) / file.fileFormat.sampleRate)
            meeting.add(clip)
        }
    }

    package func bytes(_ m: Meeting) -> Int {
        let files = (try? fm.contentsOfDirectory(at: audio(m.id), includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    package func trashAudio(_ m: Meeting) throws {
        try fm.trashItem(at: audio(m.id), resultingItemURL: nil)
    }

    package func trashMeeting(_ m: Meeting) throws {
        try fm.trashItem(at: home(m.id), resultingItemURL: nil)
    }

    package func checkSpace() throws {
        let free = try base.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        if let free, free < 512 * 1024 * 1024 {
            throw Problem("Осталось меньше 512 МБ. Освободите место перед следующей записью.")
        }
    }
}
