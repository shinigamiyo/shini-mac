import AppKit
import ShiniCore

private struct MinutesEdit: Decodable {
    let meeting: UUID
    let overview: String
    let questions: [String]
}

private struct TeamChange: Decodable {
    let meeting: UUID
    let id: UUID
    let done: Bool?
    let text: String?
    let owner: String?
    let due: String?
}

extension Workspace {
    /// The task list only receives decision fields. Keep other meetings' notes,
    /// summaries, and transcript bodies out of the web view.
    var teamSnapshot: Fields {
        let index = TeamIndex(ledger, incomplete: skipped > 0)
        var reviews = [Fields](), tasks = [Fields](), result = Fields()
        for m in meetings {
            let state = index.review(m)
            let reminder = state.canShare ? m.teamDelivery?.remindAt : nil
            let row: Fields = ["id": m.id.uuidString, "title": m.title, "project": m.project,
                               "date": m.date.formatted(.dateTime.day().month(.abbreviated)),
                               "status": state.status.rawValue,
                               "remindAt": (reminder?.timeIntervalSince1970 ?? 0) * 1000]
            if state.status != .none { reviews.append(row) }
            var items = [Fields]()
            for d in state.items {
                let blocked = state.blocked.contains(d.id)
                var item: Fields = ["id": d.id.uuidString, "topic": d.topic, "text": d.action,
                                    "owner": d.owner, "due": d.due, "kind": d.isTask ? "task" : "agreement",
                                    "line": d.evidence.uuidString, "time": state.stamps[d.evidence] ?? "",
                                    "done": m.finished?.contains(d.id) == true, "mine": m.mine(d),
                                    "draft": d.review == .draft, "blocked": blocked]
                if m.id == selected { items.append(item) }
                if d.isTask && !blocked {
                    item["meeting"] = m.id.uuidString
                    item["title"] = m.title
                    item["project"] = m.project
                    tasks.append(item)
                }
            }
            if m.id == selected {
                var current = row
                current["items"] = items
                current["teamText"] = state.teamText
                current["issue"] = state.issue
                result["review"] = current
            }
        }
        result["reviews"] = reviews
        result["tasks"] = tasks
        return result
    }

    /// The caller checks that the workspace is idle. No action accepts arbitrary
    /// clipboard contents, controls the meeting identifier of a copy, or sends data.
    func handleTeamAction(_ action: String, _ value: String, copyText: @MainActor (String) -> Bool = { text in
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }) -> Bool {
        guard ["teamMinutes", "teamConfirm", "teamCopy", "teamLater", "teamSent", "teamEdit", "teamDone"].contains(action) else {
            return false
        }
        do {
            guard skipped == 0 else { throw Problem("Сначала восстановите непрочитанные встречи.") }
            if action == "teamMinutes" {
                guard value.utf8.count <= 262_144,
                      let edit = try? JSONDecoder().decode(MinutesEdit.self, from: Data(value.utf8)),
                      let page = current, page.id == edit.meeting, !page.overview.clean.isEmpty,
                      !edit.overview.clean.isEmpty, edit.overview.count <= 24_000,
                      edit.questions.joined(separator: "\n").count <= 12_000 else {
                    throw Problem("Проверьте текст и откройте итоги заново.")
                }
                let questions = edit.questions.map(\.clean).filter { !$0.isEmpty }
                try change(page.id) { m in
                    m.overview = edit.overview.clean
                    if questions != (m.questions ?? []) { m.questions = questions }
                }
                return true
            }
            let index = TeamIndex(ledger)
            if action == "teamDone" || action == "teamEdit" {
                guard value.utf8.count <= 65_536,
                      let payload = try? JSONDecoder().decode(TeamChange.self, from: Data(value.utf8)),
                      let page = meetings.first(where: { $0.id == payload.meeting }) else {
                    throw Problem("Откройте задачу заново.")
                }
                if action == "teamDone", let done = payload.done {
                    try change(page.id) { try index.complete(payload.id, done: done, in: &$0) }
                } else if action == "teamEdit" {
                    try editTeamTask(payload, in: page, index: index)
                }
                return true
            }
            guard let page = current, UUID(uuidString: value) == page.id else {
                throw Problem("Выбранная встреча изменилась.")
            }
            switch action {
            case "teamConfirm":
                try change(page.id) { try index.confirm(&$0) }
            case "teamCopy":
                let text = index.review(page).teamText
                guard !text.isEmpty else { throw Problem("Сначала проверьте актуальные итоги.") }
                guard copyText(text) else {
                    throw Problem("Не удалось скопировать итоги.")
                }
                do { try change(page.id) { try index.record(.copied, in: &$0) } }
                catch { throw Problem("Текст скопирован, но сохранить отметку не удалось. " + error.localizedDescription) }
            case "teamSent":
                try change(page.id) { try index.record(.sent, in: &$0) }
            case "teamLater":
                try change(page.id) { try index.record(.later, in: &$0) }
            default: break
            }
        } catch { notice = error.localizedDescription }
        return true
    }

    private func editTeamTask(_ payload: TeamChange, in m: Meeting, index: TeamIndex) throws {
        let state = index.review(m)
        guard !state.blocked.contains(payload.id),
              let original = state.items.first(where: { $0.id == payload.id && $0.isTask }) else {
            throw Problem("Проверьте версию задачи в проекте.")
        }
        let text = payload.text?.clean ?? original.action
        let owner = payload.owner?.clean ?? original.owner
        let due = payload.due?.clean ?? original.due
        guard !text.isEmpty else { throw Problem("Укажите задачу.") }
        guard text != original.action || owner != original.owner || due != original.due else { return }
        if original.review == .approved {
            // Approved decisions are immutable. Let the existing native sheet
            // compare versions, keep receipts and require explicit replacement.
            var revision = Decision(topic: original.topic, action: text, owner: owner, due: due,
                                    evidence: original.evidence)
            revision.kind = original.kind
            sheet = .decision(m, revision)
        } else {
            var draft = original
            draft.action = text
            draft.owner = owner
            draft.due = due
            try review(draft, in: m, as: .draft, replacing: nil)
        }
    }

    /// Only show a generic, in-app reminder. Reminders survive relaunch in
    /// the meeting file. No system permissions or lock-screen notifications.
    func scheduleTeamReminders() {
        teamReminder?.cancel()
        teamReminder = nil
        guard let next = meetings.compactMap({ $0.teamDelivery?.remindAt })
            .filter({ $0 > remindersShownThrough }).min() else { return }
        teamReminder = Task { @MainActor [weak self] in
            do {
                while next > Date() {
                    try await Task.sleep(for: .seconds(min(900, next.timeIntervalSinceNow)))
                }
                while self?.notice != nil || self?.busy == true || self?.sheet != nil {
                    try await Task.sleep(for: .seconds(5))
                }
            } catch { return }
            guard let self, !Task.isCancelled else { return }
            self.remindersShownThrough = Date()
            self.notice = "Вы откладывали отправку итогов. Откройте «На проверку»."
            self.scheduleTeamReminders()
        }
    }
}
