import SwiftUI
import ShiniCore

struct UpdatesSheet: View {
    @ObservedObject var model: Workspace

    var body: some View {
        let updates = model.ledger.pendingUpdates(in: model.meetings)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Кому передать изменения").font(.title2.bold())
                Spacer()
                Button("Закрыть") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
            }
            Text("Здесь видны получатели, для которых вы готовили прошлые версии. Сохранение файла не подтверждает доставку. Проверяйте адрес перед отправкой.")
                .foregroundStyle(.secondary)
            if updates.isEmpty {
                ContentUnavailableView("Нет обновлений", systemImage: "checkmark.circle",
                    description: Text("При замене решения здесь появятся адресаты прежней версии."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(updates) { item in
                            let old = item.previouslyShared.decision
                            let active = item.current.decision
                            Divider()
                            HStack {
                                Text(item.recipient).font(.headline)
                                Spacer()
                                Text(item.channel).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(item.current.project + "   /   " + active.topic).fontWeight(.medium)
                            Text(description(old)).strikethrough().foregroundStyle(.secondary)
                            Text(description(active)).foregroundStyle(Paper.ink)
                            if let meeting = model.meetings.first(where: { $0.id == item.current.meeting }) {
                                HStack {
                                    Button("Открыть встречу") { model.selected = meeting.id; model.sheet = nil }
                                    Spacer()
                                    if item.held { Text("Есть черновик").foregroundStyle(.orange) }
                                    Button("Проверить пакет…") {
                                        model.sheet = .send(meeting, active, item.recipient)
                                    }.buttonStyle(ActionKey(primary: true)).disabled(item.held || model.skipped > 0)
                                }
                            }
                        }
                    }
                }
            }
        }.padding(24).frame(width: 560, height: 486)
    }

    private func description(_ d: Decision) -> String {
        [d.action, d.owner, d.due].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
}
