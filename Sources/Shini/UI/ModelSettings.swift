import SwiftUI
import ShiniCore

struct ModelSettings: View {
    @ObservedObject var model: Workspace
    @Binding var options: Preferences
    @State private var removing: ModelPack?
    @State private var problem = ""

    var body: some View {
        Form {
            Section("Встроенные модели · Apple Silicon") {
                Text("Файлы загружаются с Hugging Face только по кнопке. Установка сохранится даже при отмене настроек. Сохраните настройки, чтобы применить выбор движка.")
                ForEach(ModelPack.allCases) { pack in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(pack.title)
                            Text(size(pack.bytes) + (pack.available ? " · Установлено" : pack.exists ? " · Неполный комплект" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if pack.exists {
                            Button("Убрать…") { removing = pack }
                        } else {
                            Button("Скачать") { install([pack]) }
                        }
                    }
                }
                let pending = ModelPack.allCases.filter { !$0.exists }
                if pending.count > 1 {
                    Button("Скачать оставшиеся · " + size(pending.reduce(Int64(0)) { $0 + $1.bytes })) {
                        install(pending)
                    }
                }
                if let free = try? model.library.base.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity {
                    Text("Свободно на диске · " + size(Int64(free))).foregroundStyle(.secondary)
                }
                Text("Голоса обрабатываются отдельно по кнопке в транскрипции. SpeakerKit Core ML · Argmax, CC BY 4.0.")
                Link("Описание и лицензии моделей голосов", destination: URL(string: "https://huggingface.co/argmaxinc/speakerkit-coreml")!)
            }.disabled(model.busy)
            Section("Знакомые голоса") { VoiceSettings(model: model) }
            if let progress = model.progress {
                HStack {
                    ProgressView().controlSize(.small)
                    Text(progress).lineLimit(3)
                    Spacer()
                    Button("Отменить") { model.job?.cancel() }
                }
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        }
        .confirmationDialog("Переместить комплект в Корзину?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { pack in
            Button("Убрать в Корзину", role: .destructive) {
                do { try pack.trash(); problem = "" }
                catch { problem = error.localizedDescription }
            }
        } message: { pack in
            Text(pack.title + ". Записи сохранятся. Для новой обработки понадобится повторная установка.")
        }
    }

    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func install(_ packs: [ModelPack]) {
        guard !model.busy else { return }
        problem = ""
        model.progress = "Подготовка загрузки"
        model.job = Task { @MainActor in
            defer { model.progress = nil; model.job = nil }
            do {
                for pack in packs {
                    try Task.checkCancellation()
                    try await pack.install { bytes, path in
                        await MainActor.run {
                            model.progress = "\(pack.title) · проверено \(size(bytes)) из \(size(pack.bytes))\n\(path)"
                        }
                    }
                    switch pack {
                    case .speech: options.speech.offline = nil; options.speech.route = .device
                    case .summary: options.summary.route = .device
                    case .voices: break
                    }
                }
            } catch {
                problem = Task.isCancelled ? "Загрузка отменена. Готовые комплекты сохранены." : error.localizedDescription
            }
        }
    }
}
