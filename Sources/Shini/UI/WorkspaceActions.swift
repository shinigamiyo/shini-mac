import SwiftUI
import ShiniCore

extension Workspace {
    /// Resolve every ID against the live library. Destructive actions, model
    /// processing and external handoffs only open their existing review sheets.
    func workspaceAction(_ action: String, _ value: String) {
        guard mode == .idle, sheet == nil else { return }
        if action == "select", let id = UUID(uuidString: value), meetings.contains(where: { $0.id == id }) {
            selected = id
            return
        }
        if action == "pause" { playback.stop(); return }
        if action == "cancelJob" { job?.cancel(); return }
        if action == "dismissNotice" { notice = nil; return }
        guard !busy else { return }
        if handleTeamAction(action, value) { return }
        switch action {
        case "rowEdit","rowSave","rowAudio","rowRemoveAudio","rowRemove":
            guard let m = meetings.first(where: { $0.id.uuidString == value }) else { return }
            if action == "rowEdit" { sheet = .edit(m) }
            if action == "rowSave" { sheet = .export([m], .markdown) }
            if action == "rowAudio", m.hasAudio { NSWorkspace.shared.open(library.audio(m.id)) }
            if action == "rowRemoveAudio", m.hasAudio { sheet = .remove(m, audioOnly: true) }
            if action == "rowRemove" {
                guard deletable(m) else {
                    notice = "Встреча связана с историей решений. Можно удалить только её аудио."
                    return
                }
                sheet = .remove(m, audioOnly: false)
            }
        case "record": requestStart()
        case "access": sheet = .access
        case "import": sheet = .importFile
        case "agenda": sheet = .agenda
        case "commitments": sheet = .commitments
        case "updates": sheet = .updates
        case "archive": sheet = .export(meetings, value == "json" ? .json : .web)
        case "configure":
            if let section = SettingsSection(rawValue: value) { sheet = .detail(section) }
        case "speechModel":
            guard let item = SpeechModel(rawValue: value), LocalRecognizer.available else { return }
            loadModel(item.title) {
                if !item.ready { try await item.install(progress: self.downloadProgress(item.title, item.bytes)) }
                self.progress = "Проверяю модель · " + item.title
                try Task.checkCancellation()
                let recognizer = try await LocalRecognizer(item, language: self.prefs.language)
                try await recognizer.check()
                try Task.checkCancellation()
                self.prefs.speech.route = .device
                self.prefs.speech.offline = item
            }
        case "voiceEngine":
            guard let choice = VoiceEngine.supported.first(where: { $0.title == value }), choice.available else { return }
            voiceEngine = choice
        case "toggle":
            switch value {
            case "idle": prefs.layout.idle.toggle()
            case "external": prefs.layout.external.toggle()
            case "showText": prefs.layout.showText.toggle()
            case "showResult": prefs.layout.showResult.toggle()
            case "autoHide": prefs.layout.autoHide.toggle()
            case "left": prefs.layout.left.toggle()
            case "foregroundOnly": prefs.layout.foregroundOnly.toggle()
            case "island": prefs.island.toggle()
            case "dock": prefs.sidePanel = !(prefs.sidePanel ?? true)
            case "haptics": prefs.haptics.toggle()
            case "suggest": prefs.suggestCalls = !(prefs.suggestCalls ?? true)
            default: break
            }
        case "effort":
            guard conversation.running == nil, let level = ChatEffort.allCases.first(where: { $0.title == value }) else { return }
            var engine = prefs.chat ?? prefs.summary
            guard engine.route == .openAI, engine.model == SummaryModels.standard else { return }
            engine.lunaEffort = level
            prefs.chat = engine
        case "chatModel", "summaryModel", "visibility":
            guard conversation.running == nil, let option = prefs.chatChoices().first(where: { $0.id == value }) else { return }
            if action == "visibility" {
                let show = !prefs.visibleInChat(option)
                prefs.showInChat(option, show)
            } else if option.engine.route == .openAI && !Keychain.hasOpenAIKey() {
                sheet = .detail(.key)
            } else if option.engine.route == .device, let item = option.engine.textModel {
                loadModel(item.title) {
                    if !item.ready { try await item.install(progress: self.downloadProgress(item.title, item.bytes)) }
                    self.progress = "Проверяю модель · " + item.title
                    try Task.checkCancellation()
                    try await item.check()
                    try Task.checkCancellation()
                    if action == "chatModel" { self.prefs.chat = option.engine }
                    else {
                        var settings = self.prefs
                        if settings.chat == nil { settings.chat = settings.summary }
                        settings.summary.selectText(item)
                        self.prefs = settings
                    }
                }
            } else if !option.engine.textAvailable {
                sheet = action == "chatModel" ? .chatModels : .summarySettings
            } else if action == "chatModel" {
                prefs.chat = option.engine
                if let m = current { conversation.errors[conversation.selectedProject == m.project ? .project(m.project) : .single(m.id)] = nil }
            } else {
                var engine = option.engine
                engine.lunaEffort = prefs.summary.lunaEffort
                var settings = prefs
                if settings.chat == nil { settings.chat = settings.summary }
                settings.summary = engine
                prefs = settings
            }
        default:
            if let page = current {
                do { try pageAction(action, value, page) }
                catch { notice = error.localizedDescription }
            }
        }
    }

