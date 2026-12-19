import Foundation
import ShiniCore
import Combine

/// Local previews stay in memory. Confirmed cloud chunks are also final transcript chunks.
@MainActor
final class LiveDraft: ObservableObject {
    @Published private(set) var lines: [Line] = [] {
        didSet { visible = EchoFilter.clean(lines) }
    }
    private(set) var visible: [Line] = []
    @Published private(set) var enabled = false
    @Published private(set) var status = ""
    @Published private(set) var choice: SpeechModel?
    @Published private(set) var cloud = false
    @Published private(set) var cloudWarning: String?
    private var recognizer: LocalRecognizer?
    private var completed = Set<UUID>()
    var finishedClips: Set<UUID> { completed }
    private var worker: Task<Void, Never>?
    private var generation = UUID()
    private var awaitingPair: Task<Void, Never>?

    private func waitForPartner(_ model: Workspace, page: Meeting) {
        guard awaitingPair == nil, page.clips.contains(where: {
            (cloud ? $0.engine == nil : !completed.contains($0.id)) &&
                !SpeechAudio.ready($0, in: page, now: model.live.value.elapsed)
        }) else { return }
        awaitingPair = Task { [weak model] in
            try? await Task.sleep(for: .milliseconds(1300))
            guard !Task.isCancelled, let model else { return }
            awaitingPair = nil
            update(model)
        }
    }

    func name(_ line: Line, as name: String, in model: Workspace) throws {
        guard model.recording, let id = model.recordingID,
              let index = lines.firstIndex(where: { $0.id == line.id }) else {
            throw Problem("Запись завершена. Исправьте имя в транскрипции.")
        }
        try model.change(id) { try $0.markSpeaker(line, name: name) }
        lines[index].name = name.clean
        lines[index].isVoiceAnchor = true
    }

    func reset(_ prefs: Preferences) {
        stop()
        cloud = prefs.speech.route == .openAI && prefs.speech.model == "gpt-transcribe"
        cloudWarning = nil
        lines = []
        completed.removeAll()
        choice = !cloud && LocalRecognizer.available ? [prefs.speech.offline, .parakeet, .turbo, .small, .base, .tiny]
            .compactMap { $0 }.first { $0.ready } : nil
        status = cloud ? "Облако выключено" : choice == nil ? "Нужна локальная модель речи" : "Реплики выключены"
    }

    func finishPending() async {
        if cloud, let worker {
            let deadline = Task {
                try? await Task.sleep(for: .seconds(12))
                if !Task.isCancelled { worker.cancel() }
            }
            await worker.value
            deadline.cancel()
        }
        stop()
    }

    func stop() {
        if cloud && worker != nil {
            cloudWarning = "Запрос отменён. Если OpenAI уже принял фрагмент, повтор может стоить денег."
        }
        awaitingPair?.cancel()
        awaitingPair = nil
        generation = UUID()
        worker?.cancel()
        worker = nil
        recognizer = nil
        enabled = false
        status = "Реплики выключены"
    }

    func authorizeCloud(_ model: Workspace) {
        guard cloud, !enabled, model.mode == .running,
              model.prefs.speech.route == .openAI, model.prefs.speech.model == "gpt-transcribe" else { return }
        cloudWarning = nil
        enabled = true
        status = "OpenAI · ждём фрагмент до 16 с"
        update(model)
    }

    func start(_ model: Workspace) {
        guard !enabled, choice != nil, model.recording else { return }
        enabled = true
        status = "Ждём речь · фрагменты до 16 с"
        update(model)
    }

    func update(_ model: Workspace) {
        guard worker == nil, enabled, let id = model.recordingID, model.mode == .running else { return }
        if let page = model.activePage { waitForPartner(model, page: page) }
        if cloud { upload(model, id: id); return }
        guard let choice else { return }
        let token = generation
        worker = Task { [weak model] in
            defer {
                if generation == token {
                    worker = nil
                    if enabled, let model, let page = model.activePage { waitForPartner(model, page: page) }
                }
            }
            guard let model else { return }
            do {
                if recognizer == nil {
                    let engine = try await LocalRecognizer(choice, language: model.prefs.language)
                    guard generation == token else { return }
                    recognizer = engine
                }
                let glossary = try Glossary(model.prefs.terms ?? [])
                // A pair of tracks usually closes within a few hundred milliseconds.
                if model.activePage?.clips.contains(where: { !completed.contains($0.id) }) == true {
                    try await Task.sleep(for: .milliseconds(300))
                }
                while generation == token, model.recordingID == id, model.mode == .running,
                      let page = model.activePage, let recognizer {
                    let now = model.live.value.elapsed
                    let group = Array(page.clips.lazy.filter {
                        !self.completed.contains($0.id) && SpeechAudio.ready($0, in: page, now: now)
                    }.prefix(2))
                    guard let first = group.first else { break }
                    status = "Распознаём на Mac · " + stamp(first.start)
                    var result = try await SpeechAudio.batch(group, in: page, folder: model.library.audio(id), recognizer: recognizer).flatMap { $0 }
                    guard generation == token, model.recordingID == id, model.recording else { return }
                    for i in result.indices { result[i].normalize(using: glossary) }
                    completed.formUnion(group.map(\.id))
                    lines.append(contentsOf: result)
                    lines.sort { $0.at < $1.at }
                    status = lines.isEmpty ? "Ждём речь…" : "Черновик · " + choice.title
                }
            } catch {
                guard generation == token else { return }
                enabled = false
                status = "Черновик недоступен. " + error.localizedDescription
            }
        }
    }

    private func upload(_ model: Workspace, id: UUID) {
        let options = model.prefs
        guard options.speech.route == .openAI, options.speech.model == "gpt-transcribe",
              model.activePage?.clips.contains(where: { $0.engine == nil }) == true else { return }
        let token = generation
        worker = Task {
            defer {
                if token == generation {
                    worker = nil
                    if enabled, let page = model.activePage { waitForPartner(model, page: page) }
                }
            }
            do {
                let glossary = try Glossary(options.terms ?? [])
                while token == generation, enabled, model.recordingID == id, model.mode == .running,
                      let page = model.activePage, let clip = page.clips.first(where: {
                          $0.engine == nil && SpeechAudio.ready($0, in: page, now: model.live.value.elapsed)
                      }) {
                    try Task.checkCancellation()
                    status = "OpenAI · " + clip.side.rawValue + " · " + stamp(clip.start)
                    let audio = try await SpeechAudio.prepare(clip, in: page, folder: model.library.audio(id))
                    defer { withExtendedLifetime(audio) {} }
                    guard token == generation, enabled, model.mode == .running, model.recordingID == id else { return }
                    try Task.checkCancellation()
                    var result = try await Transcriber.run(clip, at: audio.url, using: options)
                    guard token == generation, model.recordingID == id else { return }
                    for i in result.indices { result[i].normalize(using: glossary) }
                    try model.change(id) { try $0.apply(result, to: clip, engine: options.speech.caption) }
                    lines = model.activePage?.lines ?? []
                    status = "OpenAI · готово до " + stamp(clip.start + clip.seconds)
                }
            } catch {
                guard token == generation else { return }
                enabled = false
                cloudWarning = "OpenAI остановлен. " + error.localizedDescription + " Повтор может стоить денег."
                status = cloudWarning ?? ""
            }
        }
    }
}
