import AppKit
import Combine
import ShiniCore
import SwiftUI

enum Sheet: Identifiable {
    case people(Meeting, Bool), reviewPage(Meeting), detail(SettingsSection)
    case access, start, settings, updates, edit(Meeting), decision(Meeting, Decision), send(Meeting, Decision, String)
    case correct(Meeting, Line), normalize(Meeting)
    case agenda, commitments, importFile, preferences, chatModels, summarySettings, downloads
    case brief(Meeting)
    case remove(Meeting, audioOnly: Bool), process(Meeting, Job), export([Meeting], Format)

    var id: String {
        switch self {
        case .people: return "people"
        case .detail: return "detail"
        case .reviewPage: return "reviewPage"
        case .correct: return "correct"
        case .normalize: return "normalize"
        case .importFile: return "import"
        case .agenda: return "agenda"
        case .commitments: return "commitments"
        case .access: return "access"
        case .start: return "start"
        case .settings: return "settings"
        case .chatModels: return "chatModels"
        case .preferences: return "preferences"
        case .summarySettings: return "summarySettings"
        case .downloads: return "downloads"
        case .updates: return "updates"
        case .edit: return "edit"
        case .decision: return "decision"
        case .send: return "send"
        case .brief: return "brief"
        case .remove: return "remove"
        case .process: return "process"
        case .export: return "export"
        }
    }
}

enum Job: String {
    case speech = "Расшифровать"
    case voices = "Разделить голоса"
    case minutes = "Составить конспект"
}

enum Format: String {
    case markdown = "Markdown"
    case json = "JSON"
    case web = "Веб-кабинет"
}

enum RecordingState { case idle, opening, running, paused, closing }

@MainActor
final class Live: ObservableObject {
    @Published var value = Readout()
    @Published var markText = ""
}

