import Foundation

package struct SummaryTopic: Codable, Sendable {
    package let title: String
    package let detail: String
    package init(title: String, detail: String) {
        self.title = title
        self.detail = detail
    }
}

package struct RecapGroup {
    package let title: String
    package let items: [Decision]
}

package extension Meeting {
    mutating func applyMinutes(_ minutes: Minutes) {
        overview = minutes.overview
        chapters = minutes.chapters
        topics = minutes.topics
        questions = minutes.questions
        // Keep all user edits and review IDs. A single line can contain several tasks.
        let proposals = Dictionary(grouping: minutes.decisions, by: \.evidence)
        for item in minutes.decisions {
            let single = proposals[item.evidence]?.filter { $0.topic.key == item.topic.key }.count == 1
            if let i = decisions.firstIndex(where: {
                $0.evidence == item.evidence && ($0.action.key == item.action.key ||
                    (single && $0.topic.key == item.topic.key && ($0.kind == item.kind || $0.kind == nil)))
            }) {
                if decisions[i].review == .draft && decisions[i].kind == nil { decisions[i].kind = item.kind }
            } else {
                decisions.append(item)
            }
        }
    }

    func recapGroups(_ ledger: Ledger) -> [RecapGroup] {
        let visible = decisions.filter { $0.review == .draft || ledger.current($0) }
        return [
            RecapGroup(title: "О чём договорились", items: visible.filter { $0.kind == "agreement" }),
            RecapGroup(title: "Что сделать", items: visible.filter { $0.kind == "task" }),
            RecapGroup(title: "Договорённости и задачи", items: visible.filter { $0.kind != "agreement" && $0.kind != "task" })
        ].filter { !$0.items.isEmpty }
    }

    func recapText(ledger: Ledger) -> String {
        var sections = [title, overview]
        if let topics, !topics.isEmpty {
            sections.append("Что обсудили")
            sections += topics.map { $0.title + "\n" + $0.detail }
        } else {
            for chapter in chapters ?? [] {
                let time = lines.first { $0.id == chapter.id }.map { stamp($0.at) + "  " } ?? ""
                sections.append(time + chapter.summary)
            }
        }
        let groups = recapGroups(ledger)
        if groups.contains(where: { $0.items.contains { $0.review == .draft } }) {
            sections.append("Пункты из расшифровки могут содержать ошибки.")
        }
        for group in groups {
            sections.append(group.title + "\n" + group.items.enumerated().map { n, item in
                let time = lines.first { $0.id == item.evidence }.map { stamp($0.at) } ?? ""
                let warning = ledger.current(item) && ledger.blocked(item, in: self) ? "Есть правки" : ""
                return "\(n + 1). " + [item.action, item.owner, item.due, time, warning]
                    .filter { !$0.isEmpty }.joined(separator: " · ")
            }.joined(separator: "\n"))
        }
        if let questions, !questions.isEmpty {
            sections.append("Открытые вопросы\n" + questions.map { "• " + $0 }.joined(separator: "\n"))
        }
        return sections.joined(separator: "\n\n")
    }
}
