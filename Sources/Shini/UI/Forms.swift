import SwiftUI
import ShiniCore
import AppKit

struct ProjectField: View {
    @ObservedObject var model: Workspace
    @Binding var text: String
    var body: some View {
        HStack {
            TextField("Проект · Личное", text: $text)
            if !model.meetings.isEmpty {
                Menu {
                    ForEach(Set(model.meetings.map(\.project)).sorted(), id: \.self) { name in
                        Button(name) { text = name }
                    }
                } label: { Label("Выбрать", systemImage: "folder") }
                .menuStyle(.borderlessButton).fixedSize()
            }
        }
    }
}

struct EditSheet: View {
    @ObservedObject var model: Workspace
    @State var meeting: Meeting
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Страница встречи").font(.title2.bold())
            TextField("Название", text: $meeting.title)
            ProjectField(model: model, text: $meeting.project)
                .disabled(meeting.decisions.contains { $0.review == .approved })
            if meeting.decisions.contains(where: { $0.review == .approved }) {
                Text("Проект закреплён за подтверждёнными решениями.").font(.caption).foregroundStyle(.secondary)
            }
            Text("Мои заметки").font(.headline)
            TextEditor(text: $meeting.notes).font(.body).frame(height: 160)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Отмена") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                Button("Сохранить") {
                    do {
                        try model.change(meeting.id) {
                            $0.title = meeting.title.clean
                            $0.project = meeting.project.clean
                            $0.notes = meeting.notes
                        }
                        model.sheet = nil
                    } catch { problem = error.localizedDescription }
                }.disabled(meeting.title.clean.isEmpty || meeting.project.clean.isEmpty).buttonStyle(ActionKey(primary: true)).keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width: 520).textFieldStyle(.roundedBorder)
    }
}

