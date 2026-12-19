import Foundation
import XCTest
@testable import ShiniCore

final class MeetingWorkflowTests: XCTestCase {
    func testSummaryChoices() {
        XCTAssertEqual(SummaryModels.choices(catalog: nil).first, "gpt-6-luna")
        XCTAssertEqual(SummaryModels.choices(catalog: []), [])
        let list = ["whisper-1", "gpt-transcribe", "gpt-4o-transcribe", "gpt-image-1",
                    "gpt-6-luna", "gpt-6-luna", "gpt-5.4-mini", "gpt-6.2-sol", "gpt-4o-realtime-preview",
                    "gpt-4o-audio-preview", "gpt-5.4-mini-2026-03-17", "gpt-5-pro"]
        XCTAssertEqual(SummaryModels.choices(catalog: list),
                       ["gpt-6-luna", "gpt-5.4-mini", "gpt-5.4-mini-2026-03-17", "gpt-6.2-sol"])
    }

    func testSummaryChoiceScope() throws {
        var p = Preferences()
        p.speech.route = .openAI
        p.summary.route = .openAI
        p.summary.cloudModel = "custom-id"
        let saved = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
        let once = saved.forSummary(override: "gpt-6-luna")
        XCTAssertEqual(once.summary.model, "gpt-6-luna")
        XCTAssertEqual(once.speech.model, saved.speech.model)
        XCTAssertEqual(saved.forSummary(override: nil).summary.model, "custom-id")
        XCTAssertEqual(saved.forSummary(override: " ").summary.model, "custom-id")
        p.summary.route = .local
        XCTAssertEqual(p.forSummary(override: "gpt-6-luna").summary.cloudModel, "custom-id")
    }

    func testLiteralLongestWholeTermsOnly() throws {
        let terms = try Glossary([Term("ши", "Shini"), Term("ши ни", "Шини"), Term("Shini", "$1")])
        XCTAssertEqual(terms.apply("ШИ, шина, ши ни, Shini!"), "Shini, шина, Шини, $1!")
        XCTAssertThrowsError(try Glossary([Term("CRM", "A"), Term("crm", "B")]))
    }

    func testEvidenceAndPrivateFields() throws {
        var page = Meeting(title: "Демо", project: "A", source: "Импорт")
        let line = Line(clip: UUID(), side: .system, at: 4, text: "До пятницы")
        page.lines = [line]
        page.overview = "Неактуально"
        page.occurrence = "private-event-key"
        try page.correct([line.id: "До субботы"], names: [line.id: "Анна"])
        XCTAssertTrue(page.overview.isEmpty)
        XCTAssertEqual(page.lines.first?.original, line.text)
        XCTAssertEqual(page.lines.first?.at, 4)
        XCTAssertEqual(page.lines.first?.id, line.id)
        let decision = Decision(topic: "Дата", action: "Суббота", evidence: line.id)
        page.decisions = [decision]
        XCTAssertThrowsError(try page.correct([line.id: "Вчера"], names: [:]))
        let archive = try Export.archive([page], ledger: Ledger([page]), reviewComplete: true)
        let json = String(decoding: archive, as: UTF8.self)
        XCTAssertTrue(json.contains("Анна"))
        XCTAssertFalse(json.contains("private-event-key"))
        XCTAssertFalse(json.contains("original"))
        XCTAssertFalse(json.contains("До пятницы"))
    }

    func testOverlapGapsAndMicrophone() {
        let a = Line(clip: UUID(), side: .system, at: 0, text: "A", end: 3)
        let b = Line(clip: UUID(), side: .system, at: 121, text: "B", end: 123)
        let c = Line(clip: UUID(), side: .microphone, at: 121, text: "C", end: 123)
        let d = Line(clip: UUID(), side: .system, at: 124, text: "D", end: 126)
        let missing = Line(clip: UUID(), side: .system, at: 125, text: "E")
        let result = VoiceLabels.match([a, b, c, d, missing], turns: [
            SpeechTurn(start: 0, end: 3, voice: 7), SpeechTurn(start: 121, end: 126, voice: 7),
            SpeechTurn(start: 124, end: 126, voice: 3)
        ])
        XCTAssertEqual(result, [a.id: 1, b.id: 1])
    }

    func testPersonalStatusBelongsToOneVersionOnly() throws {
        var page = Meeting(title: "Демо", project: "A", source: "Звонок")
        let line = Line(clip: UUID(), side: .microphone, at: 0, text: "Берусь")
        page.lines = [line]
        let first = Decision(topic: "Срок", action: "Пятница", owner: "Я", evidence: line.id)
        let confirmed = try Ledger([]).approve(first, in: page, replacing: nil)
        page.decisions = [confirmed]
        XCTAssertTrue(page.mine(confirmed))
        page.toggleCompletion(first.id)
        let revision = Decision(topic: "Срок", action: "Суббота", evidence: line.id)
        page.decisions.append(revision)
        XCTAssertTrue(Ledger([page]).blocked(confirmed, in: page))
        XCTAssertFalse(page.finished?.contains(revision.id) == true)
        XCTAssertFalse(page.mine(revision))
    }

    func testAmbiguousVoicesStayAnonymous() {
        let a = VoiceProfile(name: "Анна", vector: [1, 0])
        let b = VoiceProfile(name: "Вера", vector: [1, 0.01])
        XCTAssertNil(VoiceProfile.suggestion(for: [0, 0], from: [a]))
        XCTAssertNil(VoiceProfile.suggestion(for: [1, 0], from: [a, b]))
        XCTAssertEqual(VoiceProfile.suggestion(for: [1, 0], from: [a]), "Анна")
    }

    func testOlderArchiveWithoutOptionalMetadata() throws {
        var page = Meeting(title: "A", project: "B", source: "C")
        page.lines = [Line(clip: UUID(), side: .system, at: 5, text: "Привет")]
        let restored = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(page))
        XCTAssertNil(restored.chapters)
        XCTAssertEqual(restored.lines.first?.speaker, "Звонок")
        XCTAssertNil(restored.occurrence)
    }

    func testLanguageFieldIsProviderSpecific() {
        var engine = Preferences().speech
        engine.route = .openAI
        engine.cloudModel = "gpt-transcribe"
        XCTAssertEqual(Transcriber.languageField(engine), "languages[]")
        engine.cloudModel = "whisper-1"
        XCTAssertEqual(Transcriber.languageField(engine), "language")
        engine.route = .local
        engine.localModel = "gpt-transcribe"
        XCTAssertEqual(Transcriber.languageField(engine), "language")
    }

    func testEstimateExcludesCompletedClips() throws {
        var engine = Preferences().speech
        engine.route = .openAI
        let first = Clip(id: UUID(), side: .system, start: 0, seconds: 60)
        var second = Clip(id: UUID(), side: .microphone, start: 0, seconds: 60)
        XCTAssertTrue(try XCTUnwrap(Transcriber.estimate([first,second], engine: engine)).contains("$0.009"))
        second.engine = "processed"
        XCTAssertEqual(Transcriber.estimate([first, second], engine: engine), Transcriber.estimate([first], engine: engine))
        engine.route = .device
        XCTAssertNil(Transcriber.estimate([first], engine: engine))
    }

    func testExistingPreferencesKeepUserChoices() throws {
        var prefs = Preferences()
        prefs.island = false
        prefs.speech.offline = .parakeet
        let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertFalse(restored.island)
        XCTAssertEqual(restored.speech.offline, .parakeet)
        XCTAssertNil(restored.sidePanel)
        XCTAssertNil(restored.suggestCalls)
    }
}
