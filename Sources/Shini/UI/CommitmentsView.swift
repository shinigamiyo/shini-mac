import SwiftUI
import ShiniCore

struct CommitmentsView: View {
    @ObservedObject var model: Workspace
    @State private var completed = false
    @State private var expanded = Set<UUID>()
    @State private var problem = ""

    var body: some View {
        let ledger = model.ledger
        let pages = Dictionary(uniqueKeysWithValues: model.meetings.map { ($0.id, $0) })
        let all = ledger.records.filter { entry in
            guard let page = pages[entry.meeting] else { return false }
            return page.mine(entry.decision) && !ledger.blocked(entry.decision, in: page)
                && page.lines.contains { $0.id == entry.decision.evidence }
        }
        let done = all.filter { pages[$0.meeting]?.finished?.contains($0.id) == true }
        let rows = completed ? done : all.filter { pages[$0.meeting]?.finished?.contains($0.id) != true }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Мои обещания", systemImage: "checklist").font(.title2.bold())
                Spacer()
                Button("Готово") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
            }
            Picker("Показывать", selection: $completed) {
                Text("В работе · \(all.count - done.count)").tag(false)
                Text("Выполнено · \(done.count)").tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            if model.skipped > 0 {
                Text("Журнал неполный. Актуальность обещаний проверить нельзя.").foregroundStyle(.orange)
            } else if rows.isEmpty && !all.isEmpty {
                ContentUnavailableView(completed ? "Завершённых обещаний пока нет" : "Все обещания выполнены",
                                       systemImage: completed ? "checklist" : "checkmark.circle.fill")
            } else if rows.isEmpty {
                ContentUnavailableView("Список пуст", systemImage: "checkmark.circle",
                    description: Text("Откройте «В проект» и отметьте подтверждённое решение как своё. Пока есть правки по теме, обещание скрыто."))
            } else {
                List(rows) { entry in
                    if let page = pages[entry.meeting],
                       let line = page.lines.first(where: { $0.id == entry.decision.evidence }) {
                        HStack(alignment: .top, spacing: 12) {
                            Toggle(entry.decision.action, isOn: Binding(get: {
                                page.finished?.contains(entry.id) == true
                            }, set: { value in
                                do {
                                    try model.change(entry.meeting) { meeting in
                                        if (meeting.finished?.contains(entry.id) == true) != value {
                                            meeting.toggleCompletion(entry.id)
                                        }
                                    }
                                    problem = ""
                                } catch { problem = error.localizedDescription }
                            })).toggleStyle(.checkbox).labelsHidden().controlSize(.large)
                                .help(completed ? "Вернуть в работу" : "Отметить выполненным")
                            VStack(alignment: .leading, spacing: 6) {
                                Text(entry.project + " · " + (entry.decision.due.clean.isEmpty ? "Без срока" : entry.decision.due))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(entry.decision.action).font(.headline).strikethrough(completed)
                                let shown = expanded.contains(entry.id)
                                Button(shown ? "Скрыть реплику" : "Показать реплику",
                                       systemImage: shown ? "chevron.up" : "chevron.down") {
                                    if shown { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                                }.buttonStyle(.link).font(.callout)
                                if shown {
                                    Text(line.plainText).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                                Button(page.title) { model.selected = page.id; model.sheet = nil }.buttonStyle(.link)
                            }
                        }.padding(.vertical, 7)
                    }
                }.listStyle(.plain)
            }
            Text("Отметки видны только на этом Mac. Задачи в других сервисах не меняются.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(24).frame(width: 580, height: 480)
    }
}
