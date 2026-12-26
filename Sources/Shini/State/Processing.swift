import AppKit
import ShiniCore
import UniformTypeIdentifiers

extension Workspace {
    func continueLocalReview(_ id: UUID) {
        guard UserDefaults.standard.bool(forKey: "autoLocalReview"), !busy,
              finishedID == id, sheet == nil, let page = finishedPage, page.phase == .saved,
              page.warnings.isEmpty, prefs.speech.route == .device, prefs.speech.offline?.ready == true,
              prefs.summary.route == .device, prefs.summary.textModel?.ready == true,
              let next = page.nextProcessingStep else { return }
        switch next {
        case .speech, .resumeSpeech: process(page, .speech, continueLocally: true)
        case .minutes: process(page, .minutes)
        }
    }

    func process(_ m: Meeting, _ operation: Job, compare: Bool = false, useNames: Bool = false, speakerCount: Int? = nil, voiceOverride: VoiceEngine? = nil, whisperTiming: Bool = false, summaryOverride: String? = nil, instruction: String? = nil, focus: String = "", reading: ReadingMode = .standard, continueLocally: Bool = false) {
        guard !busy else { return }
        let selectedEngine = voiceOverride ?? voiceEngine
        let options = prefs.forSummary(override: operation == .minutes ? summaryOverride : nil)
        notice = nil
        progress = operation.rawValue
        let start = Date()
        if operation == .minutes { analysis = AnalysisState(start: start, model: options.summary.caption) }
        job = Task {
            defer { progress = nil; analysis = nil; job = nil }
            do {
                switch operation {
                case .speech:
                    let glossary = try Glossary(options.terms ?? [])
                    var local: LocalRecognizer?
                    if options.speech.route == .device, let choice = options.speech.offline {
                        progress = "Проверяем " + choice.title
                        local = try await LocalRecognizer(choice, language: options.language)
                    }
                    #if !SHINI_LITE
                    var device: DeviceSpeech?
                    if options.speech.route == .device && local == nil {
                        progress = "Открываем Whisper"
                        device = try await DeviceSpeech()
                    }
                    #endif
                    let pending = m.clips.filter { $0.engine == nil }
                    var batch = ArraySlice<[Line]>()
                    for (i, clip) in pending.enumerated() {
                        try Task.checkCancellation()
                        progress = "Расшифровка · \(i + 1) из \(pending.count) · \(clip.side.rawValue)"
                        var lines: [Line]
                        if let local {
                            if batch.isEmpty {
                                let group = pending[i...].prefix(clip.seconds <= 20 ? 4 : 1)
                                batch = try await SpeechAudio.batch(Array(group), in: m, folder: library.audio(m.id), recognizer: local)[...]
                            }
                            lines = batch.removeFirst()
                        } else {
                            #if !SHINI_LITE
                            if let device {
                                let audio = try await SpeechAudio.prepare(clip, in: m, folder: library.audio(m.id))
                                defer { withExtendedLifetime(audio) {} }
                                lines = try await device.transcribe(clip, at: audio.url, language: options.language)
                            } else {
                                lines = try await SpeechAudio.recognize(clip, in: m, folder: library.audio(m.id), using: options)
                            }
                            #else
                            lines = try await SpeechAudio.recognize(clip, in: m, folder: library.audio(m.id), using: options)
                            #endif
                        }
                        try Task.checkCancellation()
                        for index in lines.indices { lines[index].normalize(using: glossary) }
                        try change(m.id) { try $0.apply(lines, to: clip, engine: options.speech.caption) }
                    }
                    if meetings.first(where: { $0.id == m.id })?.lines.isEmpty == true {
                        notice = "Модель не нашла речи. Проверьте звук в записи."
                    }
                case .voices:
                    #if SHINI_LITE && !SHINI_VOICES
                    throw Problem("Разделение голосов доступно в полной сборке.")
                    #else
                    let profiles = compare ? try VoiceProfile.all() : []
                    var input = m
                    let clips = m.timingCandidates
                    if !clips.isEmpty, LocalRecognizer.available, SpeechModel.parakeet.ready {
                        let recognizer = try await LocalRecognizer(.parakeet, language: options.language)
                        for i in stride(from: 0, to: clips.count, by: 4) {
                            try Task.checkCancellation()
                            progress = "Уточняем время слов · \(i + 1) из \(clips.count)"
                            let group = clips[i...].prefix(4)
                            let rows = try await recognizer.transcribe(group.map { ($0, library.file(m.id, $0)) })
                            for (clip, result) in zip(group, rows) { input.recoverTiming(result, for: clip) }
                        }
                    }
                    progress = (whisperTiming ? "Уточняем время слов и голоса · WhisperX + " : "Определяем голоса · ") + selectedEngine.title
                    let analysis = try await VoiceLabels.assign(input, library: library, compare: compare,
                                                                engine: selectedEngine, count: speakerCount, whisper: whisperTiming)
                    let labels = analysis.labels
                    try Task.checkCancellation()
                    try change(m.id) { page in
                        page.lines = analysis.lines
                        if useNames { page.nameAnchoredVoices(includeExisting: true) }
                        page.overview = ""
                        page.chapters = nil
                    }
                    if selected == m.id {
                        sampleEngine = selectedEngine
                        samples = analysis.samples
                        hints = VoiceProfile.suggestions(for: analysis.samples, from: profiles, engine: selectedEngine)
                    }
                    let timed = whisperTiming ? (analysis.alignedWordCount == 0
                        ? " WhisperX сохранил прежние метки."
                        : " WhisperX уточнил время слов (\(analysis.alignedWordCount)).") : ""
                    let mixed = analysis.lines.filter { $0.mixedVoices == true }.count
                    let check = mixed > 0 ? " Проверьте пересечения голосов (\(mixed))." : ""
                    notice = "\(selectedEngine.title) · размечено \(labels.count) репл." + timed + check + " Обновите итоги."
                    #endif
                case .minutes:
                    let directive = (instruction ?? options.summaryStyle ?? Minutes.editorial).clean
                    let style = (directive.isEmpty ? Minutes.editorial : directive) + (focus.clean.isEmpty ? "" : "\nДля этой встречи особо важно:\n" + focus.clean)
                    let cache = pendingMinutes.flatMap { $0.id == m.id ? $0.cache : nil } ?? MinutesCache()
                    pendingMinutes = (m.id, cache, options.summary.model, directive, focus, reading, options.summary.route)
                    let minutes = try await Minutes.generate(lines: reading.rows(m), engine: options.summary, style: style, cache: cache) { done, total, groups in
                        await MainActor.run {
                            let state = AnalysisState(start: start, model: options.summary.caption, done: done, total: total, groups: groups)
                            self.analysis = state
                            self.progress = state.title
                        }
                    }
                    try Task.checkCancellation()
                    try change(m.id) { meeting in
                        meeting.applyMinutes(minutes)
                    }
                    pendingMinutes = nil
                    if minutes.rejected > 0 {
                        notice = "Пропущено предложений без корректной ссылки или текста: \(minutes.rejected)."
                    }
                }
                if continueLocally && operation == .speech && !Task.isCancelled {
                    // Start after defer clears the current job. No network route or download.
                    Task { @MainActor in self.continueLocalReview(m.id) }
                }
            } catch {
                if operation == .minutes {
                    let stage = analysis.map { $0.done > 0 ? " Готово шагов: \($0.done) из \($0.total)." : "" } ?? ""
                    notice = (Task.isCancelled ? "Анализ остановлен." : error.localizedDescription) + stage
                        + " Текст сохранён. До закрытия Shini повтор с теми же настройками использует готовые части."
                        + (options.summary.route == .openAI ? " Незавершённый запрос может быть оплачен повторно." : "")
                } else {
                    notice = Task.isCancelled ? "Обработка остановлена. Готовые части сохранены." : error.localizedDescription
                }
            }
        }
    }

