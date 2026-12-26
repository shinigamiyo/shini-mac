import Foundation
import ShiniCore

@main
struct TeamReviewCheck {
    static func fixture() -> Meeting {
        var m = Meeting(title: "Демо", project: "Тест", source: "Fixture")
        m.phase = .textOnly
        m.notes = "PRIVATE-NOTES"
        m.flags = [Flag(at: 35, label: "PRIVATE-FLAG")]
        m.lines = [Line(clip: UUID(), side: .system, at: 35, text: "PRIVATE-TRANSCRIPT"),
                   Line(clip: UUID(), side: .microphone, at: 183, text: "PRIVATE-TRANSCRIPT-2")]
        m.overview = "Начинаем пилот."
        m.questions = ["Кто соберёт отзывы?"]
        var task = Decision(topic: "Бета", action: "Открыть доступ", owner: "Иван", evidence: m.lines[0].id)
        task.kind = "task"
        var second = Decision(topic: "Инструкция", action: "Проверить письмо", evidence: m.lines[1].id)
        second.kind = "task"
        var ignored = Decision(topic: "Архив", action: "PRIVATE-DECLINED", evidence: m.lines[1].id)
        ignored.review = .declined
        m.decisions = [task, second, ignored]
        return m
    }

    static func checkDomain() throws {
        var m = fixture()
        let encoder = JSONEncoder()
        let legacy = try encoder.encode(m)
        precondition(!String(decoding: legacy, as: UTF8.self).contains("teamDelivery"))
        m = try JSONDecoder().decode(Meeting.self, from: legacy)
        let draft = TeamIndex(Ledger([m]))
        precondition(draft.review(m).status == .draft && draft.review(m).teamText.isEmpty)
        let id = m.decisions[0].id
        do { try draft.complete(id, done: true, in: &m); preconditionFailure() } catch is Problem {}
        try draft.confirm(&m)
        let index = TeamIndex(Ledger([m]))
        precondition(m.decisions.map(\.review) == [.approved, .approved, .declined])
        precondition(index.review(m).status == .confirmed)
        do { try index.record(.sent, in: &m); preconditionFailure() } catch is Problem {}
        try index.record(.copied, in: &m)
        let at = Date(timeIntervalSince1970: 1_000_000)
        try index.record(.later, in: &m, now: at)
        let persisted = try encoder.encode(m)
        m = try JSONDecoder().decode(Meeting.self, from: persisted)
        precondition(m.teamDelivery?.remindAt == at.addingTimeInterval(900))
        precondition(index.review(m).status == .copied)
        try index.record(.sent, in: &m)
        try index.record(.copied, in: &m)
        try index.confirm(&m)
        m.notes = "PRIVATE-UPDATED"
        precondition(index.review(m).status == .sent && m.teamDelivery?.remindAt == nil && m.receipts.isEmpty)
        let edits: [(inout Meeting) -> Void] = [
            { $0.overview = "Изменено" }, { $0.title += "!" }, { $0.lines[0].name = "Аня" },
            { $0.questions = [] }, { $0.decisions[0].due = "В пятницу" }, { $0.project += "!" }
        ]
        for edit in edits {
            var changed = m
            edit(&changed)
            let current = TeamIndex(Ledger([changed])).review(changed)
            precondition(current.status == .draft && current.teamText.isEmpty && changed.teamDelivery == nil)
        }
        let missing = TeamIndex(Ledger([m]), incomplete: true)
        precondition(!missing.review(m).canShare)
        var conflict = fixture()
        conflict.decisions[0].topic = "Уникально"
        let mixed = TeamIndex(Ledger([m, conflict]))
        precondition(!mixed.review(m).canShare)
        do { try mixed.confirm(&conflict); preconditionFailure() } catch is Problem {}
        precondition(conflict.draftCount == 2 && conflict.teamDelivery == nil)
        var orphan = fixture()
        orphan.lines.removeLast()
        let invalid = TeamIndex(Ledger([orphan]))
        do { try invalid.confirm(&orphan); preconditionFailure() } catch is Problem {}
        precondition(orphan.draftCount == 2)
        print("PASS old files, atomic approval, conflicting versions, missing sources, delivery and invalidation")
    }

