import Foundation

/// No transcript copy, recipient, or delivery claim from a third party.
package struct TeamDelivery: Codable {
    let decisions: [UUID]
    let confirmedAt: Date
    var copiedAt: Date?
    var reportedAt: Date?
    package var remindAt: Date?
}

package enum TeamStatus: String {
    case none, draft, confirmed, copied, sent
}

package extension Decision {
    var isTask: Bool { kind != "agreement" }
}

/// Index conflicts once per workspace snapshot. The ledger, not the web page,
/// remains authoritative about previous versions and replacements.
package struct TeamIndex {
    private struct Key: Hashable {
        let project: String
        let topic: String
    }
    private let ledger: Ledger
    private let incomplete: Bool
    private var conflicts = Set<UUID>()

    package init(_ ledger: Ledger, incomplete: Bool = false) {
        self.ledger = ledger
        self.incomplete = incomplete
        var topics = [Key: UUID]()
        for row in ledger.records where row.decision.review == .draft || ledger.current(row.decision) {
            let key = Key(project: row.project.key, topic: row.topic.key)
            if let other = topics.updateValue(row.id, forKey: key) {
                conflicts.insert(row.id)
                conflicts.insert(other)
            }
        }
    }

    package func review(_ m: Meeting) -> TeamReview {
        let rows = m.decisions.filter { $0.review == .draft || ledger.current($0) }
        let wanted = Set(rows.map(\.evidence))
        var stamps = [UUID: String]()
        if !wanted.isEmpty {
            for line in m.lines where wanted.contains(line.id) {
                stamps[line.id] = stamp(line.at)
            }
        }
        let blocked = Set(rows.compactMap { d -> UUID? in
            incomplete || conflicts.contains(d.id) || stamps[d.evidence] == nil ||
                d.topic.clean.isEmpty || d.action.clean.isEmpty ? d.id : nil
        })
        let ready = m.phase != .writing && m.nextProcessingStep == nil && !m.overview.clean.isEmpty
        let issue: String
        if !ready { issue = "Сначала подготовьте конспект." }
        else if incomplete { issue = "Журнал неполный. Восстановите непрочитанные встречи." }
        else if !blocked.isEmpty { issue = "Проверьте исходные реплики и сравните версии решений в проекте." }
        else { issue = "" }

        var status: TeamStatus = ready ? .draft : .none
        if issue.isEmpty, let saved = m.teamDelivery, saved.decisions == rows.map(\.id),
           !rows.contains(where: { $0.review != .approved }) {
            status = saved.reportedAt != nil ? .sent : saved.copiedAt != nil ? .copied : .confirmed
        }
        return TeamReview(meeting: m, items: rows, stamps: stamps, blocked: blocked, issue: issue, status: status)
    }

    /// One atomic replacement in the same meeting file. Never silently replace a
    /// previous decision or approve only the first half of a conflicted list.
    package func confirm(_ meeting: inout Meeting, now: Date = Date()) throws {
        let state = review(meeting)
        guard state.issue.isEmpty else { throw Problem(state.issue) }
        guard state.status == .draft else { return }
        let approved = try meeting.decisions.map { proposal in
            try proposal.review == .draft ? ledger.approve(proposal, in: meeting, replacing: nil) : proposal
        }
        meeting.decisions = approved
        meeting.teamDelivery = TeamDelivery(decisions: state.items.map(\.id), confirmedAt: now)
    }

    package func record(_ event: TeamEvent, in meeting: inout Meeting, now: Date = Date()) throws {
        let state = review(meeting)
        guard var delivery = meeting.teamDelivery, state.canShare else {
            throw Problem("Сначала проверьте актуальные итоги.")
        }
        switch event {
        case .copied:
            if state.status == .sent { return }
            delivery.copiedAt = now
            delivery.remindAt = nil
        case .sent:
            guard state.status == .copied else { throw Problem("Сначала скопируйте текст для команды.") }
            delivery.reportedAt = now
            delivery.remindAt = nil
        case .later:
            guard state.status != .sent else { throw Problem("Итоги уже отмечены как отправленные.") }
            delivery.remindAt = now.addingTimeInterval(15 * 60)
        }
        meeting.teamDelivery = delivery
    }

    package func complete(_ id: UUID, done: Bool, in m: inout Meeting) throws {
        let state = review(m)
        guard !state.blocked.contains(id), state.items.contains(where: {
            $0.id == id && $0.isTask && $0.review == .approved
        }) else { throw Problem("Сначала подтвердите актуальную версию задачи.") }
        if (m.finished?.contains(id) == true) != done { m.toggleCompletion(id) }
    }
}

package enum TeamEvent { case copied, sent, later }

package struct TeamReview {
    fileprivate let meeting: Meeting
    package let items: [Decision]
    package let stamps: [UUID: String]
    package let blocked: Set<UUID>
    package let issue: String
    package let status: TeamStatus
    package var canShare: Bool { status == .confirmed || status == .copied || status == .sent }

    /// Allowlist only content displayed during review. Never use the full archive
    /// exporter, note text, audio, transcript excerpts, or reviewer metadata.
    package var teamText: String {
        let m = meeting
        guard canShare else { return "" }
        let overview = m.overview.clean
        let duplicate = items.first { !$0.isTask && $0.action.clean == overview && $0.owner.clean.isEmpty && $0.due.clean.isEmpty }
        var sections = [m.title + " · " + m.date.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).day().month(.wide).year()),
                        overview]
        for (label, task) in [("Решения", false), ("Задачи", true)] {
            let list = items.filter { $0.isTask == task && $0.id != duplicate?.id }.enumerated().map { index, d in
                let body = [d.action.clean, d.owner.clean, d.due.clean].filter { !$0.isEmpty }.joined(separator: " · ")
                return "\(index + 1). " + body
            }
            if !list.isEmpty { sections.append(([label] + list).joined(separator: "\n")) }
        }
        let questions = (m.questions ?? []).map(\.clean).filter { !$0.isEmpty }
        if !questions.isEmpty {
            sections.append("Открытые вопросы\n" + questions.map { "• " + $0 }.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}
