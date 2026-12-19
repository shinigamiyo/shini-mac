import SwiftUI
import ShiniCore

extension ProcessingStep {
    var title: String {
        switch self {
        case .speech: return "Расшифровать"
        case .resumeSpeech: return "Продолжить расшифровку"
        case .minutes: return "Подвести итоги"
        }
    }

    var job: Job {
        switch self {
        case .speech, .resumeSpeech: return .speech
        case .minutes: return .minutes
        }
    }
}

/// One primary action for the current stage. All model calls still pass through ConfirmSheet.
struct MeetingActions: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting

    var body: some View {
        if let step = meeting.nextProcessingStep, model.progress == nil {
            let engine = step.job == .speech ? model.prefs.speech : model.prefs.summary
            VStack(alignment: .leading, spacing: 9) {
                if step.job == .speech {
                    if !meeting.lines.isEmpty {
                        let seconds = meeting.clips.filter { $0.engine == nil }.reduce(0.0) { $0 + $1.seconds }
                        Text("Текст доступен. Осталось \(stamp(seconds)) аудио по дорожкам.").foregroundStyle(Paper.muted)
                    }
                }
                HStack(spacing: 10) {
                    if engine.route == .device, let choice = engine.offline, !choice.ready || !LocalRecognizer.available {
                        Button("Выбрать модель") { model.sheet = .settings }.buttonStyle(ActionKey(primary: true))
                        Text("Локальная модель недоступна.").foregroundStyle(Paper.muted)
                    } else if engine.route == .device && engine.offline == nil && !(step.job == .speech ? ModelPack.speech.available : engine.textAvailable) {
                        Button("Установить модель") { model.sheet = step.job == .speech ? .downloads : .summarySettings }.buttonStyle(ActionKey(primary: true))
                    } else if engine.model.isEmpty {
                        Button("Выбрать модель") { model.sheet = step.job == .speech ? .settings : .summarySettings }.buttonStyle(ActionKey(primary: true))
                        Text("Выберите, где обработать \(step.job == .speech ? "звук" : "текст").").font(.callout)
                    } else {
                        Button(step.job == .minutes && model.pendingMinutes?.id == meeting.id ? "Повторить анализ" : step.title, systemImage: step.job == .speech ? "text.quote" : "sparkles") {
                            model.sheet = .process(meeting, step.job)
                        }.buttonStyle(RecordingKey()).fixedSize()
                        Text(engine.caption).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
                .controlSize(.large).disabled(model.busy)
            }
        }
    }
}
