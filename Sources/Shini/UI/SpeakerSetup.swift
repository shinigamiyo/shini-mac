#if !SHINI_LITE || SHINI_VOICES
import SwiftUI
import ShiniCore

extension Workspace {
    func installSpeakers(_ pack: VoiceEngine) {
        guard !busy, !pack.exists else { return }
        let token = UUID()
        voiceDownload = token
        voiceError = ""
        voiceBytes = 0
        progress = "Скачивание " + pack.title
        job = Task { @MainActor in
            defer { voiceDownload = nil; progress = nil; job = nil }
            do {
                try await pack.install { bytes, _ in
                    await MainActor.run {
                        guard self.voiceDownload == token else { return }
                        self.voiceBytes = max(self.voiceBytes, min(bytes, pack.bytes))
                    }
                }
                guard pack.available else { throw Problem("Не удалось проверить установку.") }
                if !voiceEngine.available { voiceEngine = pack }
                documentRevision = UUID()
            } catch {
                voiceError = Task.isCancelled ? "Загрузка отменена." : error.localizedDescription
            }
        }
    }
}

struct SpeakerSetup: View {
    @ObservedObject var model: Workspace
    var meeting: Meeting? = nil
    @State private var remove = false
    @State private var choice: VoiceEngine?
    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var body: some View {
        let pack = choice ?? model.voiceEngine
        let ready = pack.available
        let loading = model.voiceDownload != nil
        let partial = !ready && pack.exists
        VStack(alignment: .leading, spacing: 10) {
            if VoiceEngine.supported.count > 1 {
                ChoiceStrip(items: VoiceEngine.supported, selected: pack, columns: 2, title: { $0.title }) {
                    choice = $0
                    model.voiceError = ""
                }.disabled(model.busy)
            }
            HStack(spacing: 8) {
                Glyph("audio-lines", size: 17)
                Text(pack.title + (pack == model.voiceEngine && ready ? " · выбрано" : "")).font(.headline)
                Spacer()
                if ready { Glyph("check", size: 14).foregroundStyle(.green) }
                Text(ready ? size(pack.bytes) : loading ? "Загрузка" : partial ? "Неполный комплект" : "Не установлено")
                    .font(.callout).foregroundStyle(Paper.muted)
            }
            if ready, let meeting {
                Text(meeting.lines.contains { $0.voice != nil }
                     ? "Нажмите на имя собеседника, чтобы исправить его во всей встрече или в одной реплике."
                     : "Shini отметит, кто говорил в звонке. Имена можно добавить после обработки на Mac.")
            } else {
                Text(pack == .fluid
                     ? "FluidAudio использует pyannote Community-1 на Mac. Попробуйте его, если Shini путает похожие голоса."
                     : "SpeakerKit учитывает перебивания. Если два человека говорят одновременно, спорные слова остаются без подписи.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Только на этом Mac · без отправки аудио и оплаты API").font(.callout).foregroundStyle(Paper.muted)
            }
            if ready && pack != model.voiceEngine {
                Button("Использовать " + pack.title) {
                    model.voiceEngine = pack
                }.buttonStyle(ActionKey(primary: true)).disabled(model.busy)
            }
            if !model.voiceError.isEmpty { Text(model.voiceError).foregroundStyle(.orange).textSelection(.enabled) }
            if loading {
                ProgressView(value: Double(model.voiceBytes), total: Double(pack.bytes))
                HStack {
                    Text(model.voiceBytes == pack.bytes ? "Проверка файлов…" : size(model.voiceBytes) + " из " + size(pack.bytes)).monospacedDigit()
                    Spacer()
                    Button("Отменить загрузку") { model.job?.cancel() }.buttonStyle(ActionKey())
                }
            } else if ready, let meeting, pack == model.voiceEngine {
                Button(meeting.lines.contains { $0.voice != nil } ? "Разделить повторно…" : "Разделить голоса…") {
                    model.sheet = .process(meeting, .voices)
                }.buttonStyle(ActionKey()).disabled(model.busy)
            } else if ready || partial {
                if partial { Text("Уберите неполный комплект, затем скачайте модель заново.") }
                if ready { Text("В меню встречи выберите «Голоса и текст» → «Уточнить голоса…». Нужна запись звонка до трёх часов с временными метками реплик.") }
                Button("Убрать модель · " + size(pack.bytes) + "…") { remove = true }
                    .buttonStyle(ActionKey()).disabled(model.busy)
            } else {
                Button {
                    model.installSpeakers(pack)
                } label: {
                    HStack {
                        Glyph("arrow-down-to-line", size: 15)
                        Text((model.voiceError.isEmpty ? "Скачать " + pack.title : "Повторить загрузку") + " · " + size(pack.bytes))
                    }
                }.buttonStyle(ActionKey(primary: true)).disabled(model.busy)
                Text(model.voiceEngine.available
                     ? "Разовая загрузка с Hugging Face. Основная модель сохранится."
                     : "После загрузки с Hugging Face эта модель станет основной.")
                    .font(.caption).foregroundStyle(Paper.muted)
            }
        }.lineSpacing(2).padding(14).background(Paper.rail, in: RoundedRectangle(cornerRadius: 14))
        .confirmationDialog("Переместить " + pack.title + " в Корзину?", isPresented: $remove) {
            Button("Убрать модель", role: .destructive) {
                guard !model.busy else { return }
                do {
                    try pack.trash()
                    if model.voiceEngine == pack, let remaining = VoiceEngine.supported.first(where: { $0.available }) {
                        model.voiceEngine = remaining
                    }
                    model.documentRevision = UUID()
                    model.voiceError = ""
                }
                catch { model.voiceError = error.localizedDescription }
            }
        } message: {
            if model.voiceEngine == pack, let remaining = VoiceEngine.supported.first(where: { $0 != pack && $0.available }) {
                Text("Основной моделью станет " + remaining.title + ". Записи, текст и профили голосов сохранятся.")
            } else {
                Text("Записи, текст и профили голосов сохранятся.")
            }
        }
    }
}
#endif