    func export(_ pages: [Meeting], as format: Format) throws -> Bool {
        guard let m = pages.first else { return false }
        let bytes: Data
        let suffix: String
        switch format {
        case .markdown:
            bytes = Export.markdown(m, ledger: ledger, reading: selected == m.id ? reading : .standard)
            suffix = "md"
        case .json:
            bytes = try Export.archive(pages, ledger: ledger, reviewComplete: skipped == 0)
            suffix = "shini.json"
        case .web:
            var resource = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web")
            #if SWIFT_PACKAGE
            resource = resource ?? Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "Web")
            #endif
            guard let url = resource else {
                throw Problem("Шаблон кабинета отсутствует в приложении.")
            }
            let template = try String(contentsOf: url, encoding: .utf8)
            let base64 = try Export.archive(pages, ledger: ledger, reviewComplete: skipped == 0).base64EncodedString()
            bytes = Data(template.replacingOccurrences(of: "__SHINI_ARCHIVE__", with: base64).utf8)
            suffix = "private.html"
        }
        return try savePanel(bytes, name: "Shini-" + (pages.count == 1 ? m.title : "Архив") + "." + suffix)
    }

    func savePanel(_ data: Data, name: String) throws -> Bool {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-")
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        try data.write(to: url, options: .atomic)
        return true
    }

    func handOff(_ packet: Packet, data: Data, endpoint: URL?) async throws -> Bool {
        guard !busy, skipped == 0, let m = meetings.first(where: { $0.id == packet.meeting }),
              let d = m.decisions.first(where: { $0.id == packet.id }),
              !ledger.blocked(d, in: m) else { throw Problem("Версия изменилась или появились правки.") }
        progress = "Передача решения"
        defer { progress = nil }
        let receipt: Receipt
        if let endpoint {
            do { receipt = try await Handoff.deliver(packet, to: endpoint, bytes: data) }
            catch {
                throw Problem("Приём не подтверждён. Перед повтором проверьте адресата. " + error.localizedDescription)
            }
        } else {
            guard try savePanel(data, name: "Shini-\(packet.id.uuidString).packet.json") else { return false }
            receipt = packet.receipt(channel: "Сохранён файл")
        }
        do { try change(m.id) { $0.receipts.append(receipt) } }
        catch { notice = "Пакет передан, но запись об этом не сохранилась. Не повторяйте отправку автоматически." }
        return true
    }
}

extension Workspace {
    func startImport(_ url: URL, title: String, project: String, date: Date) {
        guard !busy else { return }
        progress = "Импорт записи"
        notice = nil
        job = Task {
            defer { job = nil; progress = nil }
            do {
                let page = try await library.importMedia(url, title: title, project: project, date: date) { i, n in
                    await MainActor.run { self.progress = "Извлекаем звук · \(i) из \(n)" }
                }
                meetings.append(page)
                meetings.sort { $0.date > $1.date }
                showMeeting(page.id)
            } catch {
                notice = Task.isCancelled ? "Импорт отменён. Оригинал сохранён." : error.localizedDescription
            }
        }
    }
}