    @MainActor static func main() async throws {
        try checkDomain()
        let home = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? "/")
            .resolvingSymlinksInPath()
        precondition(AppProfile.isLight && home.lastPathComponent.hasPrefix("check-home."))
        precondition(Library().base.resolvingSymlinksInPath().path.hasPrefix(home.path + "/"))
        let model = Workspace()
        precondition(model.meetings.isEmpty)
        let m = fixture()
        let id = m.id.uuidString
        try model.library.prepare(m.id)
        model.meetings = [m]
        model.selected = m.id
        var pasted = ""
        func command(_ action: String, _ value: String) {
            model.notice = nil
            let handled = model.handleTeamAction(action, value) { pasted = $0; return true }
            precondition(handled)
        }
        func review() -> Fields { model.teamSnapshot["review"] as! Fields }
        let task = m.decisions[0].id.uuidString
        let rows = model.teamSnapshot["tasks"] as! [Fields]
        precondition(rows.count == 2 && rows[0]["time"] as? String == "00:35")
        precondition(rows[1]["line"] as? String == m.lines[1].id.uuidString)
        let edit = #"{"meeting":"\#(id)","id":"\#(task)","owner":"Я","due":"В пятницу"}"#
        command("teamEdit", edit)
        precondition(model.current?.decisions[0].owner == "Я" && model.current?.decisions[0].due == "В пятницу")
        command("teamCopy", id)
        precondition(pasted.isEmpty && model.notice != nil)
        command("teamConfirm", id)
        precondition(review()["status"] as? String == "confirmed")
        let teamText = review()["teamText"] as! String
        precondition(!teamText.contains("PRIVATE") && teamText.contains("В пятницу") && teamText.contains("Кто соберёт отзывы?"))
        command("teamCopy", UUID().uuidString)
        precondition(pasted.isEmpty)
        _ = model.handleTeamAction("teamCopy", id) { _ in false }
        precondition(review()["status"] as? String == "confirmed")
        command("teamCopy", id)
        precondition(pasted == teamText && review()["status"] as? String == "copied")
        command("teamLater", id)
        precondition(model.teamReminder != nil)
        // Simulate reopening after a snooze elapsed. No notification or wait of 15 minutes.
        let index = TeamIndex(model.ledger)
        try model.change(m.id) { try index.record(.later, in: &$0, now: Date().addingTimeInterval(-901)) }
        try await Task.sleep(for: .milliseconds(150))
        precondition(model.notice?.contains("На проверку") == true && model.notice?.contains(m.title) == false)
        command("teamSent", id)
        precondition(review()["status"] as? String == "sent" && model.teamReminder == nil)
        let correction = #"{"meeting":"\#(id)","overview":"Исправленный текст","questions":[]}"#
        command("teamMinutes", correction.replacingOccurrences(of: id, with: UUID().uuidString))
        precondition(model.notice != nil && review()["status"] as? String == "sent")
        command("teamMinutes", correction)
        precondition(model.current?.overview == "Исправленный текст" && model.current?.questions == [])
        precondition(review()["status"] as? String == "draft" && review()["teamText"] as? String == "")
        command("teamConfirm", id)
        command("teamCopy", id)
        precondition(pasted.contains("Исправленный текст") && !pasted.contains("Кто соберёт отзывы?"))
        command("teamSent", id)
        print("PASS edits revoke confirmation, remove obsolete questions, require current meeting")
        let done = #"{"meeting":"\#(id)","id":"\#(task)","done":true}"#
        command("teamDone", done)
        command("teamDone", done)
        precondition(model.current?.finished?.contains(m.decisions[0].id) == true)
        command("teamDone", done.replacingOccurrences(of: "true", with: "false"))
        precondition(model.current?.finished?.contains(m.decisions[0].id) == false)
        let restored = try model.library.load().meetings[0]
        precondition(TeamIndex(Ledger([restored])).review(restored).status == .sent)
        command("teamEdit", edit.replacingOccurrences(of: "В пятницу", with: "В среду"))
        guard case .decision(let source, let next) = model.sheet else { preconditionFailure("Missing revision sheet") }
        precondition(next.id != m.decisions[0].id && next.evidence == m.decisions[0].evidence)
        precondition(next.due == "В среду" && model.current?.decisions[0].due == "В пятницу")
        try model.review(next, in: source, as: .approved, replacing: m.decisions[0].id)
        precondition(review()["status"] as? String == "draft")
        precondition((model.teamSnapshot["tasks"] as! [Fields]).count == 2 && model.current?.decisions.count == 4)
        model.sheet = nil
        print("PASS synthetic bridge, tasks, native clipboard substitute, private fields, reminders and reload")

        precondition(Agenda.preferredLink([URL(string:"https://example.org/issue")!], notes:"Join https://meet.google.com/abc-defg-hij")?.host == "meet.google.com")
        precondition(Agenda.preferredLink([], notes:"http://zoom.us/j/2 https://zoom.us.bad.example/") == nil)
        precondition(Agenda.preferredLink([URL(string:"https://name@meet.google.com/")!], notes:nil) == nil)
        print("PASS calendar link selection")
    }
}
