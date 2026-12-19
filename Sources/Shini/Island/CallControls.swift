import SwiftUI
import ShiniCore

struct CallControls: View {
    let island: IslandController
    @State private var naming: Line?
    @State private var person = ""
    @FocusState private var typing: Bool
    @ObservedObject var model: Workspace
    @ObservedObject var live: Live
    @ObservedObject var draft: LiveDraft
    let hint: CallHint?
    let dismiss: () -> Void

    private func endNaming() {
        naming = nil
        typing = false
        island.editingSpeaker = false
    }

    private func saveName() {
        guard let naming, !person.clean.isEmpty else { return }
        do { try draft.name(naming, as: person, in: model); endNaming() }
        catch { model.notice = error.localizedDescription }
    }

    var body: some View {
        VStack(spacing: 12) {
            if model.recording {
                if model.mode == .paused {
                    Label("На паузе", systemImage: "pause.circle").foregroundStyle(.orange)
                } else if let warning = live.value.warning {
                    Text(warning).foregroundStyle(.orange).lineLimit(2)
                } else if model.prefs.layout.showText {
                    if let line = naming {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(stamp(line.at) + "  " + line.text).lineLimit(1).font(.caption)
                            HStack {
                                TextField("Кто говорит?", text: $person).focused($typing).onSubmit(saveName)
                                Button("Готово", action: saveName).buttonStyle(SoftKey(active: true)).disabled(person.clean.isEmpty)
                                Button { endNaming() } label: { Glyph("x", size: 14) }.buttonStyle(SoftKey()).help("Отмена")
                            }
                        }.padding(.horizontal, 12).onAppear { typing = true }
                    } else if let line = draft.visible.last {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(line.participant).font(.caption.bold()).lineLimit(1)
                                Spacer()
                                if let remote = draft.visible.last(where: { $0.side == .system }) {
                                    Button {
                                        person = remote.name ?? ""
                                        naming = remote
                                        island.editingSpeaker = true
                                    } label: {
                                        HStack(spacing: 5) { Glyph("pencil", size: 12); Text("Кто говорил · " + stamp(remote.at)) }
                                    }.buttonStyle(.plain).foregroundStyle(Color.mint).font(.caption.bold())
                                }
                            }
                            Text(line.text).font(.system(size: 14, weight: .medium)).lineSpacing(2).lineLimit(2).truncationMode(.head)
                        }.padding(.horizontal, 12).frame(maxWidth: .infinity, alignment: .leading)
                    } else if draft.enabled { Text(draft.status).foregroundStyle(.secondary) }
                    else { Button("Включить реплики в Shini") { model.showWindow() }.foregroundStyle(Paper.sky) }
                }
                HStack(spacing: 10) {
                    MicControl(model: model)
                    TransportButtons(model: model)
                }
            } else if model.busy {
                Button(model.progress ?? "Открыть Shini") { model.showWindow() }.buttonStyle(SoftKey())
            } else if let page = model.finishedPage, model.prefs.layout.showResult, hint?.service == nil {
                HStack {
                    Button("Открыть встречу · " + stamp(page.duration)) { model.openResult(page) }.buttonStyle(SoftKey())
                    Button("Закрыть", systemImage: "xmark") { model.finishedID = nil }.labelStyle(.iconOnly).buttonStyle(SoftKey())
                }
            } else if let hint, model.sheet == nil {
                let allowed = CaptureAccess().ready
                Text(hint.service ?? hint.name).font(.headline).foregroundStyle(Paper.sky)
                Text((hint.browser ? "Все вкладки " + hint.name : hint.name) + (model.muteNext ? " · без микрофона" : " + микрофон независимо от звонка") + "\nНачинайте запись с согласия участников.")
                    .multilineTextAlignment(.center).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    if hint.service != nil { Button("Позже", action: dismiss).buttonStyle(SoftKey()) }
                    Button(allowed ? "Начать запись" : "Проверить доступ", systemImage: allowed ? "record.circle" : "lock.open") {
                        if allowed { model.recordHint(hint) } else { model.requestStart() }
                    }.buttonStyle(SoftKey(stop: true))
                    Button("Выбрать источник", systemImage: "slider.horizontal.3") { model.requestStart() }
                        .labelStyle(.iconOnly).buttonStyle(SoftKey()).help("Источник и микрофон")
                }
            } else {
                Button("Начать запись", systemImage: "record.circle") { model.requestStart() }
                    .buttonStyle(SoftKey(stop: true)).disabled(model.sheet != nil)
            }
        }.buttonStyle(.plain).padding(.horizontal, 18)
        .onDisappear { endNaming() }
        .onChange(of: model.recordingID) { _, _ in endNaming() }
        .onExitCommand { endNaming() }
    }
}

struct CloudConsent: View {
    @ObservedObject var model: Workspace
    @ObservedObject var draft: LiveDraft
    var body: some View {
        VStack(spacing: 5) {
            Text("GPT Transcribe · до ≈ $0.54/ч за две дорожки. Отправим записанный звук с начала встречи, включая последние фрагменты после «Стоп».")
                .font(.caption).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let warning = draft.cloudWarning {
                Text(warning).font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
            Button("Отправлять звук в OpenAI") { draft.authorizeCloud(model) }
                .buttonStyle(.borderedProminent).tint(Paper.key).disabled(model.mode != .running)
        }
    }
}
