import AppKit
import ShiniCore
import SwiftUI

struct CopyMeetingText: View {
    let title: String
    var iconOnly = false
    let content: () -> String
    @State private var copied = false
    @State private var failed = false

    var body: some View {
        Button(action: copy) {
            let label = Label { Text(copied ? "Скопировано" : title) } icon: { Glyph(copied ? "check" : "copy", size: 15) }
            if iconOnly { label.labelStyle(.iconOnly) } else { label }
        }
        .help(title)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
        .alert("Не удалось скопировать текст", isPresented: $failed) {
            Button("Закрыть", role: .cancel) {}
        } message: {
            Text("Проверьте, что текст доступен, и попробуйте ещё раз.")
        }
    }

    private func copy() {
        let value = content()
        guard !value.isEmpty else { copied = false; failed = true; return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        copied = pasteboard.setString(value, forType: .string)
        failed = !copied
    }
}

struct AgentBriefSheet: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    @State private var goal = AgentBrief.Goal.plan
    @State private var selected: Set<UUID>
    @Environment(\.dismiss) private var dismiss

    init(model: Workspace, meeting: Meeting) {
        self.model = model
        self.meeting = meeting
        let brief = AgentBrief(meeting, ledger: model.ledger, reviewComplete: model.skipped == 0)
        _selected = State(initialValue: Set(brief.entries.map(\.id)))
    }

    private var current: AgentBrief? {
        guard !model.busy, let latest = model.meetings.first(where: { $0.id == meeting.id }) else { return nil }
        return AgentBrief(latest, ledger: model.ledger, reviewComplete: model.skipped == 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Для агента").font(.title2.bold())
            if let brief = current, !brief.entries.isEmpty {
                Picker("Что подготовить", selection: $goal) {
                    ForEach(AgentBrief.Goal.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                if brief.entries.count > 1 {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(brief.entries) { entry in
                                Toggle(entry.topic, isOn: includes(entry.id))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 105)
                }
                if selected.count == 1, let d = meeting.decisions.first(where: { selected.contains($0.id) }) {
                    Text([d.topic, d.owner, d.due].filter { !$0.isEmpty }.joined(separator: " · ")).font(.headline)
                }
                Text("Решений с цитатой · \(selected.count) из \(meeting.decisions.count). Без черновиков, заметок и автоотправки.")
                    .foregroundStyle(.secondary)
                let preview = brief.text(for: goal, selecting: selected)
                ScrollView {
                    Text(preview.isEmpty ? "Выберите хотя бы одно решение." : preview)
                        .textSelection(.enabled).lineSpacing(3)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                }.frame(height: 220)
                    .background(Paper.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
                    .id(preview)
                HStack {
                    Spacer()
                    closeButton
                    CopyMeetingText(title: "Скопировать текст") {
                        guard current?.text(for: goal, selecting: selected) == preview else { return "" }
                        return preview
                    }
                    .id(preview)
                    .buttonStyle(ActionKey(primary: true))
                    .disabled(preview.isEmpty)
                }
            } else {
                Text(model.skipped > 0
                     ? "Часть архива недоступна. Перед копированием восстановите журнал решений."
                     : "Нет действующих подтверждённых решений с цитатой. Проверьте раздел «В проект». Черновики и заменённые версии в задание не входят.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); closeButton }
            }
        }.padding(24).frame(width: 520)
    }

    private var closeButton: some View {
        Button("Закрыть") { dismiss() }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
    }

    private func includes(_ id: UUID) -> Binding<Bool> {
        Binding(get: { selected.contains(id) }, set: { enabled in
            if enabled { selected.insert(id) } else { selected.remove(id) }
        })
    }
}
