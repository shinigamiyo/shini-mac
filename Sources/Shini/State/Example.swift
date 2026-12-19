import Foundation
import ShiniCore

extension Workspace {
    /// Only created by the explicit button in an empty library. No model or audio.
    func addExample() {
        guard meetings.isEmpty, !busy else { return }
        var page = Meeting(title: "Запуск кабинета", project: "Демо", source: "Вымышленная встреча")
        page.phase = .textOnly
        page.duration = 327
        let track = UUID()
        func reply(_ seconds: Double, _ speaker: String, _ text: String) -> Line {
            var line = Line(clip: track, side: speaker == "Я" ? .microphone : .system, at: seconds, text: text)
            line.name = speaker
            return line
        }
        let people = reply(72, "Я", "До четверга я соберу список первых двадцати клиентов и передам Анне.")
        let launch = reply(162, "Анна", "Договорились, в пятницу открываем кабинет для первой группы без оплаты.")
        let followUp = reply(293, "Марк", "Я уточню у банка сроки проверки и напишу в чат.")
        page.lines = [
            reply(0, "Анна", "Мы успеваем открыть кабинет на этой неделе?"),
            reply(18, "Марк", "С кабинетом всё готово. Банк ещё проверяет приём платежей."),
            people,
            reply(114, "Я", "Давайте дадим первой группе посмотреть личные данные и документы."),
            launch,
            reply(212, "Я", "А когда сможем подключить оплату?"),
            followUp,
            reply(316, "Анна", "Хорошо. Пока клиентам конкретную дату не обещаем.")
        ]
        page.overview = "В пятницу откроем личный кабинет для первых 20 клиентов. Они смогут проверить свои данные и документы. Оплату подключим после проверки банка, дата пока неизвестна."
        page.notes = "Это вымышленный пример без аудио. Нажмите на время у реплики или откройте «В проект», чтобы проверить задачу Марка."
        page.flags = [Flag(at: people.at, label: "Задача · Первая группа"), Flag(at: launch.at, label: "Решение · Запуск без оплаты")]
        do {
            let proposals = [
                Decision(topic: "Первая группа", action: "Передать Анне список первых 20 клиентов", owner: "Я", due: "До четверга", evidence: people.id),
                Decision(topic: "Запуск", action: "Открыть кабинет первой группе без оплаты", owner: "Анна", due: "В пятницу", evidence: launch.id)
            ]
            for item in proposals {
                let approved = try Ledger([page]).approve(item, in: page, replacing: nil)
                page.decisions.append(approved)
            }
            page.decisions.append(Decision(topic: "Платежи", action: "Уточнить у банка сроки проверки", owner: "Марк", evidence: followUp.id))
            try library.prepare(page.id)
            try library.save(page)
            meetings = [page]
            selected = page.id
        } catch { notice = error.localizedDescription }
    }
}
