import AVFoundation
import Combine
import ShiniCore

/// Temporary clips use the same encoder as meetings. Only the current trial
/// is kept in memory, and only until playback, dismissal or expiry.
@MainActor
final class SoundCheck: ObservableObject {
    enum Phase { case ready, starting, listening, stopping, review, playing, done, failed }
    @Published private(set) var phase = Phase.ready
    @Published private(set) var reading = Readout()
    @Published private(set) var message = ""
    private var clips: [Clip] = []
    private var players: [(Double, AVAudioPlayer)] = []
    private var recorder: CaptureSession?
    private var task: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var cancelled = false
    private var failure: Error?
    private var folder: URL?
    static let duration = 10.0
    var capturing: Bool { phase == .starting || phase == .listening || phase == .stopping }
    var hasAudio: Bool { !players.isEmpty }
    private static let prefix = "com.shinigamiyo.shini.soundcheck-"

    // Recover private sound checks and recognition inputs left by interrupted processes.
    static func removeInterruptedTrials() {
        let fm = FileManager.default
        let directories = (try? fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil)) ?? []
        for url in directories {
            guard let prefix = [Self.prefix, "com.shinigamiyo.shini.voice-"].first(where: { url.lastPathComponent.hasPrefix($0) }) else { continue }
            let suffix = url.lastPathComponent.dropFirst(prefix.count).split(separator: "_")
            guard suffix.count == 2, let pid = Int32(suffix[0]), pid > 0,
                  UUID(uuidString: String(suffix[1])) != nil, kill(pid, 0) != 0, errno == ESRCH else { continue }
            try? fm.removeItem(at: url)
        }
    }

    func begin(pid: pid_t?) {
        guard !capturing else { return }
        discard()
        guard folder == nil else { return }
        cancelled = false
        failure = nil
        message = ""
        reading = Readout()
        phase = .starting
        task = Task { await run(pid: pid) }
    }

    private func run(pid: pid_t?) async {
        defer { task = nil }
        do {
            let filter = try await CaptureSession.source(pid: pid)
            guard !cancelled else { phase = .ready; return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(
                Self.prefix + String(getpid()) + "_" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                                 attributes: [.posixPermissions: 0o700])
            folder = url
            let session = CaptureSession(folder: url, limit: Self.duration, part: { [weak self] in
                self?.clips.append($0)
            }, failed: { [weak self] in self?.failure = $0 })
            recorder = session
            try await session.start(filter: filter)
            phase = .listening
            while !cancelled && failure == nil {
                reading = session.snapshot()
                if reading.elapsed >= Self.duration { break }
                try? await Task.sleep(for: .milliseconds(180))
            }
        } catch { failure = error }

        phase = .stopping
        if let recorder {
            let (_, error) = await recorder.stop()
            reading = recorder.snapshot()
            failure = failure ?? error
        }
        recorder = nil
        if !cancelled && failure == nil {
            do {
                for clip in clips {
                    guard let folder else { throw Problem("Проба недоступна.") }
                    let data = try Data(contentsOf: folder.appendingPathComponent(clip.file))
                    let player = try AVAudioPlayer(data: data)
                    guard player.duration > 0 else { throw Problem("Пустая проба.") }
                    players.append((clip.start, player))
                }
            } catch { failure = error }
        }
        let sides = Set(clips.map(\.side))
        for side in Side.allCases where !sides.contains(side) { reading.signals[side] = nil }
        clips.removeAll()
        guard eraseFiles() else { return }
        if cancelled {
            phase = .ready
            discard()
            return
        }
        if let failure {
            players.removeAll()
            phase = .failed
            message = CaptureAccess.message(failure)
        } else if players.isEmpty {
            phase = .failed
            message = "Звук не поступил. Проверьте микрофон и источник."
        } else {
            phase = .review
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                self?.finishListening()
            }
        }
    }

    func listen() {
        guard phase == .review, let first = players.first else { return }
        expiry?.cancel()
        let start = first.1.deviceCurrentTime + 0.15
        var end = 0.0
        for (offset, player) in players {
            guard player.play(atTime: start + offset) else {
                finishListening()
                message = "Не удалось воспроизвести пробу. Проверьте выход звука."
                return
            }
            end = max(end, offset + player.duration)
        }
        phase = .playing
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(end + 0.3))
            guard !Task.isCancelled else { return }
            self?.finishListening()
        }
    }

    func finishListening() {
        expiry?.cancel()
        players.forEach { $0.1.stop() }
        players.removeAll()
        phase = .done
        message = "Проба удалена"
    }

    func discard() {
        if capturing {
            cancelled = true
            task?.cancel()
            return
        }
        finishListening()
        if eraseFiles() {
            message = ""
            phase = .ready
            reading = Readout()
        }
    }

    private func eraseFiles() -> Bool {
        guard let folder else { return true }
        do {
            try FileManager.default.removeItem(at: folder)
            self.folder = nil
            return true
        } catch {
            players.removeAll()
            phase = .failed
            message = "Не удалось удалить временные файлы. Повторите очистку."
            return false
        }
    }
}
