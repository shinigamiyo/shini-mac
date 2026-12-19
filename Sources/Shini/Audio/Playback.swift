import AVFoundation
import Combine
import ShiniCore

@MainActor
final class Playback: ObservableObject {
    @Published private(set) var position = 0.0
    @Published private(set) var playing = false
    @Published var error: String?
    private var active: [Side: (UUID, AVAudioPlayer)] = [:]
    private var timer: Timer?
    private var origin = 0.0
    private var meetingID: UUID?

    func play(_ m: Meeting, library: Library, at t: Double) {
        stop()
        error = nil
        meetingID = m.id
        origin = ProcessInfo.processInfo.systemUptime - max(0, t)
        playing = true
        update(m, library)
        guard playing else { return }
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.playing, self.meetingID == m.id else { return }
                self.update(m, library)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop(reset: Bool = false) {
        timer?.invalidate()
        timer = nil
        active.values.forEach { $0.1.stop() }
        active.removeAll()
        playing = false
        if reset { position = 0 }
    }

    private func update(_ m: Meeting, _ library: Library) {
        position = ProcessInfo.processInfo.systemUptime - origin
        guard position < m.duration else { stop(reset: true); return }
        for side in Side.allCases {
            let part = m.clips.last { $0.side == side && $0.start <= position && position < $0.start + $0.seconds }
            if part?.id == active[side]?.0 { continue }
            active.removeValue(forKey: side)?.1.stop()
            guard let part else { continue }
            do {
                let player = try AVAudioPlayer(contentsOf: library.file(m.id, part))
                player.currentTime = max(0, position - part.start)
                guard player.play() else { throw Problem("Не удалось воспроизвести дорожку.") }
                active[side] = (part.id, player)
            } catch {
                self.error = error.localizedDescription
                stop()
                return
            }
        }
    }
}