struct ConfirmSheet: View {
    @ObservedObject var model: Workspace
    let sheet: Sheet
    let visibleIDs: [UUID]
    @State private var compare = false
    @State private var voiceChoice: VoiceEngine?
    @State private var count = 0
    @State private var whisperTiming = true
    @State private var useNames = true
    @State private var focus = ""
    @State private var instruction = ""
    @State private var defaults = false
    @State private var reading: ReadingMode = .standard
    @State private var expanded = false
    private var isSummary: Bool {
        if case .process(_, .minutes) = sheet { return true }
        return false
    }
    @State private var summaryOverride: String?
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch sheet {
            case .remove(let m, let audioOnly):
                HStack(spacing: 12) {
                    Glyph(audioOnly ? "volume-x" : "trash-2", size: 20)
                        .foregroundStyle(.red).frame(width: 40, height: 40)
                        .background(.red.opacity(0.1), in: Circle())
                    Text(audioOnly ? "Удалить только аудио?" : "Удалить встречу?")
                        .font(.system(size: 21, weight: .bold))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(m.title).font(.headline).lineLimit(4).help(m.title)
                    Text(m.date.formatted(date: .long, time: .shortened) + "  ·  " + m.project).lineLimit(2)
                        .foregroundStyle(Paper.muted)
                    if m.hasAudio {
                        Text("Аудио · " + ByteCountFormatter.string(fromByteCount: Int64(model.library.bytes(m)), countStyle: .file))
                            .font(.callout).foregroundStyle(Paper.muted)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    .background(Paper.rail, in: RoundedRectangle(cornerRadius: 12))
                Text(audioOnly
                     ? "Аудио переместится в Корзину. Текст, итоги и метки останутся. Дослушать запись или закончить расшифровку будет нельзя."
                     : "Все файлы этой встречи переместятся в Корзину Mac. Уже отправленные копии останутся у получателей.")
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                buttons(audioOnly ? "Удалить аудио" : "В Корзину", destructive: true) {
                    try model.remove(m, audioOnly: audioOnly, visibleIDs: visibleIDs)
                    return true
                }
            case .process(let m, .voices):
                let installed = VoiceEngine.supported.filter { $0.available }
                let engine = voiceChoice ?? model.voiceEngine
                let canAlign = WhisperTiming.available && WhisperTiming.needed(for: m)
                Text("Уточнить голоса").font(.title2.bold())
                if installed.count > 1 {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Модель для этой встречи").font(.callout).foregroundStyle(Paper.muted)
                        ChoiceStrip(items: installed, selected: engine, columns: 2, title: { $0.title }) { voiceChoice = $0 }
                    }
                } else {
                    Text(engine.title + " · на этом Mac").foregroundStyle(Paper.muted)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(m.clips.contains { $0.side == .microphone } ? "Сколько собеседников, кроме вас?" : "Сколько человек слышно на записи?")
                        .font(.callout).foregroundStyle(Paper.muted)
                    ChoiceStrip(items: [0, 1, 2, 3, 4], selected: count, columns: 5,
                                title: { $0 == 0 ? "Авто" : String($0) }) { count = $0 }
                }
                if canAlign {
                    Toggle("Уточнить время русских слов через WhisperX", isOn: $whisperTiming)
                    Text("Только для фрагментов Whisper без меток. Обработка займёт больше времени.")
                        .font(.caption).foregroundStyle(Paper.muted)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if m.lines.contains(where: { $0.side == .system && $0.name != nil }) {
                        Toggle("Применить знакомые имена из этой встречи", isOn: $useNames)
                    }
                    Toggle("Участники согласны на сравнение голосов", isOn: $compare)
                    Text(compare ? "Проверьте подсказки имён в транскрипции. Чтобы запомнить голос, нажмите на подпись реплики."
                                 : "Без согласия Shini не обращается к сохранённым образцам.")
                        .font(.caption).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
                }
                Text("Ручные правки сохранятся. Спорные слова могут остаться без подписи. После обработки итоги и главы нужно создать заново.")
                    .font(.callout).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
                buttons("Уточнить голоса") {
                    guard engine.available else { throw Problem("Установите модель в разделе «Голоса».") }
                    model.process(m, .voices, compare: compare, useNames: useNames, speakerCount: count == 0 ? nil : count,
                                  voiceOverride: engine, whisperTiming: canAlign && whisperTiming)
                    return true
                }
            case .process(let m, let job):
                let speech = job == .speech
                let engine = speech ? model.prefs.speech : model.prefs.summary
                if job == .minutes {
                    Text("Подвести итоги").font(.system(size: 24, weight: .bold))
                    HStack {
                        Text(engine.route.rawValue).font(.headline)
                        Spacer()
                        if engine.route == .openAI {
                            SummaryModelMenu(current: summaryOverride ?? engine.model, saved: engine.model) { summaryOverride = $0 }
                                .frame(width: 350)
                        } else { Text(engine.caption) }
                    }
                    if m.hasBothSources {
                        HStack {
                            Text("Текст для анализа").foregroundStyle(Paper.muted)
                            Spacer()
                            ReadingPicker(mode: $reading)
                            Text("· \(reading.rows(m).count) реплик").foregroundStyle(Paper.muted)
                        }
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Что важно в этой встрече?").font(.headline)
                            TextField("Например, выпиши обещания команды и риски запуска", text: $focus, axis: .vertical)
                                .lineLimit(3...7).textFieldStyle(.plain).padding(12)
                                .background(Paper.rail, in: RoundedRectangle(cornerRadius: 10))
                                .onChange(of: focus) { _, v in focus = String(v.prefix(2000)) }
                            DisclosureGroup("Системная инструкция", isExpanded: $expanded) {
                                VStack(alignment: .leading, spacing: 9) {
                                    TextEditor(text: $instruction).font(.body).frame(height: 110).padding(7)
                                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Paper.line))
                                        .onChange(of: instruction) { _, v in instruction = String(v.prefix(3000)) }
                                    HStack {
                                        Toggle("Сохранить для следующих встреч", isOn: $defaults)
                                        Spacer()
                                        Button("Сбросить") { instruction = Minutes.editorial }
                                    }
                                    Text("Формат ответа и ссылки на реплики сохраняются.").font(.callout).foregroundStyle(.secondary)
                                }.padding(.top, 8)
                            }
                        }.padding(3)
                    }.frame(height: expanded ? min(364, (NSScreen.main?.visibleFrame.height ?? 800) - 342) : 164)
                    .onAppear {
                        instruction = model.prefs.summaryStyle?.clean.isEmpty == false ? model.prefs.summaryStyle! : Minutes.editorial
                        reading = model.reading
                        if let prior = model.pendingMinutes, prior.id == m.id, prior.route == engine.route {
                            if engine.route == .openAI { summaryOverride = prior.model }
                            focus = prior.focus; instruction = prior.instruction; reading = prior.reading
                        }
                    }
                } else {
                    Text(job.rawValue).font(.title2.bold())
                    Text(engine.caption).fontWeight(.medium)
                }
                let payload = speech ? "необработанные фрагменты обеих дорожек" : "реплики с именами, ваши инструкции и промежуточные итоги"
                switch engine.route {
                case .device:
                    if engine.offline != nil {
                        Text("Звук останется на Mac. Время реплик указано по началу фрагмента.")
                    } else {
                        Text((speech ? ModelPack.speech.title : engine.textModel?.title ?? ModelPack.summary.title) + " · обработка внутри Shini.")
                    }
                case .openAI:
                    Text("В OpenAI будут отправлены \(payload). API оплачивается отдельно от ChatGPT.")
                    if speech, let estimate = Transcriber.estimate(m.clips, engine: engine) {
                        Text(estimate).foregroundStyle(.secondary)
                    }
                case .local:
                    Text("Локальный сервер на порту \(engine.port) получит \(payload). Проверьте, что сервер работает локально.")
                }
                if speech {
                    Text("У микрофона и звонка отдельные запросы. Для моделей без меток времени будет доступно начало фрагмента.")
                } else {
                    Text("Модель и пожелания действуют один раз. Проверьте итог по репликам." + (m.overview.isEmpty ? "" : " Старое резюме заменится, решения и заметки сохранятся.")).font(.callout).foregroundStyle(.secondary)
                }
                buttons(engine.route == .openAI ? "Отправить в OpenAI" : "Обработать на Mac") {
                    if isSummary && defaults { model.prefs.summaryStyle = instruction.clean.isEmpty ? nil : instruction.clean }
                    model.process(m, job, summaryOverride: summaryOverride, instruction: instruction, focus: focus, reading: reading)
                    return true
                }
            case .export(let pages, let format):
                Text(format.rawValue).font(.title2.bold())
                Text("Встреч в файле: \(pages.count). В него войдут заметки, расшифровка с именами, метки и решения, включая черновики.")
                Text("Это незашифрованная копия без звука и ключей. Храните её в личной папке.")
                buttons("Выбрать файл…") { try model.export(pages, as: format) }
            default: EmptyView()
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        }.padding(26).frame(width: isSummary ? 660 : 490)
    }

    private func buttons(_ title: String, destructive: Bool = false,
                         run: @escaping () throws -> Bool) -> some View {
        HStack {
            Spacer()
            Button("Отмена") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
            Button(title, role: destructive ? .destructive : nil) {
                do { if try run() { model.sheet = nil } }
                catch { problem = error.localizedDescription }
            }.buttonStyle(ActionKey(danger: destructive, primary: !destructive))
        }
    }
}
