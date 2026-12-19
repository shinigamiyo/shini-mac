import SwiftUI
import ShiniCore

/// Same catalog in the compact chat picker and in summary preferences.
struct TextCatalog: View {
    @ObservedObject var model: Workspace
    let engine: Engine
    let compact: Bool
    let select: (Engine) -> Void
    var choices = TextModel.allCases
    @State private var running: TextModel?
    @State private var checking = false
    @State private var fraction = 0.0
    @State private var error = ""
    @State private var removing: TextModel?
    @State private var revision = 0

    private var blocked: Bool { model.busy || model.conversation.running != nil }
    private func size(_ bytes: Int64) -> String {
        (Double(bytes) / 1e9).formatted(.number.locale(Locale(identifier: "ru_RU")).precision(.fractionLength(2))) + " ГБ"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !compact {
            HStack(spacing: 7) {
                Glyph("cpu", size: 15).foregroundStyle(Paper.ink)
                Text("На этом Mac").font(.headline)
                Spacer()
                Text("Без API").font(.caption.weight(.medium)).foregroundStyle(Paper.muted)
            }
            }
            VStack(spacing: 0) {
                ForEach(choices) { choice in
                    if choice != choices.first { Divider().padding(.horizontal, 12) }
                    row(choice)
                }
            }.id(revision)
                .background(Paper.rail, in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Paper.line))
            if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Text(compact ? "Загрузка с Hugging Face один раз. После проверки модель станет активной в чате." :
                    "Загрузите модель с Hugging Face один раз. Текст обрабатывается на Mac. Нажмите «Сохранить», чтобы применить выбор для итогов.")
                .font(.caption).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog("Переместить модель в Корзину?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { choice in
            Button("Убрать в Корзину", role: .destructive) {
                guard !blocked else { return }
                do { try choice.trash(); revision += 1; error = "" }
                catch let issue { error = issue.localizedDescription }
            }
        } message: { choice in
            Text(choice.title + ". Встречи и история останутся на Mac. Для новых запросов выберите другую модель или скачайте эту повторно.")
        }
    }

    private func row(_ choice: TextModel) -> some View {
        let installed = choice.ready
        let broken = choice.exists && !installed
        let active = installed && engine.route == .device && engine.textModel == choice
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(choice.title).font(.system(size: 14, weight: .semibold))
                        if choice == .recommended && !compact {
                            Text("Рекомендуем").font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Paper.ink).padding(.horizontal, 6).padding(.vertical, 3)
                                .background(Paper.selected, in: Capsule())
                        }
                    }
                    Text(size(choice.bytes) + (broken ? " · Неполная загрузка" : installed ? " · На диске" : ""))
                        .font(.caption.monospacedDigit()).foregroundStyle(Paper.muted)
                    if !compact { Text(choice.detail).font(.callout).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                if running == choice {
                    Button("Отменить") { model.job?.cancel() }.buttonStyle(ActionKey())
                } else {
                    if active {
                        Label("Выбрана", systemImage: "checkmark.circle.fill").foregroundStyle(Paper.ink).font(.callout)
                    } else if !broken {
                        Button(installed ? "Выбрать" : "Скачать") { activate(choice) }
                            .buttonStyle(ActionKey(primary: installed || choice == .recommended)).disabled(blocked)
                            .accessibilityLabel((installed ? "Выбрать " : "Скачать ") + choice.title)
                    }
                    if choice.exists {
                        Button { removing = choice } label: { Glyph("trash-2", size: 15).frame(width: 23, height: 28) }
                            .buttonStyle(RowStyle()).disabled(blocked).help("Убрать модель с Mac")
                            .accessibilityLabel("Убрать " + choice.title)
                    }
                }
            }
            if running == choice {
                if checking { HStack { ProgressView().controlSize(.small); Text("Проверяю модель…") } }
                else {
                    HStack { ProgressView(value: fraction); Text(fraction.formatted(.percent)).monospacedDigit() }
                }
            }
        }.padding(12)
    }

    private func activate(_ item: TextModel) {
        guard !blocked else { return }
        let download = !item.ready
        if !error.isEmpty && model.notice == error { model.notice = nil }
        error = ""
        fraction = 0
        checking = !download
        running = item
        model.progress = item.title
        model.job = Task { @MainActor in
            defer { running = nil; model.job = nil; model.progress = nil; revision += 1 }
            do {
                if download {
                    try await item.install { bytes, _ in
                        await MainActor.run {
                            guard running == item, !checking else { return }
                            fraction = max(fraction, min(1, Double(bytes) / Double(item.bytes)))
                            model.progress = "Загрузка \(item.title) · \(fraction.formatted(.percent))"
                        }
                    }
                }
                checking = true
                model.progress = "Проверка " + item.title
                try await item.check()
                try Task.checkCancellation()
                var selected = engine
                selected.selectText(item)
                select(selected)
            } catch let issue {
                if !Task.isCancelled {
                    error = issue.localizedDescription
                    if compact { model.notice = error }
                }
            }
        }
    }
}
