import Foundation

/// A derived view over the archive. Queue membership never changes stored data.
package enum ProcessingStep {
    case speech
    case resumeSpeech
    case minutes
}

package extension Meeting {
    var nextProcessingStep: ProcessingStep? {
        guard phase != .writing else { return nil }
        if hasAudio && !complete {
            return clips.contains { $0.engine != nil } ? .resumeSpeech : .speech
        }
        if !lines.isEmpty && overview.clean.isEmpty { return .minutes }
        return nil
    }

    var draftCount: Int { decisions.lazy.filter { $0.review == .draft }.count }

    func nearestLine(to offset: Double) -> Line? {
        // Lines are kept in chronological order by Meeting.apply.
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            if lines[mid].at < offset { lower = mid + 1 } else { upper = mid }
        }
        guard lower > 0 else { return lines.first }
        guard lower < lines.count else { return lines.last }
        let before = lines[lower - 1], after = lines[lower]
        return offset - before.at <= after.at - offset ? before : after
    }
}

package struct ProjectBrief {
    package let recent: [Record]
    package let topicsToReview: [String]
}

package extension Ledger {
    func briefing(project: String) -> ProjectBrief {
        let key = project.key
        let rows = records.filter { $0.project.key == key }
        var pending = Set<String>()
        var topics = [String]()
        for row in rows where row.decision.review == .draft {
            if pending.insert(row.topic.key).inserted { topics.append(row.topic) }
        }
        // The ledger is newest-first. Suppress every topic with an unresolved
        // change, even if the draft isn't among the three newest records.
        var seen = pending
        var recent = [Record]()
        for row in rows where current(row.decision) {
            guard seen.insert(row.topic.key).inserted else { continue }
            recent.append(row)
            if recent.count == 3 { break }
        }
        return ProjectBrief(recent: recent, topicsToReview: topics)
    }
}

package extension Meeting {
    func mine(_ decision: Decision) -> Bool {
        guard excluded?.contains(decision.id) != true else { return false }
        return personal?.contains(decision.id) == true || decision.owner.key == "я"
    }

    mutating func setMine(_ decision: Decision, _ value: Bool) {
        if value {
            excluded?.remove(decision.id)
            personal = (personal ?? []).union([decision.id])
        } else {
            personal?.remove(decision.id)
            excluded = (excluded ?? []).union([decision.id])
        }
    }

    mutating func toggleCompletion(_ id: UUID) {
        var ids = finished ?? []
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
        finished = ids
    }
}
