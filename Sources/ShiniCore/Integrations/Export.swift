import Foundation

/// Explicit projection: no local paths, delivery addresses, keys or media.
package enum Export {
    private struct PublicLine: Encodable {
        let id: UUID
        let clip: UUID
        let side: String
        let at: Double
        let text: String

        init(_ line: Line) {
            id = line.id
            clip = line.clip
            side = line.speaker
            at = line.at
            text = line.text
        }
    }

    private struct Page: Encodable {
        let id: UUID
        let title: String
        let date: Date
        let project: String
        let duration: Double
        let overview: String
        let topics: [SummaryTopic]?
        let questions: [String]?
        let notes: String
        let lines: [PublicLine]
        let chapters: [Chapter]?
        let flags: [Flag]
        let decisions: [Decision]
        let superseded: [UUID]
        let held: [UUID]
        let warnings: [String]
    }

    private struct Archive: Encodable {
        let schema = "shini.notebook.v1"
        let exportedAt = Date()
        let reviewComplete: Bool
        let meetings: [Page]
    }

    package static func archive(_ meetings: [Meeting], ledger: Ledger, reviewComplete: Bool) throws -> Data {
        let pages = meetings.map { m in
            Page(id: m.id, title: m.title, date: m.date, project: m.project, duration: m.duration,
                 overview: m.overview, topics: m.topics, questions: m.questions, notes: m.notes, lines: m.lines.map(PublicLine.init), chapters: m.chapters, flags: m.flags,
                 decisions: m.decisions,
                 superseded: m.decisions.filter { $0.review == .approved && !ledger.current($0) }.map(\.id),
                 held: m.decisions.filter { ledger.current($0) && ledger.blocked($0, in: m) }.map(\.id),
                 warnings: m.warnings)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Archive(reviewComplete: reviewComplete, meetings: pages))
    }

    package static func markdown(_ m: Meeting, ledger: Ledger, reading: ReadingMode = .standard) -> Data {
        var rows = ["# " + m.title, m.project + " · " + m.date.formatted() + " · " + stamp(m.duration)]
        rows += m.warnings.map { "> " + $0 }
        if !m.overview.isEmpty { rows += ["## Конспект модели", m.overview] }
        for topic in m.topics ?? [] {
            rows += ["### " + topic.title, topic.detail]
        }
        if let questions = m.questions, !questions.isEmpty {
            rows += ["## Открытые вопросы", questions.map { "- " + $0 }.joined(separator: "\n")]
        }
        for chapter in m.chapters ?? [] where m.topics?.isEmpty != false {
            if let line = m.lines.first(where: { $0.id == chapter.id }) {
                rows.append("### " + stamp(line.at) + "\n" + chapter.summary)
            }
        }
        if !m.notes.isEmpty { rows += ["## Заметки", m.notes] }
        if !m.decisions.isEmpty { rows.append("## Решения") }
        for d in m.decisions {
            var status = d.review.rawValue
            if d.review == .approved && !ledger.current(d) { status = "Заменено" }
            if ledger.current(d) && ledger.blocked(d, in: m) { status += " · есть правки" }
            let kind = d.kind == "task" ? "Задача · " : d.kind == "agreement" ? "Договорённость · " : ""
            rows.append("### \(kind)\(d.topic) · \(status)")
            rows.append([d.action, d.owner, d.due].filter { !$0.isEmpty }.joined(separator: " · "))
            if let line = m.lines.first(where: { $0.id == d.evidence }) {
                rows.append("> \(stamp(line.at))  \(line.text)")
            }
        }
        if !m.flags.isEmpty { rows += ["## Метки"] + m.flags.map { stamp($0.at) + "  " + $0.label } }
        if !m.lines.isEmpty { rows.append("## Расшифровка") }
        rows += reading.rows(m).map { "\(stamp($0.at))  **\($0.speaker)**  \($0.text)" }
        return Data(rows.joined(separator: "\n\n").utf8)
    }
}