    private func downloadProgress(_ title: String, _ total: Int64) -> (Int64, String) async -> Void {
        let prefix = "Загружаю " + title + " · "
        progress = prefix + "0 %"
        var last = 0
        return { [weak self] done, _ in
            guard let self, !Task.isCancelled, self.progress?.hasPrefix(prefix) == true else { return }
            let percent = Int(min(100, 100 * done / max(1, total)))
            guard percent > last else { return }
            last = percent
            self.progress = prefix + String(percent) + " %"
        }
    }

    private func loadModel(_ title: String, work: @escaping @MainActor () async throws -> Void) {
        progress = "Подготовка модели · " + title
        job = Task { @MainActor in
            defer { job = nil; progress = nil }
            do { try await work() }
            catch { if !Task.isCancelled { notice = error.localizedDescription } }
        }
    }

    /// Never copy text supplied by the web view. Re-read only visible IDs
    /// from this meeting in source order. Stale selections leave the clipboard alone.
    func transcriptForCopy(_ m: Meeting, ids: String) -> String? {
        let selection = Set(ids.split(separator: ",").map(String.init))
        guard !selection.isEmpty else { return nil }
        let lines = reading.rows(m).filter { selection.contains($0.id.uuidString) }
        guard lines.count == selection.count else { return nil }
        return lines.map(\.plainText).joined(separator: "\n\n")
    }

    private func pageAction(_ action: String, _ value: String, _ m: Meeting) throws {
        switch action {
        case "title":
            if !value.clean.isEmpty { try change(m.id) { $0.title = value.clean } }
        case "edit": sheet = .edit(m)
        case "brief": sheet = .brief(m)
        case "decisions": sheet = .reviewPage(m)
        case "normalize": sheet = .normalize(m)
        case "audio": if m.hasAudio { NSWorkspace.shared.open(library.audio(m.id)) }
        case "remove": if deletable(m) { sheet = .remove(m, audioOnly: false) }
        case "removeAudio": if m.hasAudio { sheet = .remove(m, audioOnly: true) }
        case "export": sheet = .export([m], value == "json" ? .json : value == "web" ? .web : .markdown)
        case "pair", "merge": sheet = .people(m, action == "pair")
        case "reading": if let mode = ReadingMode(rawValue: value) { reading = mode }
        case "play":
            if m.hasAudio, let at = Double(value), at.isFinite, at >= 0, at <= m.duration {
                playback.play(m, library: library, at: at)
            }
        case "next":
            guard let job = m.nextProcessingStep?.job else { return }
            let e = job == .speech ? prefs.speech : prefs.summary
            if e.model.isEmpty || (job == .speech && e.route == .device && e.offline?.ready == false) ||
                (job == .minutes && !e.textAvailable) {
                sheet = job == .speech ? .settings : .summarySettings
            } else { sheet = .process(m, job) }
        case "refresh": if !m.lines.isEmpty && (!m.hasAudio || m.complete) { sheet = .process(m, .minutes) }
        case "voices": sheet = voiceEngine.available ? .process(m, .voices) : .detail(.voices)
        case "copyRecap", "copyLines":
            guard let text = action == "copyRecap" ? m.recapText(ledger: ledger) : transcriptForCopy(m, ids: value) else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case "correct", "flag", "propose":
            guard let line = m.lines.first(where: { $0.id.uuidString == value }) else { return }
            if action == "correct" { sheet = .correct(m, line) }
            else if action == "propose" { sheet = .decision(m, Decision(topic: "", action: line.text, evidence: line.id)) }
            else {
                try change(m.id) { page in
                    if let flag = page.flags.first(where: { $0.lineID == line.id }) {
                        page.flags.removeAll { $0.id == flag.id }
                    } else {
                        var item = Flag(at: line.at, label: String(line.text.prefix(140)))
                        item.lineID = line.id
                        page.flags.append(item)
                        page.flags.sort { $0.at < $1.at }
                    }
                }
            }
        default: break
        }
    }
}