@MainActor
final class Workspace: ObservableObject {
    var documentRevision = UUID()
    @Published var optionsRequest = 0
    var teamReminder: Task<Void, Never>?
    var remindersShownThrough = Date.distantPast
    @Published var meetings: [Meeting] = [] {
        didSet {
            cachedLedger = nil
            documentRevision = UUID()
            scheduleTeamReminders()
        }
    }
    @Published var selected: UUID? {
        didSet {
            if selected != oldValue {
                reading = .standard
                playback.stop(reset: true)
                samples = [:]
                hints = [:]
            }
        }
    }
    var samples = [Int: [Float]]()
    var sampleEngine: VoiceEngine = .speakerKit
    @Published var voiceEngine: VoiceEngine = VoiceEngine.supported.first {
        $0.rawValue == UserDefaults.standard.string(forKey: "voiceEngine")
    } ?? .speakerKit {
        didSet {
            documentRevision = UUID()
            UserDefaults.standard.set(voiceEngine.rawValue, forKey: "voiceEngine")
        }
    }
    @Published var hints = [Int: String]() { didSet { documentRevision = UUID() } }
    @Published var sheet: Sheet?
    @Published var notice: String?
    @Published var mode = RecordingState.idle
    @Published var recordingID: UUID?
    @Published var voiceDownload: UUID?
    @Published var voiceBytes: Int64 = 0
    @Published var voiceError = ""
    @Published var progress: String?
    @Published var analysis: AnalysisState?
    @Published var reading: ReadingMode = .standard
    var pendingMinutes: (id: UUID, cache: MinutesCache, model: String, instruction: String, focus: String, reading: ReadingMode, route: Route)?
    @Published var prefs: Preferences {
        didSet {
            documentRevision = UUID()
            if let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: "settings") }
        }
    }
    let library = Library()
    let conversation = ChatState()
    let live = Live()
    let draft = LiveDraft()
    @Published var finishedID: UUID?
    @Published var hiddenOverlays = false
    @Published var panelRequested = false
    @Published var muteNext = false
    @Published var micMuted = false
    func toggleMic() {
        guard recording, let capture, !capture.microphoneOnly else { return }
        micMuted.toggle()
        capture.muteMic(micMuted)
        live.value = capture.snapshot()
        gapStarts[.microphone] = nil
    }
    @Published var showCaptions = false
    var activePage: Meeting? { meetings.first { $0.id == recordingID } }
    var finishedPage: Meeting? { meetings.first { $0.id == finishedID } }
    // Row selection is also used to filter the library. Navigation is an
    // explicit request, including when a sheet reopens the current row.
    @Published var openRequest = 0
    var deferredRoute = false
    func showMeeting(_ id: UUID) {
        guard meetings.contains(where: { $0.id == id }) else { return }
        selected = id
        if sheet != nil {
            deferredRoute = true
            sheet = nil
        } else {
            openRequest += 1
        }
    }

    func openResult(_ page: Meeting, sheet destination: Sheet? = nil) {
        showWindow()
        guard sheet == nil else { return }
        showMeeting(page.id)
        sheet = destination
    }
    let playback = Playback()
    let soundCheck = SoundCheck()
    var capture: CaptureSession?
    var clock: Timer?
    var job: Task<Void, Never>?
    var reveal: (() -> Void)?
    var stopReason: String?
    var gapStarts: [Side: Double] = [:]
    var gaps: [String] = []
    var skipped = 0

    private var cachedLedger: Ledger?
    var ledger: Ledger {
        if let cachedLedger { return cachedLedger }
        let value = Ledger(meetings)
        cachedLedger = value
        return value
    }
    var busy: Bool { mode != .idle || progress != nil || soundCheck.capturing }
    var recording: Bool { mode == .running || mode == .paused }
    var current: Meeting? { meetings.first { $0.id == selected } }

    init() {
        let saved = UserDefaults.standard.data(forKey: "settings")
            .flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
        prefs = saved ?? Preferences()
        if AppProfile.isLight && saved == nil {
            prefs.island = false
            prefs.suggestCalls = false
            prefs.sidePanel = false
            // Discover compatible on-device models only. Never import another
            // profile's preferences, credentials, voice profiles or recordings.
            if LocalRecognizer.available, let available = SpeechModel.allCases.first(where: { $0.ready }) {
                prefs.speech.route = .device
                prefs.speech.offline = available
            }
            if let local = TextModel.allCases.first(where: { $0.ready }) {
                prefs.summary.selectText(local)
            }
        }
        #if SHINI_LITE
        if prefs.speech.route == .device && prefs.speech.offline == nil { prefs.speech.route = .local; prefs.speech.localModel = "" }
        #endif
        if prefs.upgradeAnalysis(), saved != nil, let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: "settings")
        }
        do {
            let loaded = try library.load()
            meetings = loaded.meetings
            skipped = loaded.skipped
            selected = meetings.first?.id
            if skipped > 0 { notice = "Не удалось открыть встреч: \(skipped). Файлы сохранены без изменений." }
        } catch { notice = error.localizedDescription }
        scheduleTeamReminders()
    }

    func showWindow() {
        reveal?()
        NSApp.activate(ignoringOtherApps: true)
    }

    func requestStart() {
        showWindow()
        guard !busy, sheet == nil else { return }
        playback.stop()
        sheet = .start
    }

    func change(_ id: UUID, _ edit: (inout Meeting) throws -> Void) throws {
        guard let i = meetings.firstIndex(where: { $0.id == id }) else {
            throw Problem("Встреча не найдена.")
        }
        var copy = meetings[i]
        try edit(&copy)
        try library.save(copy)
        meetings[i] = copy
    }

    func review(_ d: Decision, in meeting: Meeting, as status: Review, replacing prior: UUID?) throws {
        guard skipped == 0 else { throw Problem("Не все встречи прочитаны. Сначала восстановите журнал.") }
        guard !busy, let current = meetings.first(where: { $0.id == meeting.id }),
              current.lines.contains(where: { $0.id == d.evidence }),
              !d.topic.clean.isEmpty, !d.action.clean.isEmpty else { throw Problem("Заполните тему и решение.") }
        var revised = d
        if status == .approved {
            revised = try ledger.approve(d, in: current, replacing: prior)
        } else { revised.review = status }
        try change(current.id) { m in
            if let index = m.decisions.firstIndex(where: { $0.id == d.id }) {
                guard m.decisions[index].review == .draft else { throw Problem("Эта версия уже закрыта.") }
                m.decisions[index] = revised
            } else {
                m.decisions.append(revised)
            }
        }
    }

    func remove(_ target: Meeting, audioOnly: Bool, visibleIDs: [UUID]) throws {
        guard !busy else { throw Problem("Дождитесь окончания операции.") }
        guard let m = meetings.first(where: { $0.id == target.id }) else {
            throw Problem("Встреча не найдена.")
        }
        let folder = audioOnly ? library.audio(m.id) : library.home(m.id)
        guard FileManager.default.fileExists(atPath: folder.path) else {
            throw Problem("Папка не найдена. Если её переместили, верните её на место и повторите попытку.")
        }
        if audioOnly {
            guard m.hasAudio else { throw Problem("У встречи уже нет аудио.") }
            try library.trashAudio(m)
            if selected == m.id {
                playback.stop(reset: true)
                samples = [:]
                hints = [:]
            }
            do { try change(m.id) { $0.phase = .textOnly } }
            catch {
                if let i = meetings.firstIndex(where: { $0.id == m.id }) { meetings[i].phase = .textOnly }
                throw Problem("Звук в Корзине. Не удалось обновить данные встречи на диске.")
            }
        } else {
            guard deletable(m) else { throw Problem("У встречи есть связанные решения. Можно убрать только звук.") }
            try library.trashMeeting(m)
            if pendingMinutes?.id == m.id { pendingMinutes = nil }
            if selected == m.id { selected = Self.neighbour(of: m.id, in: visibleIDs) }
            meetings.removeAll { $0.id == m.id }
        }
    }

    nonisolated static func neighbour(of id: UUID, in visible: [UUID]) -> UUID? {
        guard let index = visible.firstIndex(of: id) else { return visible.first }
        if index + 1 < visible.count { return visible[index + 1] }
        return index > 0 ? visible[index - 1] : nil
    }

    func deletable(_ m: Meeting) -> Bool {
        if skipped > 0 && !m.decisions.isEmpty { return false }
        let own = Set(m.decisions.map(\.id))
        return !ledger.records.contains { item in
            guard item.meeting != m.id else { return false }
            return item.decision.replaces.map(own.contains) == true
                || m.decisions.contains { $0.replaces == item.id }
        }
    }
}
