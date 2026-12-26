import Foundation

package struct Problem: LocalizedError {
    let message: String
    package init(_ message: String) { self.message = message }
    package var errorDescription: String? { message }
}

package extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var key: String {
        lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

package func stamp(_ seconds: Double) -> String {
    let n = Int(max(0, seconds))
    return n >= 3600
        ? String(format: "%d:%02d:%02d", n / 3600, n / 60 % 60, n % 60)
        : String(format: "%02d:%02d", n / 60, n % 60)
}

package enum Side: String, Codable, CaseIterable {
    case microphone = "Я"
    case system = "Звонок"
    package var prefix: String { self == .microphone ? "mic" : "call" }
}

package struct Clip: Codable, Identifiable {
    package let id: UUID
    package let side: Side
    package let start: Double
    package let seconds: Double
    package var engine: String?
    package var file: String { "\(side.prefix)_\(Int((start * 1000).rounded()))_\(id.uuidString).m4a" }

    package init(id: UUID = UUID(), side: Side, start: Double, seconds: Double) {
        self.id = id
        self.side = side
        self.start = start
        self.seconds = seconds
    }
}

package struct Line: Codable, Identifiable {
    package var id = UUID()
    package let clip: UUID
    package let side: Side
    package var at: Double
    package var text: String
    package var voice: Int?
    package var words: [TimedWord]?
    package var isVoiceAnchor: Bool?
    package var mixedVoices: Bool?
    package var name: String?
    package var original: String?
    package var end: Double?

    package init(clip: UUID, side: Side, at: Double, text: String, end: Double? = nil) {
        self.clip = clip
        self.side = side
        self.at = at
        self.text = text
        self.end = end
    }
}

package struct Flag: Codable, Identifiable {
    package var lineID: UUID?
    package var id = UUID()
    package let at: Double
    package var label: String
    package init(at: Double, label: String) {
        self.at = at
        self.label = label
    }
}

package enum Phase: String, Codable {
    case writing = "Идёт запись"
    case interrupted = "Запись прервана"
    case saved = "Запись сохранена"
    case textOnly = "Без аудио"
}

package struct Meeting: Codable, Identifiable {
    package let id: UUID
    package let date: Date
    package var title: String { didSet { if oldValue != title { teamDelivery = nil } } }
    package var project: String { didSet { if oldValue != project { teamDelivery = nil } } }
    package let source: String
    package var phase = Phase.writing
    package var duration: Double = 0
    package var clips: [Clip] = []
    package var flags: [Flag] = []
    package var lines: [Line] = [] { didSet { teamDelivery = nil } }
    package var speakerMarks: [SpeakerMark]?
    package var chapters: [Chapter]?
    package var topics: [SummaryTopic]?
    package var questions: [String]? { didSet { if oldValue != questions { teamDelivery = nil } } }
    package var overview = "" {
        didSet {
            if oldValue != overview { teamDelivery = nil }
            if overview.isEmpty { topics = nil; questions = nil }
        }
    }
    package var occurrence: String?
    package var personal: Set<UUID>?
    package var excluded: Set<UUID>?
    package var finished: Set<UUID>?
    package var notes = ""
    package var decisions: [Decision] = [] { didSet { teamDelivery = nil } }
    // A user report, separate from the receipts returned by integrations.
    // Private notes, bookmarks and local completion marks are not part of this text.
    package var teamDelivery: TeamDelivery?
    package var receipts: [Receipt] = []
    package var warnings: [String] = []

    package init(title: String, project: String, source: String, date: Date = Date()) {
        id = UUID()
        self.date = date
        self.title = title.clean.isEmpty ? "Встреча " + date.formatted(date: .numeric, time: .shortened) : title.clean
        self.project = project.clean.isEmpty ? "Личное" : project.clean
        self.source = source
    }

    package var hasAudio: Bool { phase != .textOnly && !clips.isEmpty }
    package var complete: Bool { !clips.isEmpty && clips.allSatisfy { $0.engine != nil } }
    /// Short-circuit a match instead of copying an entire transcript on each keystroke.
    package func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        func contains(_ value: String) -> Bool { value.localizedCaseInsensitiveContains(query) }
        if [title, project, source, notes, overview].contains(where: contains) { return true }
        if topics?.contains(where: { contains($0.title) || contains($0.detail) }) == true ||
            questions?.contains(where: contains) == true { return true }
        if flags.contains(where: { contains($0.label) }) { return true }
        if decisions.contains(where: { [$0.topic, $0.action, $0.owner, $0.due].contains(where: contains) }) {
            return true
        }
        return lines.contains { contains($0.text) || contains($0.speaker) }
    }

    package mutating func add(_ clip: Clip) {
        guard !clips.contains(where: { $0.id == clip.id }) else { return }
        clips.append(clip)
        clips.sort { $0.start < $1.start }
        duration = max(duration, clip.start + clip.seconds)
    }

    package mutating func apply(_ result: [Line], to clip: Clip, engine: String) throws {
        guard let i = clips.firstIndex(where: { $0.id == clip.id && $0.engine == nil }) else {
            throw Problem("Фрагмент уже обработан или отсутствует.")
        }
        lines.append(contentsOf: result)
        applyMarks(to: clip.id)
        lines.sort { $0.at < $1.at }
        clips[i].engine = engine
    }
}
