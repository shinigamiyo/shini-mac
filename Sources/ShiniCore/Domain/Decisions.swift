import Foundation

package enum Review: String, Codable {
    case draft = "На проверке"
    case approved = "Подтверждено"
    case declined = "Отклонено"
}

package struct Decision: Codable, Identifiable {
    package var id = UUID()
    package var topic: String
    package var action: String
    package var owner: String
    package var due: String
    package let evidence: UUID
    package var kind: String?
    package var review = Review.draft
    package var replaces: UUID?
    package var confirmedAt: Date?

    package init(topic: String, action: String, owner: String = "", due: String = "", evidence: UUID) {
        self.topic = topic
        self.action = action
        self.owner = owner
        self.due = due
        self.evidence = evidence
    }
}

package struct Record: Identifiable {
    package let meeting: UUID
    package let project: String
    package let date: Date
    package let decision: Decision
    package var id: UUID { decision.id }
    package var topic: String { decision.topic }
}

package struct Ledger {
    package let records: [Record]
    private let replaced: Set<UUID>

    package init(_ meetings: [Meeting]) {
        records = meetings.flatMap { m in
            m.decisions.map { Record(meeting: m.id, project: m.project, date: m.date, decision: $0) }
        }.sorted { $0.date > $1.date }
        replaced = Set(records.compactMap { $0.decision.replaces })
    }

    package func current(_ d: Decision) -> Bool {
        d.review == .approved && !replaced.contains(d.id)
    }

    package func history(project: String, topic: String) -> [Record] {
        records.filter { $0.project.key == project.key && $0.topic.key == topic.key }
    }

    package func active(project: String, topic: String) -> Record? {
        history(project: project, topic: topic).first { current($0.decision) }
    }

    package func blocked(_ d: Decision, in meeting: Meeting) -> Bool {
        !current(d) || history(project: meeting.project, topic: d.topic)
            .contains { $0.decision.review == .draft }
    }

    package func approve(_ proposal: Decision, in meeting: Meeting, replacing expected: UUID?) throws -> Decision {
        guard !proposal.topic.clean.isEmpty, !proposal.action.clean.isEmpty,
              proposal.review == .draft,
              meeting.lines.contains(where: { $0.id == proposal.evidence }) else {
            throw Problem("Укажите тему, формулировку и исходную реплику.")
        }
        let prior = active(project: meeting.project, topic: proposal.topic)
        guard prior?.id == expected else { throw Problem("Версия изменилась. Откройте решение заново.") }
        if let prior, prior.date > meeting.date {
            throw Problem("У этой темы есть более поздняя встреча. Проверьте её перед правкой.")
        }
        var result = proposal
        result.topic = result.topic.clean
        result.action = result.action.clean
        result.review = .approved
        result.replaces = prior?.id
        result.confirmedAt = Date()
        return result
    }
}
